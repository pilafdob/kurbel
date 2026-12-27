import Foundation

/// The product's name. App/Info.plist holds it a second time, for the bundle; scripts/app.sh reads it from there.
public enum Product {
    public static let name = "Kurbel"
    /// The command line tool and the MCP server.
    public static let command = "kurbel"
    public static let bundleID = "io.github.pilafdob.kurbel"
    public static let toolIdentifier = "io.github.pilafdob.kurbel.tool"
}

/// A minimal MCP server for one connected agent: one JSON-RPC message per line, over any transport.
public final class Server {
    public static let version = "0.4.0"
    private static let protocols = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let instructions = """
        Creates and edits work across Apple's Creator Studio apps (Final Cut Pro, Motion, Compressor, Pixelmator Pro, Logic Pro, Keynote, Pages, Numbers). \
        Use the lowest layer that can do the job: (1) Kurbel background tools named after an app — exact, no screen control permission needed; \
        (2) Apple's built-in MCP servers for editing open Keynote, Pages, and Numbers documents (check iwork_servers); \
        (3) your own computer use, if you have one: call turn_take first, so agents don't disturb each other; \
        (4) screen_control_start, for menus, buttons and dialogs, only in apps the user has chosen. \
        Before doing non-trivial work in an app, call app_guide (or read the kurbel://guides/<app> resource) for detailed official workflows, tool recipes, keyboard shortcuts, and pitfalls — covers all 8 Apple Creator Studio apps plus Blender, Affinity (including Affinity's built-in MCP server at localhost:6767/sse), and Xcode (xcrun mcpbridge). \
        For creative craft and quality standards (film directing, good vs. bad editing, Instagram/TikTok/YouTube formats & safe zones, color/LUFS audio standards, motion/thumbnail/print design, 3D PBR/lighting), call craft_context with your task, app, or platform — it filters and caps output so your context stays focused. \
        Existing files are never overwritten, so pick a new name for each version. Confirm with the user before changing existing libraries or user-opened documents. Visually inspect rendered/edited output (preview_frames, pixelmator_preview, screen_look).
        """

    public let session: String
    /// Name the connected client gave itself, such as "claude-code".
    public private(set) var clientName = "unknown"
    /// Called once, when the client has introduced itself.
    public var onInitialize: (() -> Void)?
    private var introduced = false
    private let tools: () -> [Tool]
    private let write: (Data) -> Void
    private let writing = NSLock()
    private let calls = DispatchGroup()

    /// `tools` is asked every time, so the set can change while an agent is connected. Follow a change with `toolsChanged()`.
    public init(session: String = UUID().uuidString, tools: @escaping () -> [Tool], write: @escaping (Data) -> Void) {
        self.session = session; self.tools = tools; self.write = write
    }

    /// Handles one line. Each request gets a thread, so a long render does not block other calls.
    public func receive(_ line: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? JSON else {
            return send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Invalid JSON"]])
        }
        // Handled in order, so the client's name is known before its first call.
        if message["method"] as? String == "initialize" {
            if let reply = handle(message) { send(reply) }
            return
        }
        Thread.detachGroup(calls) { [self] in
            if let reply = handle(message) { send(reply) }
        }
    }

    public func waitForCalls() { calls.wait() }
    public func toolsChanged() { send(["jsonrpc": "2.0", "method": "notifications/tools/list_changed"]) }

    /// Nil for notifications, which get no reply.
    public func handle(_ message: JSON) -> JSON? {
        guard let id = message["id"], let method = message["method"] as? String else { return nil }
        let params = message["params"] as? JSON ?? [:]
        func reply(_ result: JSON) -> JSON { ["jsonrpc": "2.0", "id": id, "result": result] }
        switch method {
        case "initialize":
            // Only the first introduction counts, so a client can't change its name after the user has seen it.
            if !introduced {
                introduced = true
                clientName = (params["clientInfo"] as? JSON)?["name"] as? String ?? clientName
                onInitialize?()
            }
            let asked = params["protocolVersion"] as? String ?? ""
            return reply(["protocolVersion": Self.protocols.contains(asked) ? asked : Self.protocols[0],
                          "capabilities": ["tools": ["listChanged": true], "resources": [:] as JSON],
                          "serverInfo": ["name": Product.command, "version": Self.version], "instructions": Self.instructions])
        case "ping":
            return reply([:])
        case "resources/list":
            return reply(["resources": AppGuides.all.map(\.resourceDefinition) + CraftLibrary.domainResourceDefinitions])
        case "resources/read":
            let uri = params["uri"] as? String ?? ""
            if let guide = AppGuides.resource(uri: uri) {
                return reply(["contents": [["uri": guide.uri, "mimeType": "text/markdown", "text": guide.markdown]]])
            }
            if let craft = CraftLibrary.resource(uri: uri) {
                return reply(["contents": [["uri": craft.uri, "mimeType": "text/markdown", "text": craft.text]]])
            }
            return ["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": "Unknown resource URI '\(uri)'. Call resources/list to see available guides and craft handbooks."]]
        case "tools/list":
            return reply(["tools": tools().map(\.definition)])
        case "tools/call":
            let name = params["name"] as? String ?? "", started = Date()
            do {
                guard let tool = tools().first(where: { $0.name == name }) else { throw BridgeError("Unknown or unavailable tool '\(name)'. Tools that operate app windows need screen_control_start first, and the user can turn apps off.") }
                let content = try tool.call(params["arguments"] as? JSON ?? [:], session: session)
                Log.write("[\(session.prefix(8))] \(name) ok in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
                return reply(["content": content])
            } catch {
                Log.write("[\(session.prefix(8))] \(name) failed: \(error)")
                return reply(["content": textContent("\(error)"), "isError": true])
            }
        default:
            return ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Unknown method \(method)"]]
        }
    }

    private func send(_ message: JSON) {
        guard var data = try? JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes) else { return }
        data.append(0x0A)
        writing.lock(); defer { writing.unlock() }
        write(data)
    }
}

extension Thread {
    /// Own threads rather than the shared pool: tool calls block, and enough of them would starve the pool.
    public static func detachGroup(_ group: DispatchGroup, _ body: @escaping () -> Void) {
        group.enter()
        let thread = Thread { body(); group.leave() }
        thread.stackSize = 4 << 20
        thread.start()
    }
}
