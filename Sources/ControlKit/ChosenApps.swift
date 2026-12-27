import ApplicationServices
import BridgeCore
import Carbon.HIToolbox
import Foundation

/// Operates apps the person chose one by one in macOS. Accessibility comes first, because it needs neither cursor nor focus.
/// What it cannot do is sent as events to that one app. macOS lets those through, but Final Cut Pro ignores them,
/// so the engine always checks for an effect.
struct ChosenApps: Mechanism {
    func requireAccess(to app: App) throws {
        // The app has the last word, so it is asked directly. The advisory check says no for an app set to Ask First until
        // someone answered, and macOS only puts that question when a request arrives.
        if Element.app(app.pid).read("AXRole").error == .apiDisabled { throw Access.missing(app) }
    }

    // MARK: Reading

    private func item(_ element: Element, _ facts: Element.Facts) -> Item {
        Item(handle: element, kind: facts.kind, label: element.name(facts), value: facts.value, frame: facts.frame ?? .zero,
             enabled: facts.enabled, focused: facts.focused, secure: facts.isSecure)
    }

    /// Matched by position and title, as there is no public link between the two kinds of window.
    private func element(of window: Window) throws -> Element {
        let app = Element.app(window.pid)
        // The list leaves out windows on another desktop, but the app still names its main one.
        let listed = app.elements("AXWindows"), others = ["AXMainWindow", "AXFocusedWindow"].compactMap(app.element).filter { !listed.contains($0) }
        let all = (listed + Set(others)).compactMap { element in element.facts.map { (element, $0) } }
        let near = all.filter { _, facts in facts.frame.map { abs($0.minX - window.frame.minX) < 2 && abs($0.minY - window.frame.minY) < 2 && abs($0.width - window.frame.width) < 2 && abs($0.height - window.frame.height) < 2 } ?? false }
        let exact = near.count > 1 ? near.filter { $0.1.title == window.title } : near
        guard exact.count == 1 else {
            throw BridgeError(exact.isEmpty ? "The app does not describe the elements of window \(window.id)." : "Two windows lie exactly on top of each other. Move one with screen_arrange first.")
        }
        return exact[0].0
    }

    func items(in window: Window, limit: Int) throws -> (items: [Item], complete: Bool) {
        var items: [Item] = []
        let complete = try element(of: window).walk(seconds: limit > 1000 ? 8 : 4, limit: 20_000, inside: window.frame) { element, facts, depth in
            let found = item(element, facts)
            // Containers without a name only add noise; what they hold is listed anyway.
            let plain = ["AXGroup", "AXSplitGroup", "AXSplitter", "AXScrollArea", "AXCell", "AXUnknown"].contains(facts.role)
            if depth > 0, facts.frame != nil, !(plain && found.label.isEmpty) { items.append(found) }
            return items.count < limit
        }
        return (items, complete)
    }

    func refresh(_ item: Item) -> Item? {
        guard let element = item.handle.base as? Element, let facts = element.facts else { return nil }
        return self.item(element, facts)
    }

    func item(at point: CGPoint, in window: Window) -> Item? {
        guard let element = Element.app(window.pid).hit(point), let facts = element.facts,
              // Of the app's windows the frontmost answers, which need not be the one meant.
              let owner = element.element("AXWindow") ?? (facts.role == "AXWindow" ? element : nil), owner == (try? self.element(of: window)) else { return nil }
        return item(element, facts)
    }

    func focused(in app: App) -> Item? {
        Element.app(app.pid).element("AXFocusedUIElement").flatMap { element in element.facts.map { item(element, $0) } }
    }

    // MARK: Menus

    private func below(_ element: Element) -> [Element] { element.elements("AXChildren").flatMap { $0.string("AXRole") == "AXMenu" ? $0.elements("AXChildren") : [$0] } }

    private func find(_ path: [String], in app: App) throws -> Element {
        guard var current = Element.app(app.pid).element("AXMenuBar") else { throw BridgeError("\(app.name) shows no menu bar.") }
        for name in path {
            // Menus write "Export..." with one ellipsis character, and agents often type three dots.
            func plain(_ text: String) -> String { text.replacingOccurrences(of: "…", with: "...").lowercased() }
            let entries = below(current)
            guard let next = entries.first(where: { plain($0.string("AXTitle") ?? "") == plain(name) }) else {
                throw BridgeError("There is no \"\(name)\" there. Available: \(entries.compactMap { $0.string("AXTitle") }.joined(separator: ", ")).")
            }
            current = next
        }
        return current
    }

    func menu(_ path: [String], in app: App) throws -> [MenuEntry] {
        below(try find(path, in: app)).compactMap { entry in
            entry.string("AXTitle").map { MenuEntry(title: $0, enabled: entry.read("AXEnabled").value as? Bool ?? true, submenu: !entry.elements("AXChildren").isEmpty) }
        }
    }

    // MARK: Acting

    /// The app may still be working on a request when the time runs out, for example because it opened a dialog.
    private func require(_ error: AXError, _ what: String) throws {
        switch error {
        case .success, .cannotComplete: return
        case .apiDisabled: throw BridgeError("macOS or the app refused: Kurbel may not control it right now. If it is set to Ask First, the user has to answer first.")
        default: throw BridgeError("The app would not \(what) (accessibility error \(error.rawValue)).")
        }
    }

    func perform(_ action: Action, check: () throws -> Void) throws -> String {
        try check()
        switch action {
        case .click(let spot, let button, let count, let modifiers):
            if let element = spot.item?.handle.base as? Element, modifiers.isEmpty, count == 1 {
                let wanted = button == .left ? "AXPress" : "AXShowMenu"
                if element.actions.contains(wanted) { try require(element.perform(wanted), "press it"); return "accessibility" }
                if button == .left, element.select() { return "accessibility, by selecting it" }
            }
            if let element = spot.item?.handle.base as? Element, modifiers.isEmpty, count == 2, button == .left, element.open() { return "accessibility, by opening it" }
            try Gesture.click(at: spot.point, button, count: count, modifiers) { try Events.send($0, to: spot.window) }
            return "events to the app"

        case .drag(let path, let modifiers, let holdStart, let holdEnd, let seconds):
            try Gesture.drag(path.map(\.point), modifiers, holdStart: holdStart, holdEnd: holdEnd, seconds: seconds, check: check) { try Events.send($0, to: path[0].window) }
            return "events to the app"

        case .scroll(let spot, let right, let down):
            let element = spot.item?.handle.base as? Element ?? Element.app(spot.window.pid).hit(spot.point)
            if element?.scroll(right: right, down: down) == true { return "accessibility" }
            Events.scroll(spot, right, down)
            return "events to the app"

        case .type(let text, let spot, let window, let replace):
            return try type(text, spot, window, replace, check)

        case .key(let key, let modifiers, let window):
            if try press(key, modifiers, window) { return "accessibility" }
            try Events.key(key, modifiers, window)
            return "events to the app"

        case .menu(let path, let app):
            let entry = try find(path, in: app)
            guard entry.elements("AXChildren").isEmpty else { throw BridgeError("\"\(path.last!)\" is a submenu. Add the command to the path.") }
            guard entry.read("AXEnabled").value as? Bool != false else { throw BridgeError("\"\(path.last!)\" is disabled right now.") }
            try require(entry.perform("AXPress"), "choose the command")
            return "accessibility"

        case .arrange(let window, let frame):
            let element = try element(of: window)
            var origin = frame.origin, size = frame.size
            if origin != window.frame.origin { try require(element.set("AXPosition", AXValueCreate(.cgPoint, &origin)!), "move the window") }
            if size != window.frame.size { try require(element.set("AXSize", AXValueCreate(.cgSize, &size)!), "resize the window") }
            return "accessibility"
        }
    }

    /// Does what the keys stand for: a dialog's own buttons for Return and Escape, otherwise the menu command with that shortcut.
    private func press(_ key: String, _ modifiers: Set<Modifier>, _ window: Window) throws -> Bool {
        if modifiers.isEmpty, let name = ["return": "AXDefaultButton", "enter": "AXDefaultButton", "escape": "AXCancelButton"][key],
           let button = try? element(of: window).element(name) {
            guard button.facts?.enabled != false else { throw BridgeError("The button that \(key) presses is disabled right now.") }
            try require(button.perform("AXPress"), "press the button")
            return true
        }
        let app = Element.app(window.pid)
        // Without a modifier, a key typed into a field is text.
        if modifiers.isDisjoint(with: [.cmd, .ctrl]), app.element("AXFocusedUIElement")?.isText == true { return false }
        guard let bar = app.element("AXMenuBar"), let entry = command(Shortcut(key, modifiers), in: bar) else { return false }
        guard entry.read("AXEnabled").value as? Bool != false else { throw BridgeError("\(entry.string("AXTitle") ?? key) has this shortcut and is disabled right now.") }
        try require(entry.perform("AXPress"), "choose the command")
        return true
    }

    private func command(_ wanted: Shortcut, in menu: Element) -> Element? {
        for entry in below(menu) {
            // Quit has its own refusal; a shortcut must not lead around it.
            if let character = entry.read("AXMenuItemCmdChar").value as? String, let bits = entry.read("AXMenuItemCmdModifiers").value as? Int,
               Shortcut(character: character, bits: bits) == wanted { return entry }
            if let found = command(wanted, in: entry) { return found }
        }
        return nil
    }

    private func type(_ text: String, _ spot: Spot?, _ window: Window, _ replace: Bool, _ check: () throws -> Void) throws -> String {
        var field: Element?
        if let spot {
            guard let element = spot.item?.handle.base as? Element else { throw BridgeError("No text field was found there. Click it and type in one screen_batch.") }
            try require(element.set("AXFocused", true), "focus the field")
            field = element
        } else {
            field = Element.app(window.pid).element("AXFocusedUIElement")
        }
        if let field {
            guard field.facts?.isSecure != true else { throw BridgeError("That is a password field. Passwords are for the user to type.") }
            let before = field.string("AXValue") ?? ""
            if replace {
                if field.canSet("AXValue") { try require(field.set("AXValue", text), "take the text") }
            } else if field.canSet("AXSelectedText") {
                try require(field.set("AXSelectedText", text), "take the text")
            }
            let after = field.string("AXValue") ?? ""
            // Some fields accept the request and ignore it. Only then are key presses safe; otherwise the text would double.
            if after != before || (replace && after == text) { return "accessibility" }
        }
        // Apps can ignore a request for focus without an error. Key presses would then end up in another field.
        if spot != nil, field?.facts?.focused != true { throw BridgeError("The field did not take the focus, so nothing was typed. Click it and type in one screen_batch.") }
        if replace { throw BridgeError("The field would not take new text as a whole. Select its text with cmd+a, then type.") }
        try Events.type(text, window, check)
        return "events to the app"
    }
}

/// Mouse and keyboard events for one app. They go to its process and never through the system, so the user's cursor,
/// keyboard focus and frontmost app stay as they are.
private enum Events {
    private static let source = CGEventSource(stateID: .privateState)

    private static func flags(_ modifiers: Set<Modifier>) -> CGEventFlags {
        let all: [Modifier: CGEventFlags] = [.cmd: .maskCommand, .shift: .maskShift, .alt: .maskAlternate, .ctrl: .maskControl]
        return modifiers.reduce(into: []) { $0.insert(all[$1]!) }
    }

    static func send(_ step: Gesture.Step, to window: Window) throws {
        let type: CGEventType = switch (step.phase, step.button) {
        case (.down, .left): .leftMouseDown
        case (.move, .left): .leftMouseDragged
        case (.up, .left): .leftMouseUp
        case (.down, .right): .rightMouseDown
        case (.move, .right): .rightMouseDragged
        case (.up, .right): .rightMouseUp
        }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: step.point, mouseButton: step.button == .left ? .left : .right) else { throw BridgeError("The event could not be made.") }
        event.flags = flags(step.modifiers)
        event.setIntegerValueField(.mouseEventClickState, value: Int64(step.count))
        aim(event, window)
        event.postToPid(window.pid)
    }

    /// Without a window number the app would look for whatever window is in front at that point.
    private static func aim(_ event: CGEvent, _ window: Window) {
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
    }

    static func scroll(_ spot: Spot, _ right: Double, _ down: Double) {
        // Wheel events count the other way: positive is up and left.
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(-down), wheel2: Int32(-right), wheel3: 0) else { return }
        event.location = spot.point
        aim(event, spot.window)
        event.postToPid(spot.window.pid)
    }

    static func key(_ name: String, _ modifiers: Set<Modifier>, _ window: Window) throws {
        guard let code = Keys.code(name) else { throw BridgeError("Unknown key '\(name)'. Use a character, or \(Keys.named.keys.sorted().joined(separator: ", ")).") }
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { throw BridgeError("The event could not be made.") }
            event.flags = flags(modifiers)
            event.postToPid(window.pid)
            usleep(15_000)
        }
    }

    static func type(_ text: String, _ window: Window, _ check: () throws -> Void) throws {
        for character in text {
            try check()
            let units = Array(String(character).utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: character == "\n" ? CGKeyCode(kVK_Return) : 0, keyDown: down) else { continue }
                event.flags = []
                if character != "\n" { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
                event.postToPid(window.pid)
            }
            usleep(8_000)
        }
    }
}

enum Keys {
    static let named: [String: Int] = [
        "return": kVK_Return, "enter": kVK_ANSI_KeypadEnter, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
        "escape": kVK_Escape, "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow, "home": kVK_Home, "end": kVK_End,
        "pageup": kVK_PageUp, "pagedown": kVK_PageDown, "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
    ]

    /// Where a character sits depends on the user's keyboard: Y and Z swap on a German one.
    static func code(_ name: String) -> CGKeyCode? {
        if let code = named[name] { return CGKeyCode(code) }
        let character = name == "plus" ? "+" : name
        // Text Input Sources may only be used on the main thread.
        let layout: Data? = DispatchQueue.main.sync {
            guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            return Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        }
        return layout?.withUnsafeBytes { bytes -> CGKeyCode? in
            guard let table = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            for code in UInt16(0)..<128 {
                var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(table, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
                if status == noErr, length > 0, String(utf16CodeUnits: characters, count: length) == character { return code }
            }
            return nil
        }
    }
}
