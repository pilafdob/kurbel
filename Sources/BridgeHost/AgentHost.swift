import BridgeCore
import Foundation

/// One connected agent, as shown to the user.
public struct Agent: Identifiable {
    public let id: String
    public let client: Client
    public let since: Date
    /// Apps it may operate on screen.
    public let control: Set<CreatorApp>

    public init(id: String, client: Client, since: Date, control: Set<CreatorApp>) {
        self.id = id; self.client = client; self.since = since; self.control = control
    }

    public var title: String { client.name == "unknown" || client.name.isEmpty ? client.displayName : client.name }
}

/// One tool call, from start to end. A render lasts until its file is finished.
public struct Work: Identifiable {
    public let id: UUID
    public let session: String
    public let agent: String
    public let tool: String
    public let started: Date
    public var ended: Date?
    public var failure: String?
    var output: URL?

    public init(id: UUID = UUID(), session: String, agent: String, tool: String, started: Date, ended: Date? = nil, failure: String? = nil) {
        self.id = id; self.session = session; self.agent = agent; self.tool = tool; self.started = started; self.ended = ended; self.failure = failure
    }

    public var title: String { ToolOwner.title(tool) }
}

/// Serves every connected agent and keeps track of what they do.
public final class AgentHost {
    public let gate: Gate
    /// Called after any change, on any thread.
    public var onChange: (() -> Void)?

    private final class Connection {
        let server: Server, handle: FileHandle, since = Date()
        var client: Client
        init(server: Server, handle: FileHandle, client: Client) { self.server = server; self.handle = handle; self.client = client }
    }

    private let background: () -> [Tool]
    private let screen: ScreenControl
    private let lock = NSLock()
    private var connections: [String: Connection] = [:]
    private var history: [Work] = []

    public init(gate: Gate, background: @escaping () -> [Tool], screen: ScreenControl) {
        self.gate = gate; self.background = background; self.screen = screen
        gate.onChange = { [weak self] in self?.onChange?() }
        gate.onGrant = { [weak self] session, apps in
            guard let self else { return }
            if apps.isEmpty { screen.release(session) }
            let server = locked { self.connections[session]?.server }
            // Off this thread: the gate is locked here, and a client that doesn't read could block the write.
            if let server { Thread.detachNewThread { server.toolsChanged() } }
        }
    }

    // MARK: Connections

    /// Runs until the agent disconnects and its last calls have ended.
    public func serve(_ handle: FileHandle, _ peer: Peer) {
        let session = UUID().uuidString
        let server = Server(session: session, tools: { [weak self] in self?.tools(for: session) ?? [] }, write: { try? handle.write(contentsOf: $0) })
        let connection = Connection(server: server, handle: handle, client: Identify.client(pid: peer.pid, token: peer.token, name: server.clientName))
        server.onInitialize = { [weak self, weak server] in
            guard let self, let server else { return }
            locked { connection.client.name = Identify.clean(server.clientName, limit: 60) }
            onChange?()
        }
        locked { connections[session] = connection }
        Log.write("host: [\(session.prefix(8))] connected from \(connection.client.displayName), \(connection.client.program?.path ?? "unknown program")")
        onChange?()

        forEachLine(in: handle, server.receive)
        // Screen control ends right away. Background calls may finish and answer.
        gate.end(session: session)
        screen.end(session)
        server.waitForCalls()
        locked { connections[session] = nil }
        try? handle.close()
        Log.write("host: [\(session.prefix(8))] disconnected")
        onChange?()
    }

    /// Ends all screen control, halfway through an action if need be, and blocks every tool until `resume`.
    public func stopAll() { gate.stopAll(); screen.stop() }
    public func resume() { screen.resume(); gate.resume() }

    /// The user takes screen control away from this agent. It has to ask again.
    public func endControl(_ session: String) {
        guard let client = locked({ connections[session]?.client }) else { return gate.end(session: session) }
        gate.revoke(session: session, client: client)
    }

    public func disconnect(_ session: String) {
        guard let connection = locked({ connections[session] }) else { return }
        endControl(session)
        shutdown(connection.handle.fileDescriptor, SHUT_RDWR)
    }

    public var agents: [Agent] {
        locked { connections.map { ($0.key, $0.value.client, $0.value.since) } }
            .map { Agent(id: $0.0, client: $0.1, since: $0.2, control: gate.apps(for: $0.0)) }
            .sorted { $0.since < $1.since }
    }

    /// Newest last. Keeps the last 500 calls.
    public var work: [Work] { locked { history } }

    // MARK: Tools

    /// Checked on every list and every call, so a change in Settings applies at once.
    func tools(for session: String) -> [Tool] {
        let policy = gate.policy, control = gate.apps(for: session)
        var tools = background().filter { policy.allows(tool: $0.name) }.map { tracked($0, session) { [gate] in gate.isStopped ? Gate.stoppedText : nil } }
        tools += screen.coordination().map { tracked($0, session) { [gate] in gate.isStopped ? Gate.stoppedText : nil } }
        tools.append(startTool(session))
        if !control.isEmpty {
            tools += screen.tools().map { tracked($0, session) { [gate] in
                gate.apps(for: session).isEmpty ? "Screen control has ended. Call screen_control_start to ask for it again." : nil
            } }
            tools.append(stopTool(session))
        }
        return tools
    }

    private func startTool(_ session: String) -> Tool {
        Tool(name: "screen_control_start", description: """
            Ask the user to let you see app windows and use their menus, buttons, lists and text fields. Dragging and drawing usually don't work. This works only for apps the user has chosen in Settings, which are none by default. \
            For Final Cut Pro this also brings fcp_share, which exports finished movies. Otherwise use it only when no background tool can do the job. If you have your own computer use, take a turn with turn_take and use that instead. Ask only for the apps you need. \
            The user sees your reason and has 50 seconds to answer. Their yes counts until your program quits, so asking for the same apps again needs no new answer. After approval new tools appear; list the tools again if they don't.
            """,
             schema: Schema.object([
                "apps": ["type": "array", "items": ["type": "string", "enum": CreatorApp.allCases.map(\.title)], "minItems": 1, "description": "Apps you need to operate"],
                "reason": Schema.field("string", "One plain sentence for the user: what you want to do in these apps"),
             ], required: ["apps", "reason"]), readOnly: false) { [weak self] arguments in
            guard let self, let client = locked({ self.connections[session]?.client }) else { throw BridgeError("This connection has closed.") }
            let apps = try gate.start(session: session, client: client, apps: arguments.raw["apps"] as? [String] ?? [], reason: try arguments.string("reason"))
            return textContent(["allowed_apps": apps.map(\.title).sorted(), "tools": screen.tools().map(\.name) + ["screen_control_stop"],
                                "note": "Call screen_control_stop when you are done, unless another agent on this connection still needs it. The user can end this at any time."] as JSON)
        }
    }

    private func stopTool(_ session: String) -> Tool {
        Tool(name: "screen_control_stop", description: "Give screen control back, along with any turns you hold. Call it as soon as neither you nor another agent on this connection, such as a subagent, needs to operate app windows. You can start again later without a new question.",
             schema: Schema.object([:]), readOnly: false) { [gate] _ in
            gate.end(session: session)
            return textContent("Screen control has ended.")
        }
    }

    /// Checks the gate again when the tool runs, and records the call.
    private func tracked(_ tool: Tool, _ session: String, refuse: @escaping () -> String?) -> Tool {
        Tool(name: tool.name, description: tool.description, schema: tool.schema, readOnly: tool.readOnly) { [weak self] arguments in
            if let reason = refuse() { throw BridgeError(reason) }
            guard let self else { return try tool.run(arguments) }
            let id = begin(tool.name, session)
            do {
                let result = try tool.run(arguments)
                finish(id, render: tool.name == "render" ? arguments.optionalString("output") : nil)
                return result
            } catch {
                finish(id, failure: "\(error)")
                throw error
            }
        }
    }

    // MARK: History

    private func begin(_ tool: String, _ session: String) -> UUID {
        let work = locked { () -> Work in
            let name = connections[session].map { Agent(id: session, client: $0.client, since: $0.since, control: []).title } ?? "Agent"
            let work = Work(session: session, agent: name, tool: tool, started: Date())
            history.append(work)
            if history.count > 500, let old = history.firstIndex(where: { $0.ended != nil }) { history.remove(at: old) }
            return work
        }
        onChange?()
        return work.id
    }

    private func finish(_ id: UUID, failure: String? = nil, render: String? = nil) {
        // The render tool can return while Compressor still works.
        let output = render.flatMap { try? Paths.expand($0) }.flatMap { Compressor.status($0).state == "Successful" ? nil : $0 }
        locked {
            guard let index = history.lastIndex(where: { $0.id == id }) else { return }
            history[index].failure = failure
            history[index].output = output
            if output == nil { history[index].ended = Date() }
        }
        onChange?()
    }

    /// Ends renders whose file is finished. The app calls this every few seconds, off the main thread.
    public func checkRenders() {
        for work in locked({ history.filter { $0.ended == nil && $0.output != nil } }) {
            let state = Compressor.status(work.output!).state
            if state == "Successful" { finish(work.id) }
            if state == "Not found", Date().timeIntervalSince(work.started) > 300 { finish(work.id, failure: "Compressor never started this render.") }
            if state == "Stalled" { finish(work.id, failure: "Compressor stopped writing the file. Look at the job in Compressor's Active tab.") }
        }
    }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
}
