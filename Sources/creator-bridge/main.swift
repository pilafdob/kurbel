import BridgeCore
import Foundation

// kurbel                      MCP over stdio, forwarded to the menu bar app (started if needed, unless the user quit it). Reconnects if the app restarts
// kurbel serve                MCP over stdio without the app: background tools only
// kurbel tools                list tools
// kurbel hold <output>        internal: keeps Compressor awake during a render
// kurbel call <tool> [json]   run one tool through the app; add --local to run it here. Images go to temporary files
var arguments = Array(CommandLine.arguments.dropFirst())
let local = arguments.contains("--local")
arguments.removeAll { $0 == "--local" }

/// The app this tool is embedded in (Contents/Helpers), or the one next to a development build.
func openApp() throws -> FileHandle {
    if let handle = try? BridgeSocket.connect() { return handle }
    if BridgeSocket.wasQuit { throw BridgeError("The user quit \(Product.name). Ask them to open it, then try again.") }
    let executable = Bundle.main.executableURL!.resolvingSymlinksInPath()
    let embedded = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard embedded.pathExtension == "app" else { throw BridgeError("Open \(Product.name) first, or use the copy of this tool inside it.") }
    _ = try Command.run("/usr/bin/open", ["-g", embedded.path], timeout: 20)
    for _ in 0..<60 {
        if let handle = try? BridgeSocket.connect() { return handle }
        usleep(250_000)
    }
    throw BridgeError("\(Product.name) did not start.")
}

func fail(_ error: Error) -> Never {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}

func show(_ content: [JSON]) throws {
    for block in content {
        if let text = block["text"] as? String { print(text) }
        if let encoded = block["data"] as? String, let data = Data(base64Encoded: encoded) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("image-\(UUID().uuidString).jpg")
            try data.write(to: file)
            print(file.path)
        }
    }
}

let localTools = VideoTools.all + BlenderTools.all

do {
    switch arguments.first {
    case nil:
        let relay = Relay(app: BridgeSocket.wasQuit ? try? BridgeSocket.connect() : try openApp(), connect: BridgeSocket.connect) { FileHandle.standardOutput.write($0) }
        // Claude closing its side ends the relay once running calls have answered, or after two minutes.
        relay.onInputClosed = { DispatchQueue.global().asyncAfter(deadline: .now() + 120) { exit(0) } }
        relay.run(input: .standardInput)
    case "serve":
        let server = Server(tools: { localTools }, write: { FileHandle.standardOutput.write($0) })
        forEachLine(in: .standardInput, server.receive)
        server.waitForCalls()
    case "tools":
        for tool in localTools { print("\(tool.name)\n    \(tool.description)") }
    case "hold" where arguments.count == 2:
        try Compressor.hold(URL(fileURLWithPath: arguments[1]))
    case "call" where arguments.count >= 2:
        guard let input = try JSONSerialization.jsonObject(with: Data((arguments.count > 2 ? arguments[2] : "{}").utf8)) as? JSON else {
            throw BridgeError("Arguments must be a JSON object.")
        }
        if local {
            guard let tool = localTools.first(where: { $0.name == arguments[1] }) else { throw BridgeError("Unknown tool '\(arguments[1])'.") }
            try show(tool.call(input))
        } else {
            let app = try openApp()
            let request: JSON = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": arguments[1], "arguments": input]]
            try app.write(contentsOf: JSONSerialization.data(withJSONObject: request) + Data([0x0A]))
            forEachLine(in: app) { line in
                guard let reply = try? JSONSerialization.jsonObject(with: line) as? JSON, reply["id"] as? Int == 1 else { return }
                let result = reply["result"] as? JSON ?? [:]
                do { try show(result["content"] as? [JSON] ?? []) } catch { fail(error) }
                exit(result["isError"] as? Bool == true ? 1 : 0)
            }
        }
    default:
        print("usage: \(Product.command) [serve | tools | call <tool> '<json>' [--local]]")
        exit(2)
    }
} catch { fail(error) }
