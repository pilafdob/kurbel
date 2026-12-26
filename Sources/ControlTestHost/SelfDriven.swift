#if DEBUG
import AppKit
import BridgeCore
@testable import ControlKit
import FixtureLink

/// One running test app.
final class Link {
    static let app = FixtureLink.fixtureID
    let pid: pid_t
    private let handle: FileHandle, lock = NSLock()
    private var buffer = Data()

    init(_ path: String) throws {
        let own = ProcessInfo.processInfo.environment["KURBEL_SOCKET"]
        setenv("KURBEL_SOCKET", path, 1)
        defer { if let own { setenv("KURBEL_SOCKET", own, 1) } else { unsetenv("KURBEL_SOCKET") } }
        handle = try BridgeSocket.connect()
        guard let peer = FixtureLink.peer(of: handle), FixtureLink.isOurs(peer.token, Self.app) else { throw BridgeError("\(path) does not belong to our test app.") }
        pid = peer.pid
    }

    @discardableResult
    func ask(_ request: JSON) throws -> JSON {
        try lock.withLock {
            try handle.write(contentsOf: FixtureLink.line(request))
            while true {
                if let end = buffer.firstIndex(of: 0x0A) {
                    let line = Data(buffer[buffer.startIndex..<end])
                    buffer = Data(buffer[(end + 1)...])
                    let reply = try JSONSerialization.jsonObject(with: line) as? JSON ?? [:]
                    if let error = reply["error"] as? String { throw BridgeError("Test app: \(error)") }
                    return reply
                }
                let chunk = handle.availableData
                guard !chunk.isEmpty else { throw BridgeError("The test app closed.") }
                buffer.append(chunk)
            }
        }
    }
}

/// Sees and operates the test app by asking it to act on itself.
final class SelfDriven: Screen, Mechanism {
    private let links: [Link]
    /// Like the real mechanism, prefer pressing an element. Tests turn it off to send the mouse everywhere.
    var pressesElements = true
    init(_ links: [Link]) { self.links = links }

    private func link(_ pid: pid_t) throws -> Link {
        guard let link = links.first(where: { $0.pid == pid }) else { throw BridgeError("Only the test app can be operated here.") }
        return link
    }

    // MARK: Seeing

    func apps() -> [App] { links.map { App(pid: $0.pid, bundleID: Link.app, name: "Creator Bridge Fixture") } }

    func windows() -> [Window] {
        links.compactMap { link in
            guard let reply = try? link.ask(["do": "window"]), let id = reply["window"] as? Int else { return nil }
            return Window(id: CGWindowID(id), pid: link.pid, title: reply["title"] as? String ?? "", frame: frame(reply))
        }
    }

    private func frame(_ reply: JSON) -> CGRect {
        func number(_ key: String) -> Double { (reply[key] as? NSNumber)?.doubleValue ?? 0 }
        return CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
    }

    /// The app draws itself, so this needs no Screen Recording permission and works while the screen is locked.
    func capture(_ window: Window, scale: CGFloat, area: CGRect?) throws -> CGImage {
        let reply = try link(window.pid).ask(["do": "picture"]), size = window.frame.size, area = area ?? CGRect(origin: .zero, size: size)
        guard let data = Data(base64Encoded: reply["png"] as? String ?? ""), let image = NSBitmapImageRep(data: data)?.cgImage,
              let context = CGContext(data: nil, width: max(1, Int((area.width * scale).rounded())), height: max(1, Int((area.height * scale).rounded())), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw BridgeError("No picture.") }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: -area.minX * scale, y: (area.maxY - size.height) * scale, width: size.width * scale, height: size.height * scale))
        return context.makeImage()!
    }
    func picture(_ window: Window) -> ControlKit.Picture? { (try? capture(window, scale: 1 / ControlKit.Picture.cell, area: nil)).flatMap(ControlKit.Picture.init) }

    // MARK: Elements

    struct Handle: Hashable { let pid: pid_t, object: Int, pressable: Bool }

    private func item(_ reply: JSON, _ pid: pid_t) -> Item? {
        guard let object = reply["object"] as? Int, let role = reply["role"] as? String else { return nil }
        return Item(handle: Handle(pid: pid, object: object, pressable: reply["pressable"] as? Bool ?? false), kind: role.replacingOccurrences(of: "AX", with: "").lowercased(),
                    label: reply["label"] as? String ?? "", value: reply["value"] as? String ?? "", frame: frame(reply), enabled: reply["enabled"] as? Bool ?? true,
                    focused: reply["focused"] as? Bool ?? false, secure: reply["secure"] as? Bool ?? false)
    }
    private func one(_ request: JSON, _ pid: pid_t) -> Item? { ((try? link(pid).ask(request))?["item"] as? JSON).flatMap { item($0, pid) } }

    func requireAccess(to app: App) throws {
        guard app.bundleID == Link.app else { throw BridgeError("Only the test app can be operated here.") }
        _ = try link(app.pid)
    }
    func items(in window: Window, limit: Int) throws -> (items: [Item], complete: Bool) {
        let all = try link(window.pid).ask(["do": "items"])["items"] as? [JSON] ?? []
        return (all.prefix(limit).compactMap { item($0, window.pid) }, all.count <= limit)
    }
    func refresh(_ item: Item) -> Item? { (item.handle.base as? Handle).flatMap { one(["do": "item", "object": $0.object], $0.pid) } }
    func item(at point: CGPoint, in window: Window) -> Item? { one(["do": "hit", "x": point.x, "y": point.y], window.pid) }
    func focused(in app: App) -> Item? { one(["do": "focused"], app.pid) }
    func menu(_ path: [String], in app: App) throws -> [MenuEntry] {
        (try link(app.pid).ask(["do": "menu", "path": path])["entries"] as? [JSON] ?? []).map {
            MenuEntry(title: $0["title"] as? String ?? "", enabled: $0["enabled"] as? Bool ?? false, submenu: $0["submenu"] as? Bool ?? false)
        }
    }

    // MARK: Acting

    private func send(_ step: Gesture.Step, _ window: Window) throws {
        try link(window.pid).ask(["do": "mouse", "phase": step.phase.rawValue, "button": step.button.rawValue, "x": step.point.x, "y": step.point.y,
                                  "count": step.count, "modifiers": step.modifiers.map(\.rawValue), "window": Int(window.id)])
    }

    private static let characters = ["return": "\r", "enter": "\u{3}", "tab": "\t", "space": " ", "delete": "\u{7f}", "escape": "\u{1b}",
                                     "up": "\u{F700}", "down": "\u{F701}", "left": "\u{F702}", "right": "\u{F703}"]

    func perform(_ action: Action, check: () throws -> Void) throws -> String {
        try check()
        let how = "events the test app gave itself"
        switch action {
        case .click(let spot, let button, let count, let modifiers):
            if pressesElements, button == .left, count == 1, modifiers.isEmpty, let handle = spot.item?.handle.base as? Handle, handle.pressable {
                try link(handle.pid).ask(["do": "press", "object": handle.object])
                return "element press inside the test app"
            }
            try Gesture.click(at: spot.point, button, count: count, modifiers) { try send($0, spot.window) }
        case .drag(let path, let modifiers, let holdStart, let holdEnd, let seconds):
            try Gesture.drag(path.map(\.point), modifiers, holdStart: holdStart, holdEnd: holdEnd, seconds: seconds, check: check) { try send($0, path[0].window) }
        case .scroll(let spot, let right, let down):
            try link(spot.window.pid).ask(["do": "scroll", "x": spot.point.x, "y": spot.point.y, "right": right, "down": down])
        case .type(let text, let spot, let window, let replace):
            let link = try link(window.pid)
            if let spot {
                guard let handle = spot.item?.handle.base as? Handle, try link.ask(["do": "focus", "object": handle.object])["worked"] as? Bool == true else { throw BridgeError("No text field took the focus there.") }
                if replace {
                    guard try link.ask(["do": "set", "object": handle.object, "text": text])["worked"] as? Bool == true else { throw BridgeError("The field would not take the text.") }
                    return "element value inside the test app"
                }
            }
            for character in text {
                try check()
                try link.ask(["do": "key", "characters": character == "\n" ? "\r" : String(character), "code": character == "\n" ? 36 : 0])
                usleep(4_000)
            }
        case .key(let key, let modifiers, let window):
            guard let code = Keys.code(key) else { throw BridgeError("Unknown key '\(key)'.") }
            try link(window.pid).ask(["do": "key", "characters": Self.characters[key] ?? key, "code": Int(code), "modifiers": modifiers.map(\.rawValue)])
        case .menu(let path, let app):
            try link(app.pid).ask(["do": "menu", "path": path, "choose": true])
            return "menu command inside the test app"
        case .arrange(let window, let frame):
            try link(window.pid).ask(["do": "arrange", "x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height])
            return "window moved by the test app"
        }
        return how
    }
}
#endif
