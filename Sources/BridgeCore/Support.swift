import Foundation

public typealias JSON = [String: Any]

/// An error whose text is meant to be read by Claude: say what went wrong and what to do next.
public struct BridgeError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Appends to ~/Library/Logs/Kurbel/bridge.log. stdout is reserved for the MCP protocol.
/// Unit tests provoke errors on purpose, so they write to a temporary file and leave the user's log alone.
public enum Log {
    public static let url = isTesting
        ? FileManager.default.temporaryDirectory.appendingPathComponent("kurbel-tests-\(getpid())/bridge.log")
        : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Kurbel/bridge.log")
    private static let isTesting = ["xctest", "swiftpm-testing-helper"].contains(ProcessInfo.processInfo.processName)
    private static let lock = NSLock()

    public static func write(_ message: String) {
        lock.lock(); defer { lock.unlock() }
        let line = Data("\(Date().ISO8601Format()) [\(getpid())] \(message)\n".utf8)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: url)
        }
    }
}

public struct CommandResult {
    public let status: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    /// stderr without the duplicate-class and font chatter Apple's pro apps print on every launch.
    public var usefulStderr: String {
        stderr.split(separator: "\n")
            .filter { !$0.hasPrefix("objc[") && !$0.contains("image for font") }
            .joined(separator: "\n")
    }
}

public enum Command {
    /// Runs a tool without a shell. Output goes through temporary files so a chatty child cannot fill a pipe
    /// and hang, and stdin is closed so it cannot swallow MCP messages.
    public static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 120) throws -> CommandResult {
        let temp = try TemporaryDirectory()
        let out = temp.url.appendingPathComponent("out"), err = temp.url.appendingPathComponent("err")
        for file in [out, err] { FileManager.default.createFile(atPath: file.path, contents: nil) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: out)
        process.standardError = try FileHandle(forWritingTo: err)
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }

        let started = Date()
        try process.run()
        var timedOut = false
        if done.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if done.wait(timeout: .now() + 3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                done.wait()
            }
        }
        let result = CommandResult(
            status: process.terminationStatus,
            stdout: (try? String(contentsOf: out, encoding: .utf8)) ?? "",
            stderr: (try? String(contentsOf: err, encoding: .utf8)) ?? "",
            timedOut: timedOut)
        let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
        Log.write("run \((executable as NSString).lastPathComponent) \(arguments) -> \(result.status) in \(seconds)s\(timedOut ? " TIMEOUT" : "")")
        if result.status != 0 { Log.write("stderr: \(result.usefulStderr.suffix(2000))") }
        return result
    }
}

/// A private directory removed when the object goes away.
public final class TemporaryDirectory {
    public let url: URL
    public init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("creator-bridge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
}

public enum Paths {
    public static func expand(_ path: String) throws -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw BridgeError("Use an absolute path, not '\(path)'.") }
        return URL(fileURLWithPath: expanded).standardizedFileURL
    }

    public static func existing(_ path: String) throws -> URL {
        let url = try expand(path)
        guard FileManager.default.fileExists(atPath: url.path) else { throw BridgeError("File not found: \(url.path)") }
        return url
    }

    /// Outputs are always new files, so nothing the user made can be overwritten.
    public static func newFile(_ path: String, extensions: [String]) throws -> URL {
        let url = try expand(path)
        guard extensions.contains(url.pathExtension.lowercased()) else {
            throw BridgeError("Output must end in \(extensions.map { "." + $0 }.joined(separator: " or ")): \(url.path)")
        }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw BridgeError("\(url.path) already exists. Choose a new name; existing files are never overwritten.")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return url
    }
}

/// Typed access to tool arguments.
public struct Arguments {
    public let raw: JSON
    /// Identifies the connected agent, so tools can keep agents apart.
    public let session: String
    public init(_ raw: JSON, session: String = "local") { self.raw = raw; self.session = session }

    public func string(_ key: String) throws -> String {
        guard let value = raw[key] as? String, !value.isEmpty else { throw BridgeError("Missing text argument '\(key)'.") }
        return value
    }
    public func optionalString(_ key: String) -> String? { (raw[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    public func double(_ key: String) throws -> Double {
        guard let value = optionalDouble(key) else { throw BridgeError("Missing number argument '\(key)'.") }
        return value
    }
    public func optionalDouble(_ key: String) -> Double? { (raw[key] as? NSNumber)?.doubleValue }
    public func list(_ key: String) -> [Arguments] { (raw[key] as? [JSON] ?? []).map { Arguments($0, session: session) } }
}

public func jsonText(_ value: Any) -> String {
    let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: options) else { return "\(value)" }
    return String(decoding: data, as: UTF8.self)
}
