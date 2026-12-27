import ApplicationServices
import BridgeCore
import Foundation

/// What an element or a window offers by itself. Tested on 27 December 2026: Final Cut Pro ignores mouse and key events sent
/// to its process, although macOS lets them through, but follows all of this. So this comes first, and events last.
extension Element {
    private func ancestors(_ limit: Int) -> [Element] {
        var chain = [self]
        while chain.count <= limit, let parent = chain.last?.element("AXParent"), parent.string("AXRole") != "AXWindow" { chain.append(parent) }
        return chain
    }

    /// Selects the row, clip or item this belongs to. False when nothing there can be selected.
    func select() -> Bool {
        let chain = ancestors(6)
        for (index, element) in chain.enumerated() {
            if element.canSet("AXSelected"), element.set("AXSelected", true) == .success, element.isSelected { return true }
            guard index + 1 < chain.count else { break }
            for list in ["AXSelectedRows", "AXSelectedChildren"] where chain[index + 1].canSet(list) {
                if chain[index + 1].set(list, [element.raw]) == .success, chain[index + 1].elements(list).contains(element) { return true }
            }
        }
        return false
    }
    private var isSelected: Bool { read("AXSelected").value as? Bool == true }

    /// What a double click usually means.
    func open() -> Bool {
        ancestors(4).first { $0.actions.contains("AXOpen") }.map { [.success, .cannotComplete].contains($0.perform("AXOpen")) } ?? false
    }

    /// Moves the scroll area around this by a distance in points. False when it has no scroll bar, or is at its end.
    func scroll(right: Double, down: Double) -> Bool {
        guard let area = ancestors(20).first(where: { $0.string("AXRole") == "AXScrollArea" }), let shown = area.facts?.frame?.size else { return false }
        let whole = area.elements("AXContents").first?.facts?.frame?.size ?? shown
        func move(_ name: String, _ distance: Double, _ hidden: CGFloat) -> Bool {
            guard distance != 0, hidden > 1, let bar = area.element(name), let now = (bar.read("AXValue").value as? NSNumber)?.doubleValue else { return false }
            let wanted = min(1, max(0, now + distance / hidden))
            return wanted != now && bar.set("AXValue", wanted) == .success
        }
        let sideways = move("AXHorizontalScrollBar", right, whole.width - shown.width)
        return move("AXVerticalScrollBar", down, whole.height - shown.height) || sideways
    }

    var isText: Bool { ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(string("AXRole") ?? "") }
}

/// The keys of a menu command, as the menu shows them.
struct Shortcut: Hashable {
    let key: String, modifiers: Set<Modifier>

    /// The bits of AXMenuItemCmdModifiers. Command is meant unless the fourth one says otherwise.
    init?(character: String, bits: Int) {
        let named = [" ": "space", "\r": "return", "\t": "tab", "\u{1B}": "escape", "\u{8}": "delete", "\u{7F}": "delete"]
        guard !character.isEmpty else { return nil }
        key = named[character] ?? character.lowercased()
        var held: Set<Modifier> = bits & 8 == 0 ? [.cmd] : []
        if bits & 1 != 0 { held.insert(.shift) }
        if bits & 2 != 0 { held.insert(.alt) }
        if bits & 4 != 0 { held.insert(.ctrl) }
        modifiers = held
    }
    init(_ key: String, _ modifiers: Set<Modifier>) { self.key = key == "plus" ? "+" : key; self.modifiers = modifiers }
}
