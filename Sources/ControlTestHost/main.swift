import BridgeCore
import Foundation

// Development only. Serves the real engine and its tools over MCP, with one difference: input goes to our own test app, which
// acts on itself. It is a separate program that needs a debug build, so nothing of it can end up in the app.
//     ControlTestHost --link <socket of a test app> [--link <another>]        KURBEL_SOCKET names its own socket
// Lines on standard input play the user: stop, resume, revoke <client name>, allow <client name>, events (no element presses), presses.
#if DEBUG
import AppKit
@testable import ControlKit

let arguments = CommandLine.arguments
let links = try zip(arguments, arguments.dropFirst()).filter { $0.0 == "--link" }.map { try Link($0.1) }
let mechanism = SelfDriven(links)
let names = NSMutableDictionary(), revoked = NSMutableSet(), lock = NSLock()
let engine = Engine(screen: mechanism, mechanism: mechanism) { session, app in
    app == Link.app && lock.withLock { !revoked.contains(names[session] ?? "") }
}
let tools = ControlTools.coordination(engine) + ControlTools.control(engine)

try BridgeSocket.listen { handle, _ in
    let server = Server(tools: { tools }, write: { try? handle.write(contentsOf: $0) })
    server.onInitialize = { [weak server] in if let server { lock.withLock { names[server.session] = server.clientName } } }
    forEachLine(in: handle, server.receive)
    engine.end(server.session)
    server.waitForCalls()
}
Thread.detachNewThread {
    forEachLine(in: .standardInput) { line in
        let words = String(decoding: line, as: UTF8.self).split(separator: " ").map(String.init)
        switch words.first {
        case "stop": engine.arbiter.stop()
        case "resume": engine.arbiter.resume()
        case "revoke": lock.withLock { revoked.add(words[1]) }
        case "allow": lock.withLock { revoked.remove(words[1]) }
        case "events": mechanism.pressesElements = false
        case "presses": mechanism.pressesElements = true
        default: break
        }
        print("done \(words.first ?? "")"); fflush(stdout)
    }
    exit(0)
}
print("ready"); fflush(stdout)
RunLoop.main.run()
#else
FileHandle.standardError.write(Data("This is a development tool and needs a debug build.\n".utf8))
exit(1)
#endif
