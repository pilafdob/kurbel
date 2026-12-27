import BridgeCore
import CoreGraphics
import Foundation

/// Something in a window: a button, a clip, a field.
struct Item {
    /// The mechanism's own way to find it again. Equal for the same thing.
    let handle: AnyHashable
    var kind: String, label: String, value = ""
    /// Screen points.
    var frame: CGRect
    var enabled = true, focused = false, secure = false

    private static let controls: Set = ["button", "checkbox", "radiobutton", "popupbutton", "menubutton", "combobox", "textfield", "slider", "incrementor", "colorwell"]
    /// Only controls count. AppKit's own views, such as a timeline or the clips in it, say "not enabled" unless their
    /// makers thought of it, although they work.
    var isDisabled: Bool { !enabled && Self.controls.contains(kind) }
}

/// A place to act: a point on the screen, in a window, and the item there if known.
struct Spot { let window: Window, point: CGPoint, item: Item? }

enum Button: String, CaseIterable { case left, right }
enum Modifier: String, CaseIterable { case cmd, shift, alt, ctrl }

enum Action {
    case click(Spot, button: Button, count: Int, modifiers: Set<Modifier>)
    /// Within one window. `holdStart` is the rest after pressing, `holdEnd` the one before letting go: some apps need them.
    case drag([Spot], modifiers: Set<Modifier>, holdStart: Double, holdEnd: Double, seconds: Double)
    case scroll(Spot, right: Double, down: Double)
    /// Into the spot's field, or into what has the focus.
    case type(String, Spot?, Window, replace: Bool)
    case key(String, modifiers: Set<Modifier>, Window)
    case menu([String], App)
    case arrange(Window, CGRect)
}

struct MenuEntry { let title: String, enabled: Bool, submenu: Bool }

/// How the engine reads elements and delivers input. Everything that depends on what macOS allows sits behind this,
/// so it can be replaced without touching turns, lanes or the checks against acting on an old look.
/// None of it may use the user's cursor or keyboard focus.
protocol Mechanism {
    /// Throws an error for the agent, naming the app, when this app cannot be operated. For an app the user set to Ask First, macOS may put its
    /// own question to them; nothing here may ask for more than that one app.
    func requireAccess(to app: App) throws
    /// Items on show in a window, parents first. `complete` is false when a limit was reached.
    func items(in window: Window, limit: Int) throws -> (items: [Item], complete: Bool)
    /// The item as it is now, or nil if it is gone.
    func refresh(_ item: Item) -> Item?
    func item(at point: CGPoint, in window: Window) -> Item?
    func focused(in app: App) -> Item?
    /// The entries below a menu path; an empty path lists the menus.
    func menu(_ path: [String], in app: App) throws -> [MenuEntry]
    /// Does it and says how, in a few words. Calls `check` between small steps, and undoes a half-made drag when it throws.
    func perform(_ action: Action, check: () throws -> Void) throws -> String
}
