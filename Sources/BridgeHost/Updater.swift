import BridgeCore
import Combine
import CryptoKit
import Foundation
import Security

/// A version published on GitHub.
public struct Release: Equatable {
    public static let repository = "pilafdob/kurbel"
    static let download = "\(Product.name).dmg"

    public let version: String
    /// What the maker wrote about it.
    public let notes: String
    /// The disk image with the ready-made app, and its SHA-256 as GitHub states it.
    public let app: URL?
    let checksum: String?
    public var source: URL { URL(string: "https://github.com/\(Self.repository)/archive/refs/tags/v\(version).tar.gz")! }

    /// Reads GitHub's answer. Nil for drafts, previews, and names that aren't a version.
    public init?(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? JSON, json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let tag = json["tag_name"] as? String, tag.wholeMatch(of: #/v[0-9]{1,4}(\.[0-9]{1,4}){1,2}/#) != nil else { return nil }
        version = String(tag.dropFirst())
        notes = String((json["body"] as? String ?? "").prefix(6000))
        let file = (json["assets"] as? [JSON])?.first { $0["name"] as? String == Self.download }
        checksum = (file?["digest"] as? String).flatMap { $0.wholeMatch(of: #/sha256:([0-9a-f]{64})/#).map { String($0.1) } }
        app = (file?["browser_download_url"] as? String).flatMap(URL.init(string:)).flatMap {
            $0.scheme == "https" && $0.host() == "github.com" && $0.path.hasPrefix("/\(Self.repository)/releases/download/\(tag)/") ? $0 : nil
        }
    }

    /// 0.10 is newer than 0.9, and 1.0 is the same as 1.0.0.
    public static func isNewer(_ one: String, than other: String) -> Bool {
        func parts(_ text: String) -> [Int] { var all = text.split(separator: ".").map { Int($0) ?? 0 }; while all.last == 0 { all.removeLast() }; return all }
        return parts(other).lexicographicallyPrecedes(parts(one))
    }
}

/// Where versions come from, so tests need no network.
public struct ReleaseSource {
    public var latest: () async throws -> Release
    public var fetch: (URL, _ to: URL) async throws -> Void
    public init(latest: @escaping () async throws -> Release, fetch: @escaping (URL, URL) async throws -> Void) { self.latest = latest; self.fetch = fetch }

    /// Asks without signing in, and sends nothing about the user or the Mac.
    public static let gitHub: ReleaseSource = {
        func get(_ url: URL) async throws -> (URL, Int) {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue(Product.name, forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral); defer { session.finishTasksAndInvalidate() }
            do {
                let (file, answer) = try await session.download(for: request)
                return (file, (answer as? HTTPURLResponse)?.statusCode ?? 0)
            } catch { throw BridgeError("GitHub can't be reached right now.") }
        }
        return ReleaseSource(latest: {
            let (file, status) = try await get(URL(string: "https://api.github.com/repos/\(Release.repository)/releases/latest")!)
            defer { try? FileManager.default.removeItem(at: file) }
            if status == 404 { throw BridgeError("No version has been published yet.") }
            guard status == 200, let release = Release(try Data(contentsOf: file)) else { throw BridgeError("GitHub didn't answer properly (\(status)). Try again later.") }
            return release
        }, fetch: { url, place in
            let (file, status) = try await get(url)
            guard status == 200 else { try? FileManager.default.removeItem(at: file); throw BridgeError("The download failed (\(status)). Try again later.") }
            try FileManager.default.moveItem(at: file, to: place)
        })
    }()
}

/// Looks for a newer version and installs it when the user clicks. Nothing is downloaded before that.
///
/// A copy from the DMG is replaced by the new DMG's app. A copy the user built is built again from the new source, so it
/// keeps their certificate, and with it the permissions macOS gave it. Both trust the repository, like the first installation did.
@MainActor public final class Updater: ObservableObject {
    public enum State: Equatable { case idle, checking, current, available, installing(String), failed(String) }
    @Published public private(set) var state = State.idle
    @Published public private(set) var release: Release?

    private let version: String, app: URL, source: ReleaseSource, defaults: UserDefaults
    /// False for a copy from the DMG.
    public let buildsFromSource: Bool
    /// Set by the app. Installing restarts it, which would cut off agents in the middle of their work.
    public var isBusy: () -> Bool = { false }

    public nonisolated static let automatic = "checksForUpdates"
    private static let lastCheck = "lastUpdateCheck", target = "updatingTo"

    public init(version: String = Server.version, app: URL = Bundle.main.bundleURL, source: ReleaseSource = .gitHub, defaults: UserDefaults = .standard, buildsFromSource: Bool = !OwnCopy.isFromDownload) {
        self.version = version; self.app = app; self.source = source; self.defaults = defaults; self.buildsFromSource = buildsFromSource
    }

    // MARK: Looking

    /// Once a day, unless the user turned it off. Failing then isn't worth a message.
    public func checkIfDue(now: Date = Date()) async {
        guard defaults.bool(forKey: Self.automatic), now.timeIntervalSince(defaults.object(forKey: Self.lastCheck) as? Date ?? .distantPast) > 86_400 else { return }
        await check(quietly: true)
    }

    public func check(quietly: Bool = false) async {
        switch state { case .checking, .installing: return; default: break }
        state = .checking
        defaults.set(Date(), forKey: Self.lastCheck)
        do {
            let found = try await source.latest()
            release = Release.isNewer(found.version, than: version) ? found : nil
            state = release == nil ? .current : .available
        } catch { state = quietly ? .idle : .failed("\(error)") }
    }

    // MARK: Installing

    public func install() async {
        guard let release else { return }
        switch state { case .checking, .installing: return; default: break }
        guard !isBusy() else { state = .failed("Agents are working. Update when they have finished, because \(Product.name) restarts."); return }
        guard buildsFromSource || OwnCopy.isInstalled(app.path) else { state = .failed("Move \(Product.name) to the Applications folder first, and open it there."); return }
        state = .installing("Downloading…")
        do {
            let folder = Self.folder.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defaults.set(release.version, forKey: Self.target)
            if !buildsFromSource {
                guard let ready = release.app, let checksum = release.checksum else { throw BridgeError("This version has no download. Look at its page on GitHub.") }
                let image = folder.appendingPathComponent(Release.download)
                try await source.fetch(ready, image)
                let new = try await Self.open(image, checksum: checksum, in: folder, version: release.version)
                do { _ = try FileManager.default.replaceItemAt(app, withItemAt: new) }
                catch { throw BridgeError("macOS didn't let \(Product.name) replace itself. Download the new version from GitHub instead. (\(error.localizedDescription))") }
                try await Self.restart(app)
            } else {
                let archive = folder.appendingPathComponent("source.tar.gz")
                try await source.fetch(release.source, archive)
                let code = try await Self.unpack(archive, in: folder, version: release.version)
                state = .installing("Building on this Mac. This takes a minute or two…")
                try await Self.build(code)
            }
        } catch {
            defaults.removeObject(forKey: Self.target)
            Log.write("update: \(error)")
            state = .failed("\(error)")
        }
    }

    private nonisolated static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/\(Product.name)/Updates")

    /// Removes what earlier updates downloaded and built. Not while one is running: this app is then still the old one.
    public func cleanUp() {
        if case .installing = state { return }
        try? FileManager.default.removeItem(at: Self.folder)
    }

    /// Called at launch. Says how the update that restarted the app went.
    public func finishedUpdate() -> (version: String, worked: Bool)? {
        guard let wanted = defaults.string(forKey: Self.target) else { return nil }
        defaults.removeObject(forKey: Self.target)
        return (wanted, !Release.isNewer(wanted, than: version))
    }

    /// Unpacks a source archive and returns its folder, if it is the version it should be.
    nonisolated static func unpack(_ archive: URL, in folder: URL, version: String) async throws -> URL {
        let place = folder.appendingPathComponent("source")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try await run("/usr/bin/tar", ["-xzf", archive.path, "-C", place.path, "--strip-components", "1"])
        let info = NSDictionary(contentsOf: place.appendingPathComponent("App/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version, info?["CFBundleIdentifier"] as? String == Product.bundleID,
              FileManager.default.fileExists(atPath: place.appendingPathComponent("scripts/app.sh").path) else {
            throw BridgeError("The download isn't \(Product.name) \(version), so nothing was changed.")
        }
        return place
    }

    /// The same script as for a first installation. It signs with the user's certificate, tests the new app, keeps a backup
    /// and puts the old one back if the new one doesn't start. It also quits this app, so its messages go to a file.
    private nonisolated static func build(_ code: URL) async throws {
        let log = Log.url.deletingLastPathComponent().appendingPathComponent("update.log")
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log), process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["scripts/app.sh"]
        process.currentDirectoryURL = code
        process.standardInput = FileHandle.nullDevice; process.standardOutput = output; process.standardError = output
        let status = try await withCheckedThrowingContinuation { (next: CheckedContinuation<Int32, Error>) in
            process.terminationHandler = { next.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { next.resume(throwing: error) }
        }
        // Reaching this line means that this app was not replaced.
        let last = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").last.map(String.init) ?? "status \(status)"
        throw BridgeError("The new version couldn't be built or started, so you still have \(Server.version). \(last) Details are in \(log.path).")
    }

    /// Takes the app out of a disk image, if it is the file GitHub lists and holds the version it should.
    nonisolated static func open(_ image: URL, checksum: String, in folder: URL, version: String) async throws -> URL {
        let sum = SHA256.hash(data: try Data(contentsOf: image, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard sum == checksum else { throw BridgeError("The download is damaged or isn't the published one, so nothing was changed.") }
        let disk = folder.appendingPathComponent("disk"), new = folder.appendingPathComponent("\(Product.name).app")
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        try await run("/usr/bin/hdiutil", ["attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk.path])
        let copied: Result<Void, Error>
        do { try await run("/usr/bin/ditto", [disk.appendingPathComponent("\(Product.name).app").path, new.path]); copied = .success(()) } catch { copied = .failure(error) }
        try? await run("/usr/bin/hdiutil", ["detach", disk.path, "-force"])
        try copied.get()
        try verify(new, version: version)
        return new
    }

    /// The signature shows that no file was changed. It doesn't say who made the app; the checksum from GitHub stands for that.
    nonisolated static func verify(_ new: URL, version: String) throws {
        var code: SecStaticCode?, rule: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(Product.bundleID)\"" as CFString, [], &rule) == errSecSuccess,
              SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess,
              NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String == version else {
            throw BridgeError("The download isn't an intact \(Product.name) \(version), so nothing was changed.")
        }
    }

    /// A little program outlives this app, waits until it is gone and opens the new one.
    private nonisolated static func restart(_ app: URL) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open -g \"$2\"", "restart", "\(getpid())", app.path]
        try process.run()
        kill(getpid(), SIGTERM)
        try await Task.sleep(for: .seconds(20))
        throw BridgeError("The update is in place. Quit \(Product.name) and open it again to use it.")
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String]) async throws {
        let result = try await Task.detached { try Command.run(tool, arguments, timeout: 120) }.value
        guard result.status == 0 else { throw BridgeError("The download couldn't be unpacked, so nothing was changed.") }
    }
}
