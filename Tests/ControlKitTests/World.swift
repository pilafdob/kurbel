import BridgeCore
import CoreGraphics
import Foundation
@testable import ControlKit

/// Two simulated apps with clips in a window each. It notices when two actions run in one app at the same time.
/// Nothing in these tests touches a real app.
final class World: Screen, Mechanism {
    struct Clip { var label: String, x: Double, y: Double; var secure = false, enabled = true, kind = "layoutitem" }
    private let lock = NSLock()
    private var clips: [CGWindowID: [Clip]] = [1: World.row, 2: World.row]
    private var active: [pid_t: Int] = [:]
    private(set) var mixed = 0, mostAtOnce = 0, dropped: [String] = [], typed: [String] = []
    var frames: [CGWindowID: CGRect] = [1: CGRect(x: 50, y: 60, width: 400, height: 200), 2: CGRect(x: 500, y: 60, width: 400, height: 200)]
    var canCapture = true, access = true, ignoresInput = false, focusIsSecure = false

    private static let row = (0..<4).map { Clip(label: "clip\($0)", x: Double($0) * 80 + 30, y: 30) }

    func at(_ window: CGWindowID, _ index: Int) -> Clip { lock.withLock { clips[window]![index] } }
    /// A change by the user, which no agent is told about.
    func edit(_ window: CGWindowID, _ index: Int, _ body: (inout Clip) -> Void) { lock.withLock { body(&clips[window]![index]) } }

    // Screen
    func apps() -> [App] { [App(pid: 11, bundleID: "test.one", name: "One"), App(pid: 22, bundleID: "test.two", name: "Two"), App(pid: 33, bundleID: "test.bank", name: "Bank")] }
    func windows() -> [Window] { frames.sorted { $0.key < $1.key }.map { Window(id: $0.key, pid: $0.key == 1 ? 11 : $0.key == 2 ? 22 : 33, title: "w\($0.key)", frame: $0.value) } }
    func picture(_ window: Window) -> Picture? {
        guard canCapture else { return nil }
        let width = Int(window.frame.width / 4), height = Int(window.frame.height / 4)
        var picture = Picture(width: width, height: height, pixels: [UInt8](repeating: 20, count: width * height))
        for (index, clip) in lock.withLock({ clips[window.id] ?? [] }).enumerated() {
            for y in 0..<height where abs(Double(y) * 4 - clip.y) < 12 { for x in 0..<width where abs(Double(x) * 4 - clip.x) < 24 { picture.pixels[y * width + x] = UInt8(90 + index * 40) } }
        }
        return picture
    }
    func capture(_ window: Window, scale: CGFloat, area: CGRect?) throws -> CGImage {
        guard canCapture else { throw BridgeError("cannot capture") }
        return CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }

    // Mechanism
    private struct Handle: Hashable { let window: CGWindowID, index: Int }
    private func item(_ handle: Handle) -> Item {
        let clip = at(handle.window, handle.index), frame = frames[handle.window]!
        return Item(handle: handle, kind: clip.kind, label: clip.label, frame: CGRect(x: frame.minX + clip.x - 24, y: frame.minY + clip.y - 12, width: 48, height: 24), enabled: clip.enabled, secure: clip.secure)
    }
    func requireAccess(to app: App) throws { if !access { throw BridgeError("no access to \(app.name)") } }
    func items(in window: Window, limit: Int) throws -> (items: [Item], complete: Bool) { ((0..<4).map { item(Handle(window: window.id, index: $0)) }, true) }
    func refresh(_ item: Item) -> Item? { self.item(item.handle.base as! Handle) }
    func item(at point: CGPoint, in window: Window) -> Item? { (0..<4).map { item(Handle(window: window.id, index: $0)) }.last { $0.frame.contains(point) } }
    func focused(in app: App) -> Item? { Item(handle: 0, kind: "textfield", label: "", frame: .zero, secure: focusIsSecure) }
    func menu(_ path: [String], in app: App) throws -> [MenuEntry] { [MenuEntry(title: "Edit", enabled: true, submenu: true)] }

    func perform(_ action: Action, check: () throws -> Void) throws -> String {
        let pid: pid_t = switch action {
        case .click(let spot, _, _, _), .scroll(let spot, _, _): spot.window.pid
        case .drag(let path, _, _, _, _): path[0].window.pid
        case .type(_, _, let window, _), .key(_, _, let window), .arrange(let window, _): window.pid
        case .menu(_, let app): app.pid
        }
        lock.withLock { active[pid, default: 0] += 1; if active[pid]! > 1 { mixed += 1 }; mostAtOnce = max(mostAtOnce, active.values.reduce(0, +)) }
        defer { lock.withLock { active[pid]! -= 1 } }
        if ignoresInput { return "nothing" }
        if case .type(let text, _, _, _) = action { lock.withLock { typed.append(text) } }
        guard case .drag(let path, _, _, _, let seconds) = action, let start = path.first, let end = path.last,
              let handle = (start.item ?? item(at: start.point, in: start.window))?.handle.base as? Handle else { return "simulated" }
        let before = at(handle.window, handle.index)
        for step in 1...10 {
            do { try check() } catch { edit(handle.window, handle.index) { $0 = before }; throw error }
            edit(handle.window, handle.index) { $0.x = before.x + (end.point.x - start.point.x) * Double(step) / 10; $0.y = before.y + (end.point.y - start.point.y) * Double(step) / 10 }
            usleep(UInt32(seconds * 100_000))
        }
        lock.withLock { dropped.append(before.label) }
        return "simulated"
    }
}

extension Engine {
    static func simulated(_ world: World) -> Engine { Engine(screen: world, mechanism: world) { _, app in app != "test.bank" } }

    /// Calls a tool as an agent would.
    @discardableResult
    func call(_ agent: String, _ name: String, _ arguments: JSON = [:]) throws -> String {
        let tool = (ControlTools.control(self) + ControlTools.coordination(self)).first { $0.name == name }!
        // Through JSON, because numbers arrive differently that way.
        let arguments = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: arguments)) as! JSON
        return try tool.call(arguments, session: agent).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
}

func inParallel(_ count: Int, _ body: @escaping (Int) -> Void) {
    let group = DispatchGroup()
    for index in 0..<count { group.enter(); Thread.detachNewThread { body(index); group.leave() } }
    group.wait()
}

func eventually(_ condition: () -> Bool) -> Bool {
    for _ in 0..<200 { if condition() { return true }; usleep(10_000) }
    return false
}

/// The error an agent would read, or "" when the call worked.
func refusal(_ body: () throws -> Void) -> String { do { try body(); return "" } catch { return "\(error)" } }

final class Box<T> { private let lock = NSLock(); private var stored: T; init(_ value: T) { stored = value }
    var value: T { lock.withLock { stored } }
    func change(_ body: (inout T) -> Void) { lock.withLock { body(&stored) } } }
