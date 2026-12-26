import ApplicationServices
import BridgeCore

/// One thing in an app's accessibility tree. Only `ChosenApps` uses this, after checking access to that app.
struct Element: Hashable {
    let raw: AXUIElement
    init(_ raw: AXUIElement) { self.raw = raw }
    static func == (a: Element, b: Element) -> Bool { CFEqual(a.raw, b.raw) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(raw)) }

    static func app(_ pid: pid_t) -> Element {
        let element = Element(AXUIElementCreateApplication(pid))
        AXUIElementSetMessagingTimeout(element.raw, 3)
        return element
    }

    // MARK: Reading

    func read(_ name: String) -> (value: CFTypeRef?, error: AXError) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(raw, name as CFString, &value)
        return (value, error)
    }
    func string(_ name: String) -> String? { (read(name).value as? String).flatMap { $0.isEmpty ? nil : $0 } }
    func element(_ name: String) -> Element? {
        guard let value = read(name).value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return Element(value as! AXUIElement)
    }
    func elements(_ name: String) -> [Element] { (read(name).value as? [AXUIElement] ?? []).map(Element.init) }
    var actions: [String] {
        var names: CFArray?
        return AXUIElementCopyActionNames(raw, &names) == .success ? names as? [String] ?? [] : []
    }
    func canSet(_ name: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(raw, name as CFString, &settable) == .success && settable.boolValue
    }

    /// The deepest element of this app at a screen point. Asked of one app, it also works when other apps are in front.
    func hit(_ point: CGPoint) -> Element? {
        var found: AXUIElement?
        return AXUIElementCopyElementAtPosition(raw, Float(point.x), Float(point.y), &found) == .success ? found.map(Element.init) : nil
    }

    // MARK: Acting

    func set(_ name: String, _ value: Any) -> AXError { AXUIElementSetAttributeValue(raw, name as CFString, value as CFTypeRef) }
    func perform(_ action: String) -> AXError { AXUIElementPerformAction(raw, action as CFString) }

    // MARK: Facts

    struct Facts {
        var role = "", subrole = "", title = "", about = "", value = ""
        var enabled = true, focused = false
        var frame: CGRect?
        var isSecure: Bool { subrole == "AXSecureTextField" || role == "AXSecureTextField" }
        /// "AXPopUpButton" reads as "popupbutton".
        var kind: String { (role.hasPrefix("AX") ? String(role.dropFirst(2)) : role).lowercased() }
    }

    private static let names = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXHelp", "AXValue", "AXEnabled", "AXFocused", "AXPosition", "AXSize"]

    /// Everything we need in one round trip. Nil when the element is gone or its app does not answer.
    var facts: Facts? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(raw, Self.names as CFArray, [], &values) == .success,
              let list = values as? [AnyObject], list.count == Self.names.count, let role = list[0] as? String else { return nil }
        func text(_ index: Int) -> String { list[index] as? String ?? "" }
        var facts = Facts()
        facts.role = role; facts.subrole = text(1); facts.title = text(2); facts.about = text(3).isEmpty ? text(4) : text(3)
        // What is in a password field must never reach an agent.
        if !facts.isSecure { facts.value = list[5] as? String ?? (list[5] as? NSNumber)?.stringValue ?? "" }
        facts.enabled = list[6] as? Bool ?? true
        facts.focused = list[7] as? Bool ?? false
        var origin = CGPoint.zero, size = CGSize.zero
        if CFGetTypeID(list[8]) == AXValueGetTypeID(), CFGetTypeID(list[9]) == AXValueGetTypeID(),
           AXValueGetValue(list[8] as! AXValue, .cgPoint, &origin), AXValueGetValue(list[9] as! AXValue, .cgSize, &size) {
            facts.frame = CGRect(origin: origin, size: size)
        }
        return facts
    }

    /// Long tables give only the rows on screen; reading thousands would take minutes.
    private var children: [Element] {
        let rows = elements("AXVisibleRows")
        return rows.isEmpty ? elements("AXChildren") : rows
    }

    /// A name a person would use for it. The value is not part of it, because typing changes the value.
    func name(_ facts: Facts) -> String {
        if !facts.title.isEmpty { return facts.title }
        if !facts.about.isEmpty { return facts.about }
        if facts.role == "AXStaticText" { return facts.value }
        return ["AXRow", "AXCell", "AXLayoutItem"].contains(facts.role) ? innerText(depth: 3) : ""
    }

    /// A row often has no name of its own, only text inside it.
    private func innerText(depth: Int) -> String {
        guard depth > 0 else { return "" }
        for child in elements("AXChildren").prefix(6) {
            if let facts = child.facts {
                if let text = [facts.title, facts.about].first(where: { !$0.isEmpty }) { return text }
                if facts.role == "AXStaticText" || facts.role == "AXTextField", !facts.value.isEmpty { return facts.value }
            }
            let inner = child.innerText(depth: depth - 1)
            if !inner.isEmpty { return inner }
        }
        return ""
    }

    /// Walks the tree, parents first, until `visit` returns false, time is up or the tree ends. Returns whether everything was seen.
    func walk(seconds: Double, limit: Int, inside area: CGRect, _ visit: (Element, Facts, Int) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        var stack = [(self, 0)], seen = 0
        while let (element, depth) = stack.popLast() {
            seen += 1
            guard seen <= limit, Date() < deadline else { return false }
            guard let facts = element.facts else { continue }
            // Things scrolled out of view cannot be used, and neither can what is inside them.
            if let frame = facts.frame, frame.width > 0, frame.height > 0, !frame.intersects(area) { continue }
            guard visit(element, facts, depth) else { return false }
            if depth < 40 { for child in element.children.reversed() { stack.append((child, depth + 1)) } }
        }
        return true
    }
}
