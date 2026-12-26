import AppKit
import BridgeCore

// A stand-in for a creative app. It writes every event it receives, and every result, to a JSON lines file, so a test can
// compare what was asked with what arrived. Usage: ControlFixture --name A --log /path/a.jsonl --origin 40,80
func option(_ name: String) -> String? {
    let all = CommandLine.arguments
    return all.firstIndex(of: "--" + name).flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil }
}
let fixtureName = option("name") ?? "A"

enum Journal {
    private static let handle: FileHandle? = option("log").flatMap { path in
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }
    static func write(_ kind: String, _ facts: [String: Any] = [:]) {
        var line = facts
        line["event"] = kind; line["time"] = Date().timeIntervalSince1970; line["active"] = NSApp.isActive
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys) else { return }
        handle?.write(data + Data([0x0A]))
    }
}

func names(_ flags: NSEvent.ModifierFlags) -> [String] {
    [(NSEvent.ModifierFlags.command, "cmd"), (.shift, "shift"), (.option, "alt"), (.control, "ctrl")].compactMap { flags.contains($0.0) ? $0.1 : nil }
}

/// By default AppKit uses up a click on a window that is not in front, just to select the window. Views can choose to get it
/// too, and creative apps differ in this, so tests can have it both ways.
let clicksReachInactiveWindow = CommandLine.arguments.contains("--first-mouse")

/// Clips on tracks. Tracks 0 and 1 follow the mouse through mouseDragged; track 2 runs its own event loop while dragging,
/// as many professional apps do.
final class Timeline: NSView {
    struct Clip { let name: String; var track: Int, x: CGFloat }
    /// One accessibility element per clip, kept so that a reference to it stays valid while the clip moves.
    private final class ClipElement: NSAccessibilityElement {
        weak var timeline: Timeline?; let name: String
        init(_ timeline: Timeline, _ name: String) { self.timeline = timeline; self.name = name; super.init() }
        override func accessibilityRole() -> NSAccessibility.Role? { .layoutItem }
        override func accessibilityLabel() -> String? { "Clip \(name)" }
        override func accessibilityParent() -> Any? { timeline }
        override func accessibilityFrame() -> NSRect {
            guard let timeline, let window = timeline.window, let clip = timeline.clips.first(where: { $0.name == name }) else { return .zero }
            return window.convertToScreen(timeline.convert(timeline.rect(clip), to: nil))
        }
    }
    private var elements: [String: ClipElement] = [:]
    static let row: CGFloat = 44, clipSize = CGSize(width: 90, height: 36)
    private var clips = (0..<9).map { Clip(name: "\(fixtureName)\($0 + 1)", track: $0 / 3, x: CGFloat($0 % 3) * 130 + 10) }
    private var selected: Int?, grab = CGPoint.zero, start: Clip?, moves = 0
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { clicksReachInactiveWindow }

    func rect(_ clip: Clip) -> CGRect { CGRect(origin: CGPoint(x: clip.x, y: CGFloat(clip.track) * Self.row + 4), size: Self.clipSize) }

    override func draw(_ dirty: NSRect) {
        for track in 0..<3 {
            NSColor(white: track % 2 == 0 ? 0.16 : 0.2, alpha: 1).setFill()
            CGRect(x: 0, y: CGFloat(track) * Self.row, width: bounds.width, height: Self.row).fill()
        }
        for (index, clip) in clips.enumerated() {
            (index == selected ? NSColor.systemYellow : .systemTeal).setFill()
            NSBezierPath(roundedRect: rect(clip), xRadius: 5, yRadius: 5).fill()
            (clip.name as NSString).draw(at: CGPoint(x: clip.x + 8, y: rect(clip).minY + 8), withAttributes: [.foregroundColor: NSColor.black, .font: NSFont.boldSystemFont(ofSize: 14)])
        }
    }

    private func press(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        Journal.write("timeline down", ["x": point.x, "y": point.y, "clicks": event.clickCount, "modifiers": names(event.modifierFlags)])
        selected = clips.lastIndex { rect($0).contains(point) }
        start = selected.map { clips[$0] }; grab = point; moves = 0
        needsDisplay = true
    }
    private func follow(_ event: NSEvent) {
        guard let selected, let start else { return }
        let point = convert(event.locationInWindow, from: nil)
        moves += 1
        clips[selected].x = max(0, min(bounds.width - Self.clipSize.width, start.x + point.x - grab.x))
        clips[selected].track = max(0, min(2, Int(floor(point.y / Self.row))))
        needsDisplay = true
    }
    private func release(_ event: NSEvent) {
        guard let selected, let start else { return Journal.write("timeline up") }
        let clip = clips[selected]
        let copied = event.modifierFlags.contains(.option) && moves > 0
        if copied { clips.append(Clip(name: start.name + "+", track: clip.track, x: clip.x)); clips[selected] = start }
        Journal.write(moves > 0 ? "clip moved" : "clip clicked", ["clip": start.name, "x": clip.x, "track": clip.track, "from_x": start.x, "from_track": start.track,
                                                                  "moves": moves, "clicks": event.clickCount, "copied": copied, "modifiers": names(event.modifierFlags)])
        self.start = nil; needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        press(event)
        guard let selected, clips[selected].track == 2 else { return }
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: Date().addingTimeInterval(5), inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { return release(next) }
            follow(next)
        }
        Journal.write("lost mouse up", ["clip": clips[selected].name])
        start = nil
    }
    override func mouseDragged(with event: NSEvent) { follow(event) }
    override func mouseUp(with event: NSEvent) { release(event) }
    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        Journal.write("right click", ["clip": clips.last { rect($0).contains(point) }?.name ?? "", "modifiers": names(event.modifierFlags)])
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .layoutArea }
    override func accessibilityLabel() -> String? { "Timeline" }
    override func accessibilityChildren() -> [Any]? {
        clips.map { clip in
            let element = elements[clip.name] ?? ClipElement(self, clip.name)
            elements[clip.name] = element
            return element
        }
    }
}

/// Starts a real drag and drop session, which the window server runs with the real cursor.
final class Source: NSView, NSDraggingSource {
    private let kind: String
    init(_ kind: String) { self.kind = kind; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Drag source \(kind)") }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirty: NSRect) {
        NSColor.systemOrange.setFill(); bounds.fill()
        ("drag \(kind)" as NSString).draw(at: CGPoint(x: 8, y: 12), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { clicksReachInactiveWindow }
    override func mouseDown(with event: NSEvent) { Journal.write("source down", ["kind": kind]) }
    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: "\(kind) from \(fixtureName)" as NSString)
        item.setDraggingFrame(bounds, contents: NSImage(systemSymbolName: "film", accessibilityDescription: nil))
        Journal.write("session started", ["kind": kind])
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // When tests drive this app, the real cursor is wherever the user left it. A drop there must never reach another app.
        context == .withinApplication || !SelfDrive.isOn ? .copy : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) { Journal.write("source ended", ["dropped": operation != []]) }
}

final class Destination: NSView {
    private var text = "drop here"
    override init(frame: NSRect) {
        super.init(frame: frame); registerForDraggedTypes([.string, .fileURL])
        setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Drop area")
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirty: NSRect) {
        NSColor.systemPurple.setFill(); bounds.fill()
        (text as NSString).draw(at: CGPoint(x: 8, y: 12), withAttributes: [.foregroundColor: NSColor.white])
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.path)
        text = files.first.map { ($0 as NSString).lastPathComponent } ?? sender.draggingPasteboard.string(forType: .string) ?? "?"
        Journal.write("dropped", ["text": text, "files": files, "modifiers": names(NSEvent.modifierFlags)])
        needsDisplay = true
        return true
    }
}

final class Rows: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        for row in Int(dirty.minY / 24)...Int(dirty.maxY / 24) { ("Row \(row)" as NSString).draw(at: CGPoint(x: 8, y: CGFloat(row) * 24 + 4), withAttributes: [.foregroundColor: NSColor.labelColor]) }
    }
}

final class Delegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTextViewDelegate {
    private var driver: SelfDrive?
    private var window: NSWindow!, title: NSTextField!, artist: NSTextField!, secret: NSSecureTextField!, notes: NSTextView!, presses = 0
    private let counter = NSTextField(labelWithString: "0 presses")

    func applicationDidFinishLaunching(_ note: Notification) {
        let origin = (option("origin") ?? "60,60").split(separator: ",").compactMap { Double($0) }
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 470), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Fixture \(fixtureName)"; window.isReleasedWhenClosed = false
        window.setFrameTopLeftPoint(CGPoint(x: origin[0], y: NSScreen.screens[0].frame.height - origin[1]))
        let content = window.contentView!
        func place(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            view.frame = CGRect(x: x, y: 470 - y - height, width: width, height: height); view.autoresizingMask = [.maxXMargin, .minYMargin]; content.addSubview(view)
        }
        place(Timeline(), 10, 10, 540, 132)
        place(NSButton(title: "Add Marker", target: self, action: #selector(pressed)), 10, 152, 110, 28)
        place(NSButton(checkboxWithTitle: "Snapping", target: self, action: #selector(toggled)), 130, 152, 100, 28)
        place(counter, 240, 156, 140, 20)
        title = NSTextField(string: ""); title.placeholderString = "Title"; title.delegate = self; title.setAccessibilityLabel("Title"); place(title, 10, 190, 200, 24)
        artist = NSTextField(string: ""); artist.placeholderString = "Artist"; artist.delegate = self; artist.setAccessibilityLabel("Artist"); place(artist, 220, 190, 200, 24)
        secret = NSSecureTextField(string: ""); secret.delegate = self; secret.setAccessibilityLabel("Password"); place(secret, 430, 190, 120, 24)
        let textScroll = NSTextView.scrollableTextView(); notes = textScroll.documentView as? NSTextView; notes.delegate = self; notes.setAccessibilityLabel("Notes")
        notes.isAutomaticSpellingCorrectionEnabled = false; notes.isAutomaticTextReplacementEnabled = false; place(textScroll, 10, 224, 260, 120)
        let scroll = NSScrollView(); let rows = Rows(frame: CGRect(x: 0, y: 0, width: 240, height: 4800))
        scroll.documentView = rows; scroll.hasVerticalScroller = true; place(scroll, 290, 224, 260, 120)
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { _ in Journal.write("scrolled", ["y": scroll.contentView.bounds.minY]) }
        place(Source("text"), 10, 360, 120, 44); place(Destination(), 150, 360, 260, 44)

        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .keyDown, .scrollWheel]) { event in
            var facts: [String: Any] = ["type": event.type.rawValue, "window": event.windowNumber, "x": event.locationInWindow.x, "y": event.locationInWindow.y, "modifiers": names(event.modifierFlags)]
            if event.type == .keyDown { facts["characters"] = event.characters ?? ""; facts["code"] = event.keyCode }
            Journal.write("raw", facts)
            return event
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { Journal.write($0.name == NSApplication.didBecomeActiveNotification ? "activated" : "deactivated") }
        }
        window.orderFront(nil)
        if let path = option("self-drive") { driver = SelfDrive(window, socket: path) }
        Journal.write("ready", ["pid": getpid(), "window": window.windowNumber])
    }

    @objc func pressed() { presses += 1; counter.stringValue = "\(presses) presses"; Journal.write("button", ["count": presses, "modifiers": names(NSApp.currentEvent?.modifierFlags ?? [])]) }
    @objc func toggled(_ sender: NSButton) { Journal.write("checkbox", ["on": sender.state == .on]) }
    @objc func duplicate(_ sender: NSMenuItem) { Journal.write("menu", ["item": sender.title]) }
    func controlTextDidChange(_ note: Notification) { report(note.object as? NSTextField) }
    func controlTextDidEndEditing(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        Journal.write("text committed", ["field": field.accessibilityLabel() ?? "", "text": field is NSSecureTextField ? "" : field.stringValue])
    }
    private func report(_ field: NSTextField?) { Journal.write("text", ["field": field?.accessibilityLabel() ?? "", "text": field is NSSecureTextField ? "secret changed" : field?.stringValue ?? ""]) }
    func textDidChange(_ note: Notification) { Journal.write("text", ["field": "Notes", "text": notes.string]) }
}

let delegate = Delegate(), app = NSApplication.shared
app.delegate = delegate
app.setActivationPolicy(.regular)
let bar = NSMenu()
func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let top = NSMenuItem(title: title, action: nil, keyEquivalent: ""), menu = NSMenu(title: title)
    items.forEach(menu.addItem); top.submenu = menu
    return top
}
func command(_ title: String, _ key: String = "") -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(Delegate.duplicate), keyEquivalent: key); item.target = delegate; return item
}
let disabled = NSMenuItem(title: "Unavailable", action: nil, keyEquivalent: "")
bar.addItem(menu("Fixture", [NSMenuItem(title: "Quit Fixture", action: #selector(NSApplication.terminate), keyEquivalent: "q")]))
bar.addItem(menu("Edit", [command("Duplicate Clip", "d"), menu("Trim", [command("Trim Start"), command("Trim End", "e")]), disabled,
                          NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")]))
app.mainMenu = bar
app.run()
