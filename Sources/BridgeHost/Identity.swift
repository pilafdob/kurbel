import AppKit
import BridgeCore
import Security

/// A running program and what its code signature proves about it.
public struct Program: Hashable {
    public let name: String
    public let path: String
    /// Set only when the signature is valid and comes from Apple's certificate chain.
    public let identifier: String?
    public let team: String?
    public let signer: String?

    public init(name: String, path: String, identifier: String? = nil, team: String? = nil, signer: String? = nil) {
        self.name = name; self.path = path; self.identifier = identifier; self.team = team; self.signer = signer
    }

    public var isVerified: Bool { identifier != nil && team != nil }

    /// These run any script, so their signature says nothing about what is asking.
    var isInterpreter: Bool {
        let file = (path as NSString).lastPathComponent.lowercased()
        return ["deno", "bun", "osascript", "env", "sh", "bash", "zsh", "dash", "fish", "tcsh", "csh", "ksh", "java", "swift", "ssh", "sshd", "login", "tmux", "screen"].contains(file)
            || ["python", "ruby", "perl", "node", "php", "tclsh"].contains(where: file.hasPrefix)
    }
}

/// Who is at the other end of a connection.
public struct Client: Hashable {
    /// What the client calls itself. Anyone can claim any name.
    public var name: String
    /// The program that started the command line tool, found from the connection's process.
    public let program: Program?
    /// The app that program runs in.
    public let app: Program?
    /// False when something other than our own signed command line tool is connected.
    public let usesOurTool: Bool
    /// The run of the program that is asking, so a refusal applies to all of its connections.
    public let origin: String

    public init(name: String, program: Program?, app: Program?, usesOurTool: Bool, origin: String) {
        self.name = name; self.program = program; self.app = app; self.usesOurTool = usesOurTool; self.origin = origin
    }

    /// The part of the name we found ourselves, for titles.
    public var displayName: String { app?.name ?? program?.name ?? "An unknown program" }

    /// Nil unless each part can be recognised again, and then the approval can't be remembered.
    public var identity: ClientIdentity? {
        guard usesOurTool, let app, let program, app.isVerified, program.isVerified, !program.isInterpreter else { return nil }
        return ClientIdentity(app: "\(app.team!).\(app.identifier!)", program: "\(program.team!).\(program.identifier!)", name: name)
    }
}

public struct ClientIdentity: Codable, Hashable {
    public let app: String, program: String, name: String
    public init(app: String, program: String, name: String) { self.app = app; self.program = program; self.name = name }
}

public enum Identify {
    /// Looks up the peer and its parents. Call it as soon as the connection is made, while they still run.
    public static func client(pid: pid_t, token: Data, name: String = "") -> Client {
        let own = signature(of: [kSecGuestAttributePid as String: getpid()])
        let peer = signature(of: [kSecGuestAttributeAudit as String: token])
        let ours = own?.team != nil ? peer?.team == own?.team && peer?.identifier == Product.toolIdentifier
            : OwnCopy.toolHash != nil && runningHash([kSecGuestAttributeAudit as String: token]) == OwnCopy.toolHash

        var chain: [(pid: pid_t, path: String)] = []
        var current = pid
        while current > 1, chain.count < 32, let info = process(current) {
            chain.append((current, info.path))
            guard info.parent > 1, let parent = process(info.parent), parent.started <= info.started else { break }
            current = info.parent
        }
        // The tool itself is ours. Claude's desktop app also puts a small helper of its own in between.
        if (chain.first?.path as NSString?)?.lastPathComponent == Product.command { chain.removeFirst() }
        var program = chain.first.map { describe(pid: $0.pid, path: $0.path) }
        if chain.count > 1, (chain[0].path as NSString).lastPathComponent == "disclaimer" {
            let next = describe(pid: chain[1].pid, path: chain[1].path)
            if next.team != nil, next.team == program?.team { program = next }
        }
        // The outermost app is the one the user sees.
        let app = chain.reversed().first { bundlePath($0.path) != nil }.map { item -> Program in
            let found = describe(pid: item.pid, path: item.path), bundle = bundlePath(item.path)!
            let title = FileManager.default.displayName(atPath: bundle)
            return Program(name: clean(title.hasSuffix(".app") ? String(title.dropLast(4)) : title, limit: 60), path: bundle,
                           identifier: found.identifier, team: found.team, signer: found.signer)
        }
        let first = chain.first?.pid ?? pid
        return Client(name: name, program: program, app: app, usesOurTool: ours, origin: "\(first)-\(process(first)?.started ?? 0)")
    }

    /// Names and reasons come from outside. Line breaks, control and direction characters could fake parts of a prompt.
    public static func clean(_ text: String, limit: Int) -> String {
        let removed: Set<Unicode.GeneralCategory> = [.control, .format, .privateUse, .surrogate, .unassigned]
        var line = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { line += " " }
            else if !removed.contains(scalar.properties.generalCategory) { line.unicodeScalars.append(scalar) }
        }
        line = line.split(separator: " ").joined(separator: " ")
        return line.count > limit ? line.prefix(limit - 1) + "…" : line
    }

    private static func describe(pid: pid_t, path: String) -> Program {
        let found = signature(of: [kSecGuestAttributePid as String: pid])
        return Program(name: clean((path as NSString).lastPathComponent, limit: 60), path: path,
                       identifier: found?.identifier, team: found?.team, signer: found?.signer)
    }

    /// "/Applications/Claude.app/Contents/Helpers/x" gives "/Applications/Claude.app".
    static func bundlePath(_ path: String) -> String? {
        path.range(of: ".app/Contents/").map { String(path[..<$0.lowerBound]) + ".app" }
    }

    /// Nil unless the running code is intact and signed through Apple.
    private static func signature(of attributes: [String: Any]) -> (identifier: String, team: String, signer: String)? {
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code) == errSecSuccess, let code,
              satisfies(code, "anchor apple generic") else { return nil }
        var file: SecStaticCode?, raw: CFDictionary?
        guard SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &raw) == errSecSuccess,
              let info = raw as? [String: Any], let identifier = info[kSecCodeInfoIdentifier as String] as? String else { return nil }
        guard let team = info[kSecCodeInfoTeamIdentifier as String] as? String else {
            return satisfies(code, "anchor apple") ? (identifier, "apple", "Apple") : nil
        }
        let certificate = (info[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first
        let summary = certificate.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? team
        // "Developer ID Application: Name (TEAM)" becomes "Name".
        let holder = summary.split(separator: ":", maxSplits: 1).last.map(String.init) ?? summary
        return (identifier, team, clean(holder.replacingOccurrences(of: " (\(team))", with: ""), limit: 60))
    }

    /// What exactly is running, whoever signed it. Nil when it was changed since.
    private static func runningHash(_ attributes: [String: Any]) -> String? {
        var code: SecCode?, file: SecStaticCode?, raw: CFDictionary?
        guard SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code) == errSecSuccess, let code,
              SecCodeCheckValidity(code, [], nil) == errSecSuccess, SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &raw) == errSecSuccess else { return nil }
        return ((raw as? JSON)?[kSecCodeInfoUnique as String] as? Data)?.map { String(format: "%02x", $0) }.joined()
    }

    private static func satisfies(_ code: SecCode, _ rule: String) -> Bool {
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess
            && SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private static func process(_ pid: pid_t) -> (parent: pid_t, started: Double, path: String)? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.size, query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        proc_pidpath(pid, &buffer, UInt32(buffer.count))
        let start = info.kp_proc.p_un.__p_starttime
        return (info.kp_eproc.e_ppid, Double(start.tv_sec) + Double(start.tv_usec) / 1e6, String(cString: buffer))
    }
}
