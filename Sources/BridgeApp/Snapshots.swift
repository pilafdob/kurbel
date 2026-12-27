#if DEBUG
import AppKit
import BridgeCore
import BridgeHost
import SwiftUI

/// Draws our own windows with invented agents into PNG files, for docs/screenshots. It uses no screen capture, no agent
/// socket and no saved settings:  BridgeApp --snapshots docs/screenshots
enum Snapshots {
    private static let looks: [(String, NSAppearance.Name)] = [
        ("light", .aqua), ("dark", .darkAqua),
    ]

    static func run(into folder: URL) -> Never {
        NSApplication.shared.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let icon = NSImage(size: NSSize(width: 512, height: 512))
        icon.addRepresentation(CrankIcon.app(pixels: 1024))
        NSApp.applicationIconImage = icon

        let delegate = AppDelegate(store: MemoryStore()), model = delegate.model
        fill(model)
        model.skill = MainActor.assumeIsolated { ClaudeSkill(showing: .installed("0.2.0")) }
        let request = model.requests[0]
        for (name, look) in looks {
            let settings = delegate.settings.make()
            for (index, pane) in SettingsPane.allCases.enumerated() {
                (settings.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = index
                save(settings, look, folder, "settings-\(pane.rawValue)-\(name)")
            }
            let activity = delegate.makeActivity()
            save(activity, look, folder, "activity-\(name)")
            save(delegate.makeWelcome(isInstalled: true), look, folder, "welcome-\(name)")
            save(delegate.approval.makePanel(request, delay: 0), look, folder, "approval-\(name)")
        }
        // Increased contrast is a setting of the whole Mac, so only the contents are drawn with it, without title bars.
        for (name, scheme) in [("light", ColorScheme.light), ("dark", .dark)] {
            func contents(_ view: some View, _ file: String) {
                let window = NSWindow(contentViewController: NSHostingController(rootView: view.background(.background)
                    .environment(\.colorScheme, scheme).environment(\._colorSchemeContrast, .increased)))
                window.styleMask = .borderless
                save(window, name == "light" ? .aqua : .darkAqua, folder, "\(file)-\(name)-contrast")
            }
            contents(AppsPane(model: model), "settings-apps")
            contents(ActivityView(model: model).frame(width: 760, height: 460), "activity")
            contents(ApprovalView(request: request, readiness: .init(after: 0)) { _ in }, "approval")
        }
        let fresh = AppDelegate(store: MemoryStore())
        fresh.model.skill = MainActor.assumeIsolated { ClaudeSkill(showing: .none) }
        save(fresh.makeWelcome(isInstalled: false), .aqua, folder, "welcome-new-light")
        let empty = AppDelegate(store: MemoryStore()).makeActivity()
        save(empty, .aqua, folder, "activity-empty-light")
        saveBorders(folder)
        saveIcons(folder)
        exit(0)
    }

    private static func save(_ window: NSWindow, _ look: NSAppearance.Name, _ folder: URL, _ name: String) {
        NSApp.appearance = NSAppearance(named: look)
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let view = window.contentView?.superview, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        write(bitmap, folder, name)
        window.orderOut(nil)
    }

    private static func write(_ bitmap: NSBitmapImageRep, _ folder: URL, _ name: String) {
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// The pink border around a free window and around a maximised one, on a made-up screen of 700 by 420 points.
    private static func saveBorders(_ folder: URL) {
        let screen = NSRect(x: 0, y: 0, width: 700, height: 420), usable = NSRect(x: 0, y: 40, width: 700, height: 355), scale: CGFloat = 2, margin: CGFloat = 44
        for (name, box) in [("free", NSRect(x: 90, y: 90, width: 520, height: 260)), ("maximised", usable), ("left-half", NSRect(x: 0, y: 40, width: 350, height: 355))] {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(screen.width * scale), pixelsHigh: Int(screen.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            guard let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else { return }
            context.scaleBy(x: scale, y: scale)
            context.setFillColor(CGColor(srgbRed: 0.35, green: 0.45, blue: 0.5, alpha: 1)); context.fill(screen)
            context.setFillColor(CGColor(gray: 0.13, alpha: 1))
            context.addPath(CGPath(roundedRect: box, cornerWidth: 12, cornerHeight: 12, transform: nil)); context.fillPath()
            let border = FrameWindow()
            context.saveGState()
            context.translateBy(x: box.minX - margin, y: box.minY - margin)
            border.layerForSnapshot(window: box.size, screen: usable.offsetBy(dx: -box.minX, dy: -box.minY), scale: scale)?.render(in: context)
            context.restoreGState()
            // The menu bar lies above everything.
            context.setFillColor(CGColor(gray: 0.9, alpha: 1)); context.fill(CGRect(x: 0, y: usable.maxY, width: screen.width, height: screen.maxY - usable.maxY))
            write(bitmap, folder, "border-\(name)")
        }
    }

    /// Every menu bar state at 1x and 2x, light and dark, enlarged; and the app icon at every size.
    private static func saveIcons(_ folder: URL) {
        func draw(_ size: NSSize, _ name: String, _ body: () -> Void) {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            body()
            NSGraphicsContext.restoreGraphicsState()
            write(bitmap, folder, name)
        }
        let states: [(CrankIcon.State, Int)] = [(.idle, 0), (.working, 2), (.working, 4), (.working, 6), (.controlling, 0), (.asking, 0), (.stopped, 0)]
        draw(NSSize(width: 1120, height: 520), "menu-bar-icon") {
            for (row, (height, scale)) in [(18, 1), (18, 2), (16, 1), (16, 2)].enumerated() {
                for dark in [false, true] {
                    let left = dark ? 560 : 0, bottom = 390 - row * 130
                    (dark ? NSColor(white: 0.15, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                    NSRect(x: left, y: bottom, width: 560, height: 130).fill()
                    for (column, (state, step)) in states.enumerated() {
                        let image = CrankIcon.menuBar(state, step: step, height: CGFloat(height))
                        let small = image.size
                        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(small.width) * scale, pixelsHigh: height * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
                        let whole = NSRect(x: 0, y: 0, width: pixels.pixelsWide, height: pixels.pixelsHigh)
                        image.draw(in: whole)
                        if dark { NSColor.white.set(); whole.fill(using: .sourceAtop) }
                        NSGraphicsContext.restoreGraphicsState()
                        // Enlarged without smoothing, to judge the real pixels.
                        NSGraphicsContext.current?.imageInterpolation = .none
                        let shown = CGFloat(4) / CGFloat(scale)
                        pixels.draw(in: NSRect(x: CGFloat(left + 8 + column * 78), y: CGFloat(bottom + 30), width: whole.width * shown * 0.66, height: whole.height * shown * 0.66),
                                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                    }
                }
            }
        }
        draw(NSSize(width: 1200, height: 560), "app-icon-sizes") {
            NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 1200, height: 560).fill()
            var x = 20
            for size in [512, 256, 128, 64, 32, 16] {
                CrankIcon.app(pixels: size).draw(in: NSRect(x: x, y: 24, width: size, height: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                x += size + 20
            }
        }
    }

    /// Invented agents, apps and work.
    private static func fill(_ model: AppModel) {
        let studio = Program(name: "Storyboard", path: "/Applications/Storyboard.app", identifier: "example.storyboard", team: "EXAMPLE", signer: "Example Studio")
        let runner = Program(name: "storyboard-agent", path: "/Applications/Storyboard.app/Contents/MacOS/storyboard-agent", identifier: "example.agent", team: "EXAMPLE", signer: "Example Studio")
        func client(_ name: String) -> Client { Client(name: name, program: runner, app: studio, usesOurTool: true, origin: name) }
        let now = Date()
        model.agents = [
            Agent(id: "a", client: client("Title Designer"), since: now - 900, control: [.motion]),
            Agent(id: "b", client: client("Timeline Editor"), since: now - 700, control: []),
            Agent(id: "c", client: client("Sound Helper"), since: now - 400, control: []),
        ]
        func work(_ session: String, _ agent: String, _ tool: String, _ start: Double, _ length: Double?, _ failure: String? = nil) -> Work {
            Work(session: session, agent: agent, tool: tool, started: now - start, ended: length.map { now - start + $0 }, failure: failure)
        }
        model.work = [
            work("b", "Timeline Editor", "media_probe", 560, 6), work("a", "Title Designer", "motion_templates", 520, 9),
            work("b", "Timeline Editor", "fcp_build_timeline", 480, 95), work("a", "Title Designer", "motion_inspect", 455, 14),
            work("a", "Title Designer", "motion_edit", 420, 60), work("c", "Sound Helper", "logic_render_midi", 330, 130),
            work("a", "Title Designer", "render", 300, 45, "Compressor is open. Quit it, then render again."), work("b", "Timeline Editor", "fcp_validate", 210, 20),
            work("a", "Title Designer", "render", 150, nil), work("b", "Timeline Editor", "preview_frames", 100, nil),
        ]
        model.problems = [Problem(id: "1", title: "A render by Title Designer failed", reason: "Compressor is open. Quit it, then render again.", fix: .dismiss)]
        model.requests = [Gate.Request(id: UUID(), session: "a", client: client("Title Designer"), apps: [.motion],
                                       reason: "Drag the title above the logo in the open Motion project", expires: now + 50)]
        var policy = Policy()
        policy.controlOn = [CreatorApp.motion.rawValue]
        policy.approvals = [.init(client: ClientIdentity(app: "x", program: "y", name: "z"), clientTitle: "Storyboard (Title Designer)", apps: [CreatorApp.motion.rawValue], date: now)]
        model.policy = policy
        model.allowedByMacOS = [.motion]
        model.canSeeScreen = true
    }
}
#endif
