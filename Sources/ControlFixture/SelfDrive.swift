import AppKit
import BridgeCore
import FixtureLink

/// Lets the development test host act in this app, and only in this app. Requests become events in our own queue or calls to
/// our own views' accessibility methods, so macOS permissions to control other apps are neither needed nor tested.
/// Off unless the app is started with --self-drive <socket path>.
final class SelfDrive {
    static private(set) var isOn = false
    private let window: NSWindow
    /// Objects the host was told about. Their place in the list is their name.
    private var objects: [NSObject] = []
    /// Where each button that is down went down.
    private var pressed: [String: NSPoint] = [:]

    init(_ window: NSWindow, socket: String) {
        self.window = window
        Self.isOn = true
        setenv("KURBEL_SOCKET", socket, 1)
        do {
            try BridgeSocket.listen { [weak self] handle, peer in
                guard FixtureLink.isOurs(peer.token, FixtureLink.hostID) else { Journal.write("refused peer"); return try! handle.close() }
                Journal.write("host connected")
                forEachLine(in: handle) { line in
                    guard let self, let request = try? JSONSerialization.jsonObject(with: line) as? JSON else { return }
                    let reply = DispatchQueue.main.sync { self.answer(request) }
                    if let data = try? FixtureLink.line(reply) { try? handle.write(contentsOf: data) }
                }
                // The host is gone. Never keep a button down that nobody can let go of.
                DispatchQueue.main.sync { self?.letGo() }
            }
        } catch { Journal.write("self-drive failed", ["error": "\(error)"]) }
    }

    /// Back to where the button went down first, so that nothing ends up moved.
    private func letGo() { for (button, point) in pressed { post("move", button, point, 1, []); post("up", button, point, 1, []) } }

    private var top: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    /// Between the screen's top left origin, which the engine uses, and AppKit's bottom left one.
    private func flip(_ point: NSPoint) -> NSPoint { NSPoint(x: point.x, y: top - point.y) }

    private func answer(_ request: JSON) -> JSON {
        let args = Arguments(request)
        func object() -> NSObject? { (request["object"] as? Int).flatMap { objects.indices.contains($0) ? objects[$0] : nil } }
        func at() -> NSPoint { flip(NSPoint(x: args.optionalDouble("x") ?? 0, y: args.optionalDouble("y") ?? 0)) }
        func flags() -> NSEvent.ModifierFlags {
            let all: [String: NSEvent.ModifierFlags] = ["cmd": .command, "shift": .shift, "alt": .option, "ctrl": .control]
            return (request["modifiers"] as? [String] ?? []).reduce(into: []) { $0.insert(all[$1] ?? []) }
        }
        switch request["do"] as? String {
        case "mouse":
            guard request["window"] as? Int == window.windowNumber else { return ["error": "not my window"] }
            post(request["phase"] as? String ?? "", request["button"] as? String ?? "left", at(), request["count"] as? Int ?? 1, flags())
            return [:]
        case "scroll":
            // AppKit has no way to make a wheel event itself, so one is made here and never sent through the system.
            guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(-(args.optionalDouble("down") ?? 0)), wheel2: Int32(-(args.optionalDouble("right") ?? 0)), wheel3: 0) else { return ["error": "no event"] }
            guard let event = NSEvent(cgEvent: wheel) else { return ["error": "no event"] }
            // A wheel event made this way belongs to no window, so the queue would lose it. It goes straight to the view.
            guard let content = window.contentView, let view = content.hitTest(content.superview!.convert(window.convertPoint(fromScreen: at()), from: nil)) else { return ["error": "nothing to scroll there"] }
            view.scrollWheel(with: event)
            return [:]
        case "key":
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let text = request["characters"] as? String ?? ""
                guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags(), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                   characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(request["code"] as? Int ?? 0)) else { return ["error": "no event"] }
                NSApp.postEvent(event, atStart: false)
            }
            return [:]
        case "items": return ["items": items()]
        case "item": return object().flatMap(describe).map { ["item": $0] } ?? [:]
        case "hit": return (window.accessibilityHitTest(at()) as? NSObject).flatMap(describe).map { ["item": $0] } ?? [:]
        case "focused": return (NSApp.accessibilityFocusedUIElement as? NSObject).flatMap(describe).map { ["item": $0] } ?? [:]
        case "press":
            guard let element = object() as? NSAccessibilityProtocol else { return ["error": "gone"] }
            // A button's cell stands for it in the tree, but the press is the button's. Its answer is ignored: AppKit says
            // no here even when the button did its job. The engine looks for an effect anyway.
            _ = ((element as? NSCell)?.controlView ?? element).accessibilityPerformPress()
            return [:]
        case "focus":
            guard let element = object(), let view = (element as? NSCell)?.controlView ?? element as? NSView else { return ["worked": false] }
            window.makeFirstResponder(view)
            // While a field is edited, the window's shared text editor has the focus on its behalf.
            return ["worked": window.firstResponder === view || (window.firstResponder as? NSTextView)?.delegate === view]
        case "set":
            guard let element = object() as? NSAccessibilityProtocol else { return ["error": "gone"] }
            element.setAccessibilityValue(request["text"] as? String)
            return ["worked": element.accessibilityValue() as? String == request["text"] as? String]
        case "menu": return menu(request["path"] as? [String] ?? [], choose: request["choose"] as? Bool ?? false)
        case "arrange":
            let frame = NSRect(x: args.optionalDouble("x") ?? 0, y: top - (args.optionalDouble("y") ?? 0) - (args.optionalDouble("height") ?? 0), width: args.optionalDouble("width") ?? 0, height: args.optionalDouble("height") ?? 0)
            window.setFrame(frame, display: true)
            return [:]
        case "picture":
            guard let view = window.contentView?.superview, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return ["error": "no picture"] }
            view.cacheDisplay(in: view.bounds, to: image)
            return ["png": image.representation(using: .png, properties: [:])?.base64EncodedString() ?? ""]
        case "window":
            return ["window": window.windowNumber, "title": window.title, "x": window.frame.minX, "y": top - window.frame.maxY, "width": window.frame.width, "height": window.frame.height]
        default: return ["error": "unknown request"]
        }
    }

    /// Puts a mouse event in our own queue. From there on AppKit treats it like any other: it finds the view, and tracking
    /// loops take it from the queue.
    private func post(_ phase: String, _ button: String, _ point: NSPoint, _ count: Int, _ flags: NSEvent.ModifierFlags) {
        let type: NSEvent.EventType = switch (phase, button) {
        case ("down", "left"): .leftMouseDown
        case ("up", "left"): .leftMouseUp
        case (_, "left"): .leftMouseDragged
        case ("down", _): .rightMouseDown
        case ("up", _): .rightMouseUp
        default: .rightMouseDragged
        }
        if phase == "down" { pressed[button] = point } else if phase == "up" { pressed[button] = nil }
        guard let event = NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: point), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: count, pressure: phase == "up" ? 0 : 1) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    // MARK: Elements

    private func describe(_ object: NSObject) -> JSON? {
        guard let element = object as? NSAccessibilityProtocol, let role = element.accessibilityRole() else { return nil }
        let number = objects.firstIndex { $0 === object } ?? { objects.append(object); return objects.count - 1 }()
        let frame = element.accessibilityFrame(), secure = element.accessibilitySubrole() == .secureTextField
        let value = element.accessibilityValue()
        // The tree holds a control's cell, while its label was set on the control.
        let label = [element.accessibilityTitle(), element.accessibilityLabel(), (object as? NSCell)?.controlView?.accessibilityLabel()].compactMap { $0 }.first { !$0.isEmpty }
        let text = secure ? "" : value as? String ?? (value as? NSNumber)?.stringValue ?? ""
        return ["object": number, "role": role.rawValue, "label": label ?? (role == .staticText ? text : ""), "value": text, "secure": secure,
                "enabled": element.isAccessibilityEnabled(), "focused": element.isAccessibilityFocused(), "pressable": [.button, .checkBox].contains(role),
                "x": frame.minX, "y": top - frame.maxY, "width": frame.width, "height": frame.height]
    }

    private func items() -> [JSON] {
        var found: [JSON] = []
        func walk(_ children: [Any]) {
            for case let child as NSObject in NSAccessibility.unignoredChildren(from: children) where found.count < 400 {
                if let item = describe(child) { found.append(item) }
                walk((child as? NSAccessibilityProtocol)?.accessibilityChildren() ?? [])
            }
        }
        walk(window.accessibilityChildren() ?? [])
        return found
    }

    private func menu(_ path: [String], choose: Bool) -> JSON {
        guard var menu = NSApp.mainMenu else { return ["error": "no menu"] }
        for (index, name) in path.enumerated() {
            menu.update()
            let place = menu.indexOfItem(withTitle: name) >= 0 ? menu.indexOfItem(withTitle: name) : menu.items.firstIndex { $0.submenu?.title == name } ?? -1
            guard place >= 0, let item = menu.item(at: place) else { return ["error": "There is no \"\(name)\" there."] }
            if choose, index == path.count - 1 {
                guard item.isEnabled, item.submenu == nil else { return ["error": "\"\(name)\" cannot be chosen."] }
                menu.performActionForItem(at: place)
                return [:]
            }
            guard let next = item.submenu else { return ["error": "\"\(name)\" is not a menu."] }
            menu = next
        }
        menu.update()
        return ["entries": menu.items.map { ["title": $0.submenu?.title ?? $0.title, "enabled": $0.isEnabled, "submenu": $0.submenu != nil] as JSON }]
    }
}
