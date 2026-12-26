import BridgeCore
import Foundation
import Testing
@testable import BridgeHost

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../..")

private func answer(tag: String = "v9.1.0", asset: String? = nil, _ more: JSON = [:]) -> Data {
    let assets: [JSON] = asset.map { [["name": "Kurbel.zip", "browser_download_url": $0]] } ?? []
    return try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "body": "News", "assets": assets].merging(more) { $1 })
}

@MainActor private func updater(_ version: String = "1.0.0", _ defaults: UserDefaults = scratch(), latest: @escaping () async throws -> Release,
                                fetch: @escaping (URL, URL) async throws -> Void = { _, _ in throw BridgeError("no download expected") }) -> Updater {
    Updater(version: version, app: URL(fileURLWithPath: "/nowhere/Kurbel.app"), source: ReleaseSource(latest: latest, fetch: fetch), defaults: defaults)
}
private func scratch() -> UserDefaults { UserDefaults(suiteName: "kurbel-test-\(UUID().uuidString)")! }

@MainActor @Suite struct UpdateTests {
    @Test func readsOnlyRealReleasesOfThisProject() throws {
        let plain = try #require(Release(answer()))
        #expect(plain.version == "9.1.0" && plain.app == nil && plain.notes == "News")
        #expect(plain.source.absoluteString == "https://github.com/pilafdob/kurbel/archive/refs/tags/v9.1.0.tar.gz")
        #expect(Release(answer(asset: "https://github.com/pilafdob/kurbel/releases/download/v9.1.0/Kurbel.zip"))?.app != nil)
        for elsewhere in ["https://example.com/Kurbel.zip", "http://github.com/pilafdob/kurbel/releases/download/v9.1.0/Kurbel.zip",
                          "https://github.com/other/kurbel/releases/download/v9.1.0/Kurbel.zip", "https://github.com/pilafdob/kurbel/releases/download/v1.0.0/Kurbel.zip"] {
            #expect(Release(answer(asset: elsewhere))?.app == nil)
        }
        for tag in ["9.1.0", "v9", "v9.1.0-beta", "v9.1.0/../../x", "latest"] { #expect(Release(answer(tag: tag)) == nil) }
        #expect(Release(answer(["draft": true])) == nil && Release(answer(["prerelease": true])) == nil && Release(Data("nope".utf8)) == nil)
    }

    @Test func comparesVersionsAsNumbers() {
        #expect(Release.isNewer("0.10.0", than: "0.9.9") && Release.isNewer("1.0", than: "0.9") && Release.isNewer("1.0.1", than: "1.0"))
        #expect(!Release.isNewer("1.0", than: "1.0.0") && !Release.isNewer("0.2.0", than: "0.3.0"))
    }

    @Test func offersOnlyNewerVersions() async {
        let new = updater(latest: { Release(answer())! })
        await new.check()
        #expect(new.state == .available && new.release?.version == "9.1.0")
        let current = updater("9.1.0", latest: { Release(answer())! })
        await current.check()
        #expect(current.state == .current && current.release == nil)
    }

    @Test func automaticChecksComeOnceADayAndFailQuietly() async {
        let defaults = scratch(); var asked = 0
        let updater = updater("1.0.0", defaults, latest: { asked += 1; throw BridgeError("offline") })
        await updater.checkIfDue()
        #expect(asked == 0, "the user turned it off")
        defaults.set(true, forKey: Updater.automatic)
        await updater.checkIfDue(); await updater.checkIfDue()
        #expect(asked == 1 && updater.state == .idle)
        await updater.checkIfDue(now: Date().addingTimeInterval(90_000))
        #expect(asked == 2)
        await updater.check()
        #expect(updater.state == .failed("offline"))
    }

    @Test func waitsForAgentsAndDownloadsNothingBefore() async {
        var fetched = 0
        let updater = updater(latest: { Release(answer())! }, fetch: { _, _ in fetched += 1; throw BridgeError("stop here") })
        await updater.install()
        await updater.check()
        updater.isBusy = { true }
        await updater.install()
        #expect(fetched == 0)
        updater.isBusy = { false }
        await updater.install()
        #expect(fetched == 1 && updater.state == .failed("stop here") && updater.finishedUpdate() == nil)
    }

    @Test func refusesSourceThatIsSomethingElse() async throws {
        let temp = try TemporaryDirectory(), code = temp.url.appendingPathComponent("kurbel-x")
        for folder in ["App", "scripts"] { try FileManager.default.createDirectory(at: code.appendingPathComponent(folder), withIntermediateDirectories: true) }
        try FileManager.default.copyItem(at: root.appendingPathComponent("App/Info.plist"), to: code.appendingPathComponent("App/Info.plist"))
        try "".write(to: code.appendingPathComponent("scripts/app.sh"), atomically: true, encoding: .utf8)
        let archive = temp.url.appendingPathComponent("source.tar.gz")
        _ = try Command.run("/usr/bin/tar", ["-czf", archive.path, "-C", temp.url.path, "kurbel-x"])
        let good = try await Updater.unpack(archive, in: temp.url.appendingPathComponent("a"), version: Server.version)
        #expect(FileManager.default.fileExists(atPath: good.appendingPathComponent("scripts/app.sh").path))
        await #expect(throws: BridgeError.self) { try await Updater.unpack(archive, in: temp.url.appendingPathComponent("b"), version: "9.1.0") }
    }

    @Test func refusesAnAppSignedBySomeoneElse() {
        // Both are signed by Apple, but neither is Kurbel.
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        #expect(throws: BridgeError.self) { try Updater.verify(calculator, like: calculator, version: "1.0") }
    }

    // MARK: Skill

    /// Stands in for Claude Code and remembers what it was asked.
    final class FakeClaude: @unchecked Sendable {
        var version: String?, asked: [String] = [], offers: String
        init(_ version: String?, offers: String = "1.1.0") { self.version = version; self.offers = offers }
        func run(_ arguments: [String]) throws -> String? {
            asked.append(arguments.joined(separator: " "))
            switch arguments[1] {
            case "install", "update": version = offers
            case "uninstall": version = nil
            case "list":
                let other: JSON = ["id": "kurbel@kurbel", "scope": "project", "version": "0.0.1"]
                return jsonText([other] + (version.map { [["id": "kurbel@kurbel", "scope": "user", "version": $0]] } ?? []))
            default: break
            }
            return ""
        }
    }
    func skill(_ claude: FakeClaude) -> ClaudeSkill { ClaudeSkill(source: URL(fileURLWithPath: "/x/Skill"), version: "1.1.0", run: claude.run) }

    @Test func installsUpdatesAndRemovesTheSkill() async {
        let claude = FakeClaude(nil), skill = skill(claude)
        await skill.look()
        #expect(skill.state == .none)
        await skill.install()
        #expect(skill.state == .installed("1.1.0") && !skill.isOld)
        #expect(claude.asked.contains("plugin marketplace add /x/Skill") && claude.asked.contains("plugin install kurbel@kurbel --scope user"))
        claude.version = "1.0.0"
        await skill.look()
        #expect(skill.isOld)
        await skill.install()
        #expect(claude.asked.contains("plugin update kurbel@kurbel --scope user") && !skill.isOld)
        await skill.remove()
        #expect(skill.state == .none)
    }

    @Test func saysWhenTheSkillStayedOldOrClaudeIsMissing() async {
        let stuck = skill(FakeClaude("1.0.0", offers: "1.0.0"))
        await stuck.install()
        #expect(stuck.state == .failed("Claude Code kept the older skill."))
        let missing = ClaudeSkill(run: { _ in nil })
        await missing.look()
        #expect(missing.state == .noClaude)
    }

    @Test func theSkillHasTheVersionOfTheApp() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("plugin/.claude-plugin/plugin.json"))
        #expect((try JSONSerialization.jsonObject(with: data) as? JSON)?["version"] as? String == Server.version)
    }

    /// The skill names tools. Each has to exist.
    @Test func theSkillNamesOnlyRealTools() throws {
        let text = try String(contentsOf: root.appendingPathComponent("plugin/skills/kurbel/SKILL.md"), encoding: .utf8)
        let sources = try #require(FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        let names = Set(text.matches(of: #/`((?:fcp|motion|pixelmator|logic|blender|iwork|affinity|turn|preview|media|craft|app)_[a-z_]+)`/#).map { String($0.1) })
        #expect(names.count > 10)
        for name in names { #expect(sources.contains("\"\(name)\""), "\(name)") }
    }
}
