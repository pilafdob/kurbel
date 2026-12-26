import AppKit
import BridgeHost
import Combine
import ControlKit

/// A glowing border around the windows an agent is working in, so it is always clear where not to click.
///
/// Each border is a window of our own that ignores the mouse and sits right above the window it frames, so it moves behind
/// other windows together with it. Positions come from the public window list, which needs no permission.
final class ControlBorder {
    static let setting = "showsControlBorder"
    /// Calls can be shorter than a blink. The border stays this long after the last one.
    private static let linger: TimeInterval = 2
    private static let mostWindows = 6

    private let model: AppModel
    private var changes: AnyCancellable?, timer: Timer?
    private var lastSeen: [ControlTools.Occupied: Date] = [:]
    private var frames: [CGWindowID: FrameWindow] = [:]

    init(model: AppModel) { self.model = model }

    func start() {
        changes = model.objectWillChange.merge(with: NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in }.eraseToAnyPublisher())
            .receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }
    }

    /// Runs after every change, and many times a second while a border is showing, to follow moving windows.
    private func update() {
        let now = Date()
        var working = ControlTools.occupied
        // Finished calls count for a moment too, so a series of short ones gives a steady border.
        for work in model.host.work.suffix(40) {
            if let app = work.operatedApp, now.timeIntervalSince(work.ended ?? now) < Self.linger { working.insert(.init(bundleID: app.bundleID)) }
        }
        for place in working { lastSeen[place] = now }
        lastSeen = lastSeen.filter { now.timeIntervalSince($0.value) < Self.linger }
        if model.gate.isStopped || !UserDefaults.standard.bool(forKey: Self.setting) { lastSeen = [:] }

        guard !lastSeen.isEmpty else {
            timer?.invalidate(); timer = nil
            frames.values.forEach { $0.leave() }
            frames = [:]
            return
        }
        if timer == nil {
            let new = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.update() }
            RunLoop.main.add(new, forMode: .common)
            timer = new
        }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        show(Self.windows(of: Set(lastSeen.keys), in: list), list)
    }

    private func show(_ targets: [Target], _ list: [[String: Any]]) {
        let wanted = Set(targets.map(\.id))
        for (id, frame) in frames where !wanted.contains(id) { frame.leave(); frames[id] = nil }
        for target in targets {
            let frame = frames[target.id] ?? FrameWindow()
            frame.surround(target, reported: list.first { $0[kCGWindowNumber as String] as? Int == frame.number }.flatMap(Self.bounds))
            frames[target.id] = frame
        }
    }

    // MARK: Finding windows

    struct Target: Equatable {
        let id: CGWindowID
        /// As the window list gives it, with the origin at the top left of the main screen.
        let bounds: CGRect
        /// The window directly in front of it, to notice when the order changes.
        let front: CGWindowID?
    }

    private static func bounds(_ info: [String: Any]) -> CGRect? {
        (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    private static func windows(of places: Set<ControlTools.Occupied>, in list: [[String: Any]]) -> [Target] {
        let apps = Dictionary(grouping: places, by: \.bundleID)
        var pids: [pid_t: [ControlTools.Occupied]] = [:]
        for (bundleID, places) in apps {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) { pids[app.processIdentifier] = places }
        }
        return targets(in: list, pids: pids.mapValues { places in places.contains { $0.window == nil } ? nil : Set(places.compactMap(\.window)) })
    }

    /// `pids` maps each app to the windows in use, or to nil for all of them. The list runs from front to back.
    static func targets(in list: [[String: Any]], pids: [pid_t: Set<CGWindowID>?]) -> [Target] {
        var found: [Target] = [], front: CGWindowID?
        for info in list {
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, let pid = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            defer { if pid != getpid() { front = id } }
            guard let chosen = pids[pid], chosen?.contains(id) ?? true, (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let bounds = bounds(info),
                  // Leaves out tooltips, thin helper windows and the like.
                  bounds.width >= 200, bounds.height >= 120 else { continue }
            found.append(Target(id: id, bounds: bounds, front: front))
            if found.count == mostWindows { break }
        }
        return found
    }
}

/// One border.
final class FrameWindow {
    private static let margin: CGFloat = 44, corner: CGFloat = 16
    private let window: NSWindow
    private let line = CAShapeLayer(), glow = CALayer(), halo = CALayer(), onlyOutside = CAShapeLayer()
    private var target: ControlBorder.Target?

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .transient]
        window.setAccessibilityElement(false)

        let view = NSView()
        view.wantsLayer = true
        window.contentView = view
        line.fillColor = nil
        line.strokeColor = Style.workingNS.cgColor
        line.lineWidth = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 5 : 2.5
        // Light only: these draw nothing themselves, just the soft shadow of a wider ring.
        for (layer, radius) in [(halo, 18.0), (glow, 6.0)] {
            layer.shadowColor = Style.workingNS.cgColor
            layer.shadowRadius = radius
            layer.shadowOffset = .zero
            layer.shadowOpacity = 1
        }
        for layer in [halo, glow, line] { view.layer?.addSublayer(layer) }
        halo.opacity = 0.8
        onlyOutside.fillRule = .evenOdd
        halo.mask = onlyOutside
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 0.55; breathe.toValue = 1
            breathe.duration = 1.4; breathe.autoreverses = true; breathe.repeatCount = .infinity
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            halo.add(breathe, forKey: "breathe")
        }
        window.alphaValue = 0
    }

    var number: Int { window.windowNumber }

    /// `reported` is where the window list sees this border right now. While someone swipes to another desktop, the list
    /// shifts all windows, this one included. Only the distance between the two says whether the border is in the wrong place.
    func surround(_ new: ControlBorder.Target, reported: CGRect?) {
        let wanted = new.bounds.insetBy(dx: -Self.margin, dy: -Self.margin)
        if let frame = BorderGeometry.corrected(window.frame, reported: target == nil ? nil : reported, wanted: wanted, screenHeight: NSScreen.screens.first?.frame.height ?? 0) {
            window.setFrame(frame, display: false)
            let box = NSRect(origin: NSPoint(x: Self.margin, y: Self.margin), size: new.bounds.size)
            let path = CGPath(roundedRect: box, cornerWidth: Self.corner, cornerHeight: Self.corner, transform: nil)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            line.path = path
            func ring(_ width: CGFloat) -> CGPath { path.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 10) }
            glow.shadowPath = ring(7)
            halo.shadowPath = ring(18)
            // The wide light shines outwards only. Inside it would tint the picture people are judging colours by.
            let outside = CGMutablePath()
            outside.addRect(NSRect(origin: .zero, size: window.frame.size))
            outside.addPath(path)
            onlyOutside.path = outside
            CATransaction.commit()
        }
        if target?.id != new.id || target?.front != new.front { window.order(.above, relativeTo: Int(new.id)) }
        if target == nil { fade(to: 1) }
        target = new
    }

    func leave() {
        fade(to: 0) { [window] in window.orderOut(nil) }
    }

    private func fade(to alpha: CGFloat, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            window.animator().alphaValue = alpha
        }, completionHandler: done)
    }
}
