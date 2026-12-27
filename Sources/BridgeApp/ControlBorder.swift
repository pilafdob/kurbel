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
        let order = list.compactMap { $0[kCGWindowNumber as String] as? Int }
        for target in targets {
            let frame = frames[target.id] ?? FrameWindow()
            // An app that comes to the front passes its border. The windows in front of it can be the same as before.
            frame.isCovered = BorderGeometry.isCovered(border: frame.number, window: Int(target.id), order: order)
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
    /// How far the light needs to be seen well, and how far it reaches into a window that leaves no room outside.
    private static let room: CGFloat = 20, depth: CGFloat = 18
    private let window: NSWindow
    private let line = CAShapeLayer(), glow = LightLayer(strength: 0.7, reach: 5), halo = LightLayer(strength: 0.75, reach: 17)
    private var target: ControlBorder.Target?
    private var scale: CGFloat = 2
    var isCovered = false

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
        for layer in [halo, glow, line] { view.layer?.addSublayer(layer) }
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
            draw(around: NSRect(origin: NSPoint(x: Self.margin, y: Self.margin), size: new.bounds.size), screen: screen(for: frame.insetBy(dx: Self.margin, dy: Self.margin), in: frame))
        }
        if isCovered || target?.id != new.id || target?.front != new.front { window.order(.above, relativeTo: Int(new.id)) }
        if target == nil { fade(to: 1) }
        target = new
    }

    /// The visible part of the screen the window is on, in coordinates of this border's own window.
    private func screen(for window: NSRect, in frame: NSRect) -> NSRect {
        func shared(_ screen: NSScreen) -> CGFloat { let part = screen.frame.intersection(window); return part.isNull ? 0 : part.width * part.height }
        guard let screen = NSScreen.screens.max(by: { shared($0) < shared($1) }), shared(screen) > 0 else { return window.insetBy(dx: -Self.margin, dy: -Self.margin).offsetBy(dx: -frame.minX, dy: -frame.minY) }
        scale = screen.backingScaleFactor
        // In full screen there is neither menu bar nor Dock.
        let seen = screen.visibleFrame.insetBy(dx: -1, dy: -1).contains(window) ? screen.visibleFrame : screen.frame
        return seen.offsetBy(dx: -frame.minX, dy: -frame.minY)
    }

    /// Draws the border around `box`. Everything counts from the bottom left of this border's window.
    func draw(around box: NSRect, screen: NSRect) {
        let shape = BorderGeometry.shape(around: box, screen: screen, line: line.lineWidth, light: Self.room)
        let path = CGPath(roundedRect: shape.line, cornerWidth: Self.corner, cornerHeight: Self.corner, transform: nil)
        func ring(_ width: CGFloat) -> CGPath { path.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 10) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.path = path
        // The wide light shines outwards only. Inside it would tint the picture people are judging colours by. Where the
        // window reaches the edge of the screen there is no outside, so a narrow strip of the window has to do.
        let everywhere = NSRect(origin: .zero, size: window.frame.size)
        halo.region = CGPath(rect: everywhere, transform: nil).subtracting(path)
        halo.strips = BorderGeometry.strips(shape, depth: Self.depth)
        // Layers added by hand draw for ordinary displays unless told otherwise, which looks blurred on a Retina one.
        line.contentsScale = scale
        for light in [halo, glow] {
            light.contentsScale = scale
            light.frame = everywhere
            light.path = path
            light.setNeedsDisplay()
        }
        CATransaction.commit()
    }

    /// For pictures of the border: this window's drawing, sized for a window of `size` on a screen of `screen`.
    func layerForSnapshot(window size: NSSize, screen: NSRect, scale: CGFloat) -> CALayer? {
        self.scale = scale
        window.setFrame(NSRect(x: -9000, y: -9000, width: size.width + 2 * Self.margin, height: size.height + 2 * Self.margin), display: false)
        halo.removeAllAnimations()
        draw(around: NSRect(origin: NSPoint(x: Self.margin, y: Self.margin), size: size), screen: screen.offsetBy(dx: Self.margin, dy: Self.margin))
        for light in [halo, glow] { light.displayIfNeeded() }
        return window.contentView?.layer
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

/// Light along a line, strongest at the line and fading out on both sides. Drawn by hand: a layer's shadow would do the same
/// on the screen, but can't be drawn into a picture, so nobody could check it.
private final class LightLayer: CALayer {
    var path: CGPath?, region: CGPath?
    /// Drawn inside the path, as light that comes in from the outer edge.
    var strips: [(side: BorderGeometry.Side, rect: CGRect)] = []
    private let strength: CGFloat, reach: CGFloat

    init(strength: CGFloat, reach: CGFloat) { self.strength = strength; self.reach = reach; super.init() }
    /// Core Animation copies layers while it animates them.
    override init(layer: Any) {
        let other = layer as? LightLayer
        strength = other?.strength ?? 0; reach = other?.reach ?? 1; path = other?.path; region = other?.region; strips = other?.strips ?? []
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(in context: CGContext) {
        guard let path else { return }
        context.saveGState()
        context.addPath(path); context.clip()
        for strip in strips { shine(strip.side, strip.rect, in: context) }
        context.restoreGState()
        if let region { context.addPath(region); context.clip() }
        context.setLineJoin(.round)
        // Strokes from wide to narrow. Each adds just enough to follow a bell curve.
        var covered: CGFloat = 0
        for distance in stride(from: reach * 2.4, through: 0.5, by: -max(0.5, reach / 14)) {
            let wanted = strength * exp(-(distance / reach) * (distance / reach))
            context.setStrokeColor(Style.workingNS.withAlphaComponent(max(0, 1 - (1 - wanted) / (1 - covered))).cgColor)
            context.setLineWidth(distance * 2)
            context.addPath(path)
            context.strokePath()
            covered = wanted
        }
    }

    private func shine(_ side: BorderGeometry.Side, _ rect: CGRect, in context: CGContext) {
        // A bell curve that ends at nothing, so the strip has no visible edge.
        let steps = (0...8).map { CGFloat($0) / 8 }, end = exp(-4.0)
        let colors = steps.map { Style.workingNS.withAlphaComponent(0.5 * (exp(-4 * $0 * $0) - end) / (1 - end)).cgColor }
        guard let light = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: steps) else { return }
        let (from, to): (CGPoint, CGPoint) = switch side {
        case .left: (CGPoint(x: rect.minX, y: 0), CGPoint(x: rect.maxX, y: 0))
        case .right: (CGPoint(x: rect.maxX, y: 0), CGPoint(x: rect.minX, y: 0))
        case .bottom: (CGPoint(x: 0, y: rect.minY), CGPoint(x: 0, y: rect.maxY))
        case .top: (CGPoint(x: 0, y: rect.maxY), CGPoint(x: 0, y: rect.minY))
        }
        context.saveGState()
        context.clip(to: rect)
        context.drawLinearGradient(light, start: from, end: to, options: [])
        context.restoreGState()
    }
}
