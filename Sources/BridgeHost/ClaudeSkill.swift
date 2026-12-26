import BridgeCore
import Combine
import Foundation
import Security

/// The Kurbel plugin in the user's own Claude Code. It brings the skill and the tools.
/// The app carries a copy, so the skill always fits the app and nothing is downloaded. It changes only when the user clicks.
@MainActor public final class ClaudeSkill: ObservableObject {
    public enum State: Equatable { case checking, noClaude, none, installed(String), working, failed(String) }
    @Published public private(set) var state = State.checking

    public nonisolated static let id = "\(Product.command)@\(Product.command)"
    /// Runs Claude Code with these arguments and returns what it printed. Nil when Claude Code isn't on this Mac.
    public typealias Runner = @Sendable (_ arguments: [String]) throws -> String?

    private let source: URL, version: String, run: Runner
    private var fixed = false

    public init(source: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Skill"), version: String = Server.version, run: @escaping Runner = ClaudeSkill.claude) {
        self.source = source; self.version = version; self.run = run
    }

    /// For pictures of the settings window: shows this and asks nobody.
    public convenience init(showing state: State) { self.init(run: { _ in nil }); self.state = state; fixed = true }

    /// True when an app update left an older skill behind.
    public var isOld: Bool { if case .installed(let installed) = state { return Release.isNewer(version, than: installed) }; return false }

    public func look() async {
        guard !fixed, state != .working else { return }
        let found = await Self.find(run)
        if state != .working { state = found }
    }

    /// Installs the skill, or brings it up to date.
    public func install() async {
        // Claude Code reads the skill from the app, so the app has to stay where it is.
        guard OwnCopy.isInstalled(source.path) else { state = .failed("Move \(Product.name) to the Applications folder first, and open it there."); return }
        await change { [source, run] in
            let had = try Self.installed(run)
            _ = try run(["plugin", "marketplace", "add", source.path])
            _ = try run(["plugin", "marketplace", "update", Product.command])
            _ = try run(["plugin", had == nil ? "install" : "update", Self.id, "--scope", "user"])
        }
        if case .none = state { state = .failed("Claude Code didn't install the skill.") }
        if isOld { state = .failed("Claude Code kept the older skill.") }
    }

    public func remove() async {
        await change { [run] in
            _ = try run(["plugin", "uninstall", Self.id, "--scope", "user"])
            _ = try? run(["plugin", "marketplace", "remove", Product.command])
        }
        if case .installed = state { state = .failed("Claude Code didn't remove the skill.") }
    }

    private func change(_ work: @escaping @Sendable () throws -> Void) async {
        guard !fixed, state != .working else { return }
        state = .working
        do {
            try await Task.detached { try work() }.value
            state = await Self.find(run)
        } catch { state = .failed("\(error)") }
    }

    private nonisolated static func find(_ run: @escaping Runner) async -> State {
        await Task.detached {
            do {
                guard let list = try run(["plugin", "list", "--json"]) else { return State.noClaude }
                return version(in: list).map(State.installed) ?? State.none
            } catch { return State.failed("\(error)") }
        }.value
    }

    private nonisolated static func installed(_ run: Runner) throws -> String? { try run(["plugin", "list", "--json"]).flatMap(version) }

    /// Only the copy installed for the user counts, not one that belongs to a single project.
    nonisolated static func version(in list: String) -> String? {
        let all = (try? JSONSerialization.jsonObject(with: Data(list.utf8))) as? [JSON] ?? []
        return all.first { $0["id"] as? String == id && $0["scope"] as? String == "user" }?["version"] as? String
    }

    // MARK: Claude Code

    public nonisolated static let claude: Runner = { arguments in
        guard let program = program() else { return nil }
        let result = try Command.run(program, arguments, timeout: 60)
        guard result.status == 0 else {
            throw BridgeError(result.timedOut ? "Claude Code didn't answer within a minute." : "Claude Code refused: \(result.usefulStderr.suffix(300))")
        }
        return result.stdout
    }

    /// The usual places, and only a program that Anthropic signed.
    private nonisolated static func program() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first { path in
            var code: SecStaticCode?, rule: SecRequirement?
            let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            return SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess
                && SecRequirementCreateWithString("anchor apple generic and identifier \"com.anthropic.claude-code\" and certificate leaf[subject.OU] = \"Q6L2SF6YDW\"" as CFString, [], &rule) == errSecSuccess
                && SecStaticCodeCheckValidity(code!, [], rule) == errSecSuccess
        }
    }
}
