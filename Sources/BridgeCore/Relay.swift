import Foundation

/// Forwards one agent's MCP messages to the app, and survives the app restarting.
/// After a restart it introduces the client again. Tool calls that were running are answered with an error, never sent
/// twice, because the first attempt may have changed something. Screen control is not restored: the user is asked again.
/// While the user keeps the app closed, it answers for the app, without tools, and passes everything on once the app is open.
public final class Relay {
    private static let ownID = "\(Product.command)-reconnect"
    /// Requests without side effects, safe to send again.
    private static let repeatable: Set<String> = ["initialize", "ping", "tools/list", "resources/list", "resources/read"]

    public var onInputClosed: (() -> Void)?
    private let connect: () throws -> FileHandle
    private let wasQuit: () -> Bool
    private let standIn = Server(tools: { [] }, write: { _ in })
    private let output: (Data) -> Void
    private let patience: TimeInterval
    private let state = NSCondition()
    private let writing = NSLock()
    private var app: FileHandle?
    private var introduction: JSON?
    private var ready: Data?
    private var unanswered: [String: (id: Any, method: String, line: Data)] = [:]
    private var inputClosed = false

    /// `patience` is how long a new request waits for the app to come back before it fails.
    /// Without an `app`, it starts by waiting for one.
    public init(app: FileHandle?, patience: TimeInterval = 15, wasQuit: @escaping () -> Bool = { BridgeSocket.wasQuit },
                connect: @escaping () throws -> FileHandle, output: @escaping (Data) -> Void) {
        self.app = app; self.patience = patience; self.wasQuit = wasQuit; self.connect = connect; self.output = output
    }

    /// Returns when the client has closed its side and running calls have been answered.
    public func run(input: FileHandle) {
        Thread.detachNewThread { [self] in
            forEachLine(in: input, fromClient)
            onInputClosed?()
            state.lock(); defer { state.unlock() }
            inputClosed = true
            if let app { shutdown(app.fileDescriptor, SHUT_WR) }
        }
        while true {
            if let current = locked({ app }) {
                forEachLine(in: current, fromApp)
                guard dropped() else { return }
            }
            while !reconnect() {
                if locked({ inputClosed }) { return }
                usleep(500_000)
            }
        }
    }

    private func fromClient(_ line: Data) {
        let message = (try? JSONSerialization.jsonObject(with: line)) as? JSON
        let method = message?["method"] as? String ?? ""
        state.lock(); defer { state.unlock() }
        let deadline = Date().addingTimeInterval(patience)
        while app == nil, !wasQuit(), state.wait(until: deadline) {}
        if method == "initialize" { introduction = message }
        if method == "notifications/initialized" { ready = line }
        if let id = message?["id"], !method.isEmpty {
            if app == nil, wasQuit(), let message { return answerClosed(message, id: id, method: method) }
            guard app != nil else { return emit(Self.failure(id, "\(Product.name) is not running. Ask the user to open it, then try again.")) }
            unanswered["\(id)"] = (id, method, line)
        }
        // A failed write means the app is gone. The reading side notices and answers what is left.
        try? app?.write(contentsOf: line + Data([0x0A]))
    }

    private func answerClosed(_ message: JSON, id: Any, method: String) {
        let closed = "The user quit \(Product.name), so its tools are unavailable. Don't open it yourself. If you need it, ask the user to open it; the tools then appear without a new session."
        if method == "tools/call" { return emit(Self.failure(id, closed)) }
        guard var reply = standIn.handle(message) else { return }
        if method == "initialize", var result = reply["result"] as? JSON {
            result["instructions"] = closed + "\n\n" + (result["instructions"] as? String ?? "")
            reply["result"] = result
        }
        if let data = try? JSONSerialization.data(withJSONObject: reply, options: .withoutEscapingSlashes) { emit(data) }
    }

    private func fromApp(_ line: Data) {
        if let message = (try? JSONSerialization.jsonObject(with: line)) as? JSON, let id = message["id"], message["method"] == nil {
            if id as? String == Self.ownID { return }
            locked { unanswered["\(id)"] = nil }
        }
        emit(line)
    }

    /// False when the client is gone too.
    private func dropped() -> Bool {
        state.lock(); defer { state.unlock() }
        app = nil
        for (key, request) in unanswered where inputClosed || !Self.repeatable.contains(request.method) {
            unanswered[key] = nil
            emit(Self.failure(request.id, "\(Product.name) closed while this was running. Check whether it finished before trying again."))
        }
        return !inputClosed
    }

    private func reconnect() -> Bool {
        guard let fresh = try? connect() else { return false }
        state.lock(); defer { state.unlock() }
        var lines: [Data] = []
        if !unanswered.values.contains(where: { $0.method == "initialize" }), var again = introduction {
            again["id"] = Self.ownID
            if let data = try? JSONSerialization.data(withJSONObject: again) { lines.append(data) }
            if let ready { lines.append(ready) }
        }
        lines += unanswered.values.sorted { $0.method == "initialize" && $1.method != "initialize" }.map(\.line)
        for line in lines { try? fresh.write(contentsOf: line + Data([0x0A])) }
        app = fresh
        if inputClosed { shutdown(fresh.fileDescriptor, SHUT_WR) }
        // The tools may differ now: the app may be a new version, and screen control has ended.
        if ready != nil { emit(Data(#"{"jsonrpc":"2.0","method":"notifications/tools/list_changed"}"#.utf8)) }
        state.broadcast()
        return true
    }

    private static func failure(_ id: Any, _ text: String) -> Data {
        let reply: JSON = ["jsonrpc": "2.0", "id": id, "result": ["content": textContent(text), "isError": true]]
        return (try? JSONSerialization.data(withJSONObject: reply)) ?? Data()
    }

    private func locked<T>(_ body: () -> T) -> T { state.lock(); defer { state.unlock() }; return body() }
    private func emit(_ line: Data) { writing.lock(); defer { writing.unlock() }; output(line + Data([0x0A])) }
}
