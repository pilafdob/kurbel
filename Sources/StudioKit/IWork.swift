import BridgeCore
import Foundation

/// Keynote, Pages and Numbers. Apple's own MCP server, built into each app, edits documents; `iwork_servers` finds it.
/// What it does not offer is files in other formats, so that is the one thing added here.
enum IWork {
    struct Kind {
        let app: ScriptedApp, formats: [String: String]
        /// Besides its own documents, each app reads the matching Microsoft formats.
        let reads: [String]
    }

    static let kinds: [String: Kind] = [
        "keynote": Kind(app: .keynote, formats: ["png": "slide images", "jpg": "slide images", "tiff": "slide images", "m4v": "QuickTime movie",
                                             "pdf": "PDF", "pptx": "Microsoft PowerPoint"], reads: ["key", "pptx", "ppt"]),
        "pages": Kind(app: .pages, formats: ["pdf": "PDF", "docx": "Microsoft Word", "epub": "EPUB", "txt": "unformatted text", "rtf": "formatted text"], reads: ["pages", "docx", "doc", "txt"]),
        "numbers": Kind(app: .numbers, formats: ["pdf": "PDF", "xlsx": "Microsoft Excel", "csv": "CSV"], reads: ["numbers", "xlsx", "xls", "csv"]),
    ]

    // MARK: Exports, which can outlast one tool call

    private final class Job { let started = Date(); var result: Result<JSON, Error>? }
    private static let lock = NSCondition()
    private static var jobs: [String: Job] = [:]

    /// `format` is a file extension. Slide images go into a new folder, everything else to a new file.
    static func export(_ source: URL, with app: String, format: String, output path: String, options: JSON, wait seconds: Double) throws -> JSON {
        guard let kind = kinds[app] else { throw BridgeError("Unknown app '\(app)'.") }
        guard kind.reads.contains(source.pathExtension.lowercased()) else { throw BridgeError("\(kind.app.name) reads \(kind.reads.map { "." + $0 }.joined(separator: ", ")) files here.") }
        guard let name = kind.formats[format] else { throw BridgeError("\(kind.app.name) exports \(kind.formats.keys.sorted().joined(separator: ", ")), not '\(format)'.") }
        let output = try Paths.expand(path), isFolder = name == "slide images"
        guard output.pathExtension.lowercased() == (isFolder ? "" : format) else {
            throw BridgeError(isFolder ? "Slide images are written to a folder, so output must be a new folder without an extension." : "Output must end in .\(format).")
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw BridgeError("\(output.path) already exists. Choose a new name; existing files are never overwritten.")
        }
        // Tested with Keynote 16.0: its scripting refuses .mov files, and writes H.264 whatever codec it is asked for.
        if let codec = options["movie_codec"] as? String, codec != "h264" {
            throw BridgeError("Keynote's scripting can only write H.264 movies; asked for \(codec), it would write H.264 without saying so. For ProRes or transparency the user can choose File > Export To > Movie in Keynote. Leave movie_codec out for an H.264 .m4v.")
        }
        var properties = options
        if isFolder { properties["image_format"] = ["png": "PNG", "jpg": "JPEG", "tiff": "TIFF"][format] }
        if !properties.isEmpty { _ = try kind.app.record(properties, kind: "export options") }  // Reports a wrong option at once.
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)

        let job = Job()
        lock.lock()
        let busy = jobs[output.path].map { $0.result == nil } ?? false
        if !busy { jobs[output.path] = job }
        lock.unlock()
        guard !busy else { throw BridgeError("An export to \(output.path) is already running. Call again with only output to follow it.") }
        Thread.detachNewThread {
            let result = Result { try run(kind.app, source, name: name, output: output, properties: properties) }
            lock.lock(); job.result = result; lock.broadcast(); lock.unlock()
        }
        return try status(of: output, wait: seconds)
    }

    static func status(of output: URL, wait seconds: Double) throws -> JSON {
        lock.lock(); defer { lock.unlock() }
        guard let job = jobs[output.path] else { throw BridgeError("No export to \(output.path) was started since Kurbel opened.") }
        let end = Date().addingTimeInterval(min(max(seconds, 0), 50))
        while job.result == nil, lock.wait(until: end) {}
        guard let result = job.result else { return ["status": "running", "output": output.path, "seconds": Int(Date().timeIntervalSince(job.started))] }
        return try result.get()
    }

    /// Works on a temporary copy, so the document itself is neither changed nor upgraded.
    private static func run(_ app: ScriptedApp, _ source: URL, name: String, output: URL, properties: JSON) throws -> JSON {
        let temp = try TemporaryDirectory(), title = "export-\(UUID().uuidString.prefix(8))"
        let copy = temp.url.appendingPathComponent("\(title).\(source.pathExtension)")
        try WorkingCopy.create(from: source, to: copy)
        return try app.session(seconds: 1800) {
            try app.call("open", on: app.fileReference(copy))
            var found: ScriptedApp.Reference?
            for _ in 0..<80 where found == nil {
                found = try document(titled: title, in: app)
                if found == nil { usleep(250_000) }
            }
            guard let document = found else { throw BridgeError("\(app.name) did not open the document. It may need a password or be showing a dialog.") }
            defer { _ = try? app.call("close", on: document, ["saving": "no"]) }
            var arguments: JSON = ["to": output, "as": name]
            if !properties.isEmpty { arguments["with_properties"] = properties }
            try app.call("export", on: document, arguments)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: output.path, isDirectory: &isFolder) else {
                throw BridgeError("\(app.name) reported success but wrote nothing to \(output.path).")
            }
            var report: JSON = ["status": "done", "output": output.path]
            if isFolder.boolValue {
                let files = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
                report["files"] = files
                // Keynote draws them in the size of the presentation, which can be small.
                if let first = files.first, let image = try? MediaInfo.probe(output.appendingPathComponent(first)) {
                    let width = image.width, height = image.height
                    report["size"] = "\(width)x\(height)"
                    if width < 1920 { report["note"] = "These pictures have the size of the slides, too small for a sharp 1080p video. An m4v with movie_format format1080p is sharper." }
                }
            }
            return report
        }
    }

    /// Finds our copy among the open documents by its unique name, so a document of the user's is never picked.
    private static func document(titled title: String, in app: ScriptedApp) throws -> ScriptedApp.Reference? {
        let ids = try app.get(try app.property("id", of: try app.element("document", .all, of: app.root))) as? [String] ?? []
        for id in ids {
            let document = try app.element("document", .id(id), of: app.root)
            if (try app.get(try app.property("name", of: document)) as? String)?.hasPrefix(title) == true { return document }
        }
        return nil
    }

    // MARK: Apple's MCP servers

    /// Whether each app's own server is up. This only looks: turning it on and approving an agent is up to the user.
    static func servers() throws -> JSON {
        var report: JSON = [:]
        for app in [CreatorApp.keynote, .pages, .numbers] {
            var entry: JSON = ["version": app.version ?? "not installed", "running": app.isRunning]
            if app.isRunning, let url = try listener(app) {
                entry["listening_at"] = url
                entry["add_to_claude_code"] = "claude mcp add --transport http \(app) \(url)"
            }
            report["\(app)"] = entry
        }
        return ["apps": report, "setup": [
            "The user opens the app and a document, then turns on 'Allow external assistants to connect' in the app's Settings > General.",
            "Click Copy URL there and add it to the agent, for example: claude mcp add --transport http keynote <URL>",
            "On the first connection the app asks the user to allow the agent, with Touch ID or a password. Each app has its own server and must stay open.",
        ], "note": "These servers are Apple's and edit open documents. Use keynote_export, pages_export and numbers_export for files in other formats."]
    }

    private static func listener(_ app: CreatorApp) throws -> String? {
        guard let executable = Bundle(url: try app.require())?.executableURL?.lastPathComponent else { return nil }
        let result = try Command.run("/usr/sbin/lsof", ["-nP", "-a", "-c", executable, "-iTCP", "-sTCP:LISTEN", "-Fn"], timeout: 10)
        let port = result.stdout.split(separator: "\n").lazy.compactMap { $0.wholeMatch(of: #/n.*:(\d+)/#)?.1 }.first
        return port.map { "http://127.0.0.1:\($0)/mcp" }
    }
}
