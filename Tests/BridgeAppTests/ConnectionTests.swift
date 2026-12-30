import BridgeCore
import Foundation
import Testing
@testable import BridgeHost

/// A client over a real socket or a pipe, reading replies on its own thread.
private final class TestClient {
    let write: FileHandle
    private let lock = NSCondition()
    private var messages: [JSON] = []

    init(read: FileHandle, write: FileHandle) {
        self.write = write
        Thread.detachNewThread { [weak self] in
            forEachLine(in: read) { line in
                guard let self, let message = try? JSONSerialization.jsonObject(with: line) as? JSON else { return }
                self.lock.lock(); self.messages.append(message); self.lock.broadcast(); self.lock.unlock()
            }
        }
    }

    func send(_ message: JSON) throws { try write.write(contentsOf: JSONSerialization.data(withJSONObject: message.merging(["jsonrpc": "2.0"]) { $1 }) + Data([0x0A])) }
    func request(_ id: Int, _ method: String, _ params: JSON = [:]) throws { try send(["id": id, "method": method, "params": params]) }

    func wait(_ seconds: Double = 10, for match: (JSON) -> Bool) throws -> JSON {
        lock.lock(); defer { lock.unlock() }
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if let index = messages.firstIndex(where: match) { return messages.remove(at: index) }
            guard lock.wait(until: deadline) else { throw BridgeError("no such message, have \(messages)") }
        }
    }
    func reply(_ id: Int) throws -> JSON { try wait { $0["id"] as? Int == id }["result"] as? JSON ?? [:] }
    func hello(_ name: String) throws {
        try request(0, "initialize", ["clientInfo": ["name": name], "protocolVersion": "2025-06-18"])
        #expect(try reply(0)["serverInfo"] != nil)
        try send(["method": "notifications/initialized"])
    }
    func tools(_ id: Int) throws -> Set<String> {
        try request(id, "tools/list")
        return Set((try reply(id)["tools"] as? [JSON] ?? []).compactMap { $0["name"] as? String })
    }
    func leave() { shutdown(write.fileDescriptor, SHUT_RDWR) }
}

private func text(_ result: JSON) -> String { ((result["content"] as? [JSON])?.first?["text"] as? String) ?? "" }

private func tool(_ name: String, _ run: @escaping (Arguments) throws -> [JSON]) -> Tool {
    Tool(name: name, description: "", schema: Schema.object([:]), readOnly: true, run: run)
}

/// The socket path belongs to the whole process, so these tests run one after another.
@Suite(.serialized) struct ConnectionTests {
    let host: AgentHost

    init() throws {
        var policy = Policy()
        policy.controlOn = [CreatorApp.motion.rawValue]
        host = AgentHost(gate: Gate(store: MemoryStore(policy)), background: {
            [tool("motion_wait") { _ in Thread.sleep(forTimeInterval: 0.3); return textContent("waited") }, tool("status") { textContent($0.session) }]
        }, screen: ScreenControl(tools: { [tool("window_click") { _ in textContent("clicked") }] }, coordination: { [tool("turn_take") { _ in textContent("yours") }] }))
        setenv("KURBEL_SOCKET", FileManager.default.temporaryDirectory.appendingPathComponent("k-\(UUID().uuidString.prefix(8))/s").path, 1)
        try BridgeSocket.listen(host.serve)
    }

    private func connect(_ name: String) throws -> TestClient {
        let handle = try BridgeSocket.connect()
        let client = TestClient(read: handle, write: handle)
        try client.hello(name)
        return client
    }

    private func eventually(_ what: String, _ check: () -> Bool) throws {
        for _ in 0..<500 { if check() { return }; usleep(10_000) }
        throw BridgeError("timed out waiting for \(what)")
    }

    @Test func controlToolsAppearForTheApprovedAgentOnly() throws {
        let one = try connect("one"), two = try connect("two")
        #expect(try one.tools(1) == ["motion_wait", "status", "turn_take", "screen_control_start"])
        try one.request(2, "tools/call", ["name": "window_click"])
        #expect(try one.reply(2)["isError"] as? Bool == true)

        try one.request(3, "tools/call", ["name": "screen_control_start", "arguments": ["apps": ["Motion"], "reason": "Drag a clip"]])
        try eventually("request") { !host.gate.requests.isEmpty }
        let request = host.gate.requests[0]
        #expect(request.client.name == "one" && request.reason == "Drag a clip")
        host.gate.answer(request.id, .allow)
        #expect(text(try one.reply(3)).contains("window_click"))
        _ = try one.wait { $0["method"] as? String == "notifications/tools/list_changed" }
        #expect(try one.tools(4).isSuperset(of: ["window_click", "screen_control_stop"]))
        #expect(try !two.tools(4).contains("window_click"))
        try one.request(5, "tools/call", ["name": "window_click"])
        #expect(text(try one.reply(5)) == "clicked")

        try one.request(6, "tools/call", ["name": "screen_control_stop"])
        _ = try one.reply(6)
        #expect(try !one.tools(7).contains("window_click"))
    }

    @Test func aClientCannotRenameItself() throws {
        let client = try connect("honest")
        try client.request(1, "initialize", ["clientInfo": ["name": "Apple"]])
        _ = try client.reply(1)
        #expect(host.agents.first?.client.name == "honest")
    }

    @Test func manyAgentsComeAndGo() throws {
        let group = DispatchGroup(), lock = NSLock()
        var failures: [String] = [], sessions: Set<String> = []
        for index in 0..<40 {
            Thread.detachGroup(group) {
                do {
                    let client = try connect("agent \(index)")
                    // Half leave in the middle of a call.
                    try client.request(1, "tools/call", ["name": "motion_wait"])
                    if index % 2 == 0 { return client.leave() }
                    guard text(try client.reply(1)) == "waited" else { throw BridgeError("wrong reply") }
                    try client.request(2, "tools/call", ["name": "status"])
                    let session = text(try client.reply(2))
                    lock.withLock { _ = sessions.insert(session) }
                    client.leave()
                } catch { lock.withLock { failures.append("\(index): \(error)") } }
            }
        }
        group.wait()
        #expect(failures.isEmpty)
        #expect(sessions.count == 20)
        try eventually("everyone to leave") { host.agents.isEmpty }
        #expect(host.work.allSatisfy { $0.ended != nil })
    }

    @Test func stopAllRefusesToolsAndResumeRestoresThem() throws {
        let client = try connect("one")
        host.gate.stopAll()
        try client.request(1, "tools/call", ["name": "status"])
        #expect(text(try client.reply(1)).contains("Stop All"))
        host.gate.resume()
        try client.request(2, "tools/call", ["name": "status"])
        #expect(try client.reply(2)["isError"] == nil)
    }

    @Test func turnedOffAppsLoseTheirTools() throws {
        let client = try connect("one")
        try host.gate.change { $0.backgroundOff = [CreatorApp.motion.rawValue] }
        #expect(try client.tools(1) == ["status", "turn_take", "screen_control_start"])
    }

    @Test func relaySurvivesARestartWithoutRepeatingCalls() throws {
        let input = Pipe(), output = Pipe()
        let relay = Relay(app: try BridgeSocket.connect(), patience: 5, connect: BridgeSocket.connect) { output.fileHandleForWriting.write($0) }
        let ended = DispatchSemaphore(value: 0)
        Thread.detachNewThread { relay.run(input: input.fileHandleForReading); ended.signal() }
        let client = TestClient(read: output.fileHandleForReading, write: input.fileHandleForWriting)
        try client.hello("relayed")
        #expect(host.agents.first?.client.name == "relayed")
        let first = host.agents[0].id

        try client.request(1, "tools/call", ["name": "motion_wait"])
        try eventually("call") { !host.work.isEmpty }
        host.disconnect(first)
        #expect(text(try client.reply(1)).contains("Check whether it finished"))
        _ = try client.wait { $0["method"] as? String == "notifications/tools/list_changed" }
        try client.request(2, "tools/call", ["name": "status"])
        #expect(text(try client.reply(2)) != first)
        try eventually("name after reconnecting") { host.agents.contains { $0.id != first && $0.client.name == "relayed" } }
        #expect(host.work.filter { $0.tool == "motion_wait" }.count == 1)

        try input.fileHandleForWriting.close()
        #expect(ended.wait(timeout: .now() + 5) == .success)
    }

    @Test func theAppStaysClosedAfterTheUserQuitsIt() throws {
        #expect(!BridgeSocket.wasQuit)
        BridgeSocket.wasQuit = true
        #expect(BridgeSocket.wasQuit)
        let lock = NSLock()
        var isOpen = false
        let input = Pipe(), output = Pipe()
        let relay = Relay(app: nil, patience: 60, connect: {
            guard lock.withLock({ isOpen }) else { throw BridgeError("closed") }
            return try BridgeSocket.connect()
        }) { output.fileHandleForWriting.write($0) }
        let ended = DispatchSemaphore(value: 0)
        Thread.detachNewThread { relay.run(input: input.fileHandleForReading); ended.signal() }
        let client = TestClient(read: output.fileHandleForReading, write: input.fileHandleForWriting)
        try client.request(9, "initialize", ["clientInfo": ["name": "early"], "protocolVersion": "2025-06-18"])
        #expect((try client.reply(9)["instructions"] as? String)?.hasPrefix("The user quit") == true)
        try client.send(["method": "notifications/initialized"])
        #expect(try client.tools(1).isEmpty)
        try client.request(2, "tools/call", ["name": "status"])
        #expect(text(try client.reply(2)).contains("ask the user to open it"))
        #expect(host.agents.isEmpty)

        BridgeSocket.wasQuit = false
        #expect(!BridgeSocket.wasQuit)
        lock.withLock { isOpen = true }
        _ = try client.wait { $0["method"] as? String == "notifications/tools/list_changed" }
        #expect(try client.tools(3).contains("status"))
        #expect(host.agents.first?.client.name == "early")

        try input.fileHandleForWriting.close()
        #expect(ended.wait(timeout: .now() + 5) == .success)
    }

    @Test func aSessionCanEndWhileTheAppIsClosed() throws {
        let input = Pipe(), ended = DispatchSemaphore(value: 0)
        let relay = Relay(app: nil, wasQuit: { true }, connect: { throw BridgeError("closed") }) { _ in }
        Thread.detachNewThread { relay.run(input: input.fileHandleForReading); ended.signal() }
        try input.fileHandleForWriting.close()
        #expect(ended.wait(timeout: .now() + 5) == .success)
    }
}
