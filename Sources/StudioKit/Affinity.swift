import BridgeCore
import Darwin
import Foundation

/// Affinity (v3+) ships its own built-in MCP server (`liblibmcp.dylib`) and JavaScript engine,
/// and has no macOS `.sdef` scripting dictionary. Mirroring `IWork.swift`, Kurbel discovers
/// Affinity's MCP server rather than reimplementing it, and adds safe working-copy opening.
enum Affinity {
    static let openable = [
        "af", "affinity", "afdesign", "afphoto", "afpub", "aftemplate", "afpackage",
        "svg", "pdf", "psd", "png", "jpg", "jpeg", "tiff", "tif", "webp", "exr",
    ]

    /// Reports whether Affinity is installed, running, and exposing its native local MCP server.
    static func servers() throws -> JSON {
        let installed = CreatorApp.affinity.url != nil
        let running = CreatorApp.affinity.isRunning
        var entry: JSON = [
            "installed": installed,
            "version": CreatorApp.affinity.version ?? "not installed",
            "running": running,
        ]
        if running, let url = try listener() {
            entry["listening_at"] = url
            entry["add_to_claude_code"] = "claude mcp add --transport sse affinity '\(url)'"
        }
        return [
            "affinity": entry,
            "setup": [
                "Open Affinity (v3.1 or later).",
                "Go to Affinity > Settings > Model Context Protocol, turn on 'Enable MCP server', and set your permission boundaries.",
                "Restart Affinity so its local server starts (default http://127.0.0.1:6767/sse).",
                "Connect your MCP client directly to the reported URL.",
            ],
            "note": "Affinity has no .sdef dictionary or headless CLI. Use affinity_open_copy before editing so the user's original file stays untouched.",
        ]
    }

    static func listener() throws -> String? {
        guard let url = CreatorApp.affinity.url,
              let executable = Bundle(url: url)?.executableURL?.resolvingSymlinksInPath() else { return nil }
        let result = try Command.run("/usr/sbin/lsof", [
            "-nP", "-a", "-c", executable.lastPathComponent, "-iTCP", "-sTCP:LISTEN", "-Fpn",
        ], timeout: 10)
        guard result.status == 0, !result.timedOut else { return nil }

        // lsof -c matches prefixes, including helpers. Check the actual executable.
        let candidates = listenerURLs(result.stdout) { pid in
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0
                && String(cString: buffer) == executable.path
        }
        for candidate in candidates.prefix(4) {
            // SSE stays open after the initial endpoint event. Bound the read and bypass proxies.
            let response = try Command.run("/usr/bin/curl", [
                "-q", "--noproxy", "*", "--silent", "--include", "--no-buffer",
                "--max-time", "1", "--max-filesize", "16384",
                "-H", "Accept: text/event-stream", candidate,
            ], timeout: 2)
            guard !response.timedOut, response.status == 0 || response.status == 28 else { continue }
            if isMCPStream(response.stdout) { return candidate }
        }
        return nil
    }

    static func listenerURLs(_ output: String, ownsPID: (pid_t) -> Bool) -> [String] {
        var owned = false
        var urls: [String] = []
        for line in output.split(whereSeparator: { $0.isNewline }) {
            if line.first == "p" {
                owned = pid_t(line.dropFirst()).map { $0 > 0 && ownsPID($0) } ?? false
                continue
            }
            guard owned, let match = line.wholeMatch(of: #/n(127\.0\.0\.1|\[::1\]):([0-9]{1,5})/#),
                  let port = UInt16(match.2), port > 0 else { continue }
            let url = "http://\(match.1):\(port)/sse"
            if !urls.contains(url) { urls.insert(url, at: port == 6767 ? 0 : urls.count) }
        }
        return urls
    }

    static func isMCPStream(_ response: String) -> Bool {
        let parts = response.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        guard let head = parts.first, head.hasPrefix("HTTP/"),
              head.split(separator: "\n").first?.split(separator: " ").dropFirst().first == "200",
              head.lowercased().split(separator: "\n").contains(where: {
                  $0.wholeMatch(of: #/content-type:\s*text\/event-stream\s*(;.*)?/#) != nil
              }) else { return false }
        return parts.dropFirst().dropLast().contains { event in
            let lines = event.split(separator: "\n")
            return lines.contains { $0.wholeMatch(of: #/event: *endpoint/#) != nil }
                && lines.contains { $0.wholeMatch(of: #/data: *\/[^\/\s]\S*/#) != nil }
        }
    }

    /// Opens a temporary working copy of a document in Affinity in the background, so the original never changes.
    static func openCopy(_ path: String) throws -> JSON {
        let source = try Paths.existing(path)
        let ext = source.pathExtension.lowercased()
        guard openable.contains(ext) else {
            throw BridgeError("Affinity opens \(openable.joined(separator: ", ")) files here, not .\(ext).")
        }
        let appURL = try CreatorApp.affinity.require()
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("creator-bridge/documents/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent(source.lastPathComponent)
        do {
            try WorkingCopy.create(from: source, to: copy)
            let result = try Command.run("/usr/bin/open", ["-g", "-a", appURL.path, copy.path], timeout: 30)
            guard result.status == 0 else {
                throw BridgeError("Affinity did not accept the file: \(result.usefulStderr)")
            }
            return [
                "original": source.path,
                "working_copy": copy.path,
                "note": "Opened a copy in Affinity in the background. Edit it through Affinity's MCP server and export to a new path.",
            ]
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
