import AppKit
import Foundation

/// Wraps fcptool, the command line tool inside Final Cut Pro. It is undocumented by Apple, so every call
/// goes through here.
public enum FinalCut {
    private static var locks: [String: NSLock] = [:]
    private static let locksGuard = NSLock()

    /// Two fcptool processes on one library fail with "Library permissions error", so work on the same library
    /// takes turns. Different libraries can be used at the same time.
    private static func exclusively<T>(_ library: URL, _ body: () throws -> T) rethrows -> T {
        let key = library.resolvingSymlinksInPath().path
        locksGuard.lock()
        let lock = locks[key] ?? NSLock()
        locks[key] = lock
        locksGuard.unlock()
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    public static func toolPath() throws -> String {
        let path = try CreatorApp.finalCut.require().appendingPathComponent("Contents/MacOS/fcptool").path
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw BridgeError("This Final Cut Pro has no fcptool. Version 13 or later is needed.")
        }
        return path
    }

    /// Each run loads most of Final Cut Pro, so no more than two at once.
    private static let slots = DispatchSemaphore(value: 2)

    @discardableResult
    static func fcptool(_ arguments: [String], timeout: TimeInterval = 180) throws -> JSON {
        slots.wait(); defer { slots.signal() }
        let result = try Command.run(try toolPath(), arguments + ["--json"], timeout: timeout)
        guard !result.timedOut else { throw BridgeError("fcptool did not finish within \(Int(timeout)) s.") }
        guard result.status == 0 else {
            let message = result.usefulStderr.split(separator: "\n").prefix(6).joined(separator: "\n")
            throw BridgeError("Final Cut Pro refused '\(arguments.prefix(2).joined(separator: " "))': \(message)")
        }
        var report = (try? JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? JSON) ?? [:]
        if let warnings = report["warnings"] as? [String] { report["warnings"] = unique(warnings + ignoredParameters(result.stderr)) }
        return report
    }

    private static func unique(_ list: [String]) -> [String] {
        var seen: Set<String> = []
        return list.filter { seen.insert($0).inserted }
    }

    /// Effect parameters that an import could not place are only mentioned in the tool's log. The effect then keeps its defaults.
    static func ignoredParameters(_ log: String) -> [String] {
        log.split(separator: "\n").compactMap { line in
            guard let start = line.range(of: "channel for "), let end = line.range(of: " was not found") else { return nil }
            return "Final Cut Pro ignored the effect parameter \(line[start.upperBound..<end.lowerBound])."
        }
    }

    public static func validate(_ url: URL) throws -> JSON { try fcptool(["xml", "validate", url.path]) }

    /// Validates first, then imports into a library that does not exist yet.
    public static func importNew(_ xml: URL, library: URL) throws -> JSON {
        try requireValid(xml)
        return try exclusively(library) { try fcptool(["xml", "import", xml.path, "--new", library.path]) }
    }

    /// Adds to an existing library. Only allowed while Final Cut Pro is closed: two writers can damage a library.
    public static func importInto(_ xml: URL, library: URL, conflict: String) throws -> JSON {
        guard !CreatorApp.finalCut.isRunning else {
            throw BridgeError("Final Cut Pro is open. Ask the user to quit it before changing an existing library, or import into a new library.")
        }
        guard ["cancel", "keep-both", "replace"].contains(conflict) else {
            throw BridgeError("conflict must be cancel, keep-both or replace.")
        }
        try requireValid(xml)
        return try exclusively(library) {
            try fcptool(["xml", "import", xml.path, "--into", library.path, "--conflict-resolution", conflict])
        }
    }

    /// Checks against the document type definition inside Final Cut Pro, which takes no time. fcptool's own check uses the
    /// same definition but needs several seconds.
    static func requireValid(_ xml: URL) throws {
        let document = try FCPXML.load(xml), version = document.rootElement()?.value("version") ?? ""
        let folder = "Contents/Frameworks/Interchange.framework/Versions/A/Resources"
        let file = try CreatorApp.finalCut.require().appendingPathComponent("\(folder)/FCPXMLv\(version.replacingOccurrences(of: ".", with: "_")).dtd")
        guard FileManager.default.fileExists(atPath: file.path) else { throw BridgeError("This Final Cut Pro does not know FCPXML version '\(version)'.") }
        let definition = try XMLDTD(contentsOf: file)
        definition.name = "fcpxml"
        document.dtd = definition
        do { try document.validate() } catch { throw BridgeError("The FCPXML is not valid, nothing was imported:\n\(error.localizedDescription.prefix(1500))") }
    }

    /// fcptool may rewrite a library just by opening it, so reads use an APFS clone (instant, no extra space).
    static func withCopy<T>(of library: URL, _ body: (URL) throws -> T) throws -> T {
        guard library.pathExtension == "fcpbundle" else { throw BridgeError("Not a Final Cut Pro library: \(library.path)") }
        let temp = try TemporaryDirectory()
        let copy = temp.url.appendingPathComponent(library.lastPathComponent)
        try exclusively(library) {
            guard copyfile(library.path, copy.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_CLONE)) == 0 else {
                throw BridgeError("Could not copy \(library.path) for reading: \(String(cString: strerror(errno))).")
            }
        }
        return try body(copy)
    }

    public static func inspect(_ library: URL) throws -> JSON {
        try withCopy(of: library) { copy in
            do {
                return ["path": library.path, "events": try fcptool(["event", "list", copy.path])["events"] ?? []]
            } catch {
                // Every launch takes seconds, so only ask why when listing fails.
                let reason = (try? fcptool(["library", "info", copy.path]))?["openability"] as? String ?? "unknown"
                throw BridgeError("\(error)\nLibrary state: \(reason). If it needs an update, the user can open it once in Final Cut Pro.")
            }
        }
    }

    public static func export(_ library: URL, to output: URL) throws {
        try withCopy(of: library) { copy in
            _ = try fcptool(["xml", "export", copy.path, "--output", output.path])
        }
    }

    // MARK: Handing over to the open app

    /// Libraries the running Final Cut Pro has open, read from the files it holds. Needs no permission to control it.
    static func openLibraries() throws -> [String] {
        libraries(inOpenFiles: try Command.run("/usr/sbin/lsof", ["-a", "-u", "\(getuid())", "-c", "Final Cut Pro", "-Fn"], timeout: 20).stdout)
    }
    static func libraries(inOpenFiles list: String) -> [String] {
        Set(list.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("n/"), let end = line.range(of: ".fcpbundle/") else { return nil }
            return String(line[line.index(after: line.startIndex)..<line.index(before: end.upperBound)])
        }).sorted()
    }

    /// A copy that tells Final Cut Pro which library to use, so that it does not have to ask.
    static func addressed(_ xml: URL, to library: URL) throws -> URL {
        let document = try FCPXML.load(xml), root = document.rootElement()!
        root.first("import-options")?.detach()
        root.insertChild(XMLElement("import-options", children: [
            XMLElement("option", ["key": "library location", "value": library.absoluteString]),
            // Link to the media where it is, as our other imports do.
            XMLElement("option", ["key": "copy assets", "value": "0"]),
        ]), at: 0)
        let copy = try Caches.folder("handover").appendingPathComponent("\(UUID().uuidString).fcpxml")
        try FCPXML.data(document, tidy: false).write(to: copy, options: .withoutOverwriting)
        try requireValid(copy)
        return copy
    }

    /// Projects in a library, or nil while it doesn't exist or can't be read yet.
    static func projectCount(_ library: URL) -> Int? {
        guard FileManager.default.fileExists(atPath: library.path), let events = (try? inspect(library))?["events"] as? [JSON] else { return nil }
        return events.reduce(0) { $0 + (($1["timelineCount"] as? NSNumber)?.intValue ?? 0) }
    }

    /// Hands the file over and waits for the project to appear. Final Cut Pro accepts a document at once, but imports it
    /// only after any welcome screen, advert or question has been closed.
    static func handOver(_ xml: URL, library: URL, wait: TimeInterval = 35) throws -> JSON {
        let before = projectCount(library) ?? 0
        try openInApp(xml, library: library)
        let deadline = Date().addingTimeInterval(wait)
        repeat {
            Thread.sleep(forTimeInterval: 1.5)
            if let now = projectCount(library), now > before { return ["imported": true, "library": library.path] }
        } while Date() < deadline
        return ["imported": false, "library": library.path,
                "note": "Final Cut Pro has the file but hasn't imported it yet. It is probably showing a window, such as a welcome screen, an advert or a question about the import. Ask the user to look at Final Cut Pro. Once that window is closed, the import continues by itself, so don't send it again. Check with fcp_library_inspect."]
    }

    /// Apple's documented way to give a running Final Cut Pro something new: open an FCPXML document with it.
    /// https://developer.apple.com/documentation/professional-video-applications/sending-data-programmatically-to-final-cut-pro
    public static func openInApp(_ xml: URL, library: URL) throws {
        let copy = try addressed(xml, to: library), app = try CreatorApp.finalCut.require()
        try waitFor { _ = try await NSWorkspace.shared.open([copy], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
    }
}
