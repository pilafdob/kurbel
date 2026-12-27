import AppKit
import BridgeCore

/// Exports a project with Final Cut Pro's own File > Share. Kurbel is the receiving app, so Final Cut Pro asks it for the
/// place (ShareDesk) and shows no save panel, which nobody but a person could use.
///
/// Things are found by what they are and where they stand, not by their English names, except the entry Kurbel added itself.
struct FinalCutShare {
    static let bundleID = CreatorApp.finalCut.url.flatMap { Bundle(url: $0)?.bundleIdentifier } ?? CreatorApp.finalCut.rawValue
    /// Asked before every step. Throws when the user stopped or ended this.
    let check: () throws -> Void

    /// What to export and where, checked before anything is touched.
    struct Order {
        let library: URL, project: String, output: URL

        init(_ args: Arguments) throws {
            library = try Paths.existing(try args.string("library"))
            guard library.pathExtension == "fcpbundle" else { throw BridgeError("'library' must be a .fcpbundle.") }
            project = try args.string("project")
            output = try Paths.newFile(try args.string("output"), extensions: ["mov"])
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: output.deletingLastPathComponent().path, isDirectory: &isFolder), isFolder.boolValue else {
                throw BridgeError("The folder \(output.deletingLastPathComponent().path) does not exist.")
            }
        }
        var folder: URL { output.deletingLastPathComponent() }
        var base: String { output.deletingPathExtension().lastPathComponent }
    }

    // MARK: Small steps

    private func until<T>(_ what: String, seconds: Double = 10, _ read: () -> T?) throws -> T {
        let end = Date().addingTimeInterval(seconds)
        while true {
            try check()
            if let found = read() { return found }
            guard Date() < end else { throw BridgeError("Final Cut Pro did not \(what) within \(Int(seconds)) s. Nothing was exported. Look at its window with screen_look; it may be showing a question.") }
            usleep(200_000)
        }
    }

    private func press(_ element: Element, _ what: String) throws {
        try check()
        let error = element.perform("AXPress")
        guard error == .success || error == .cannotComplete else { throw BridgeError("Final Cut Pro would not \(what) (accessibility error \(error.rawValue)).") }
    }

    /// Everything of one kind, in the order of the window.
    private func all(_ role: String, in element: Element) -> [Element] {
        var found: [Element] = []
        _ = element.walk(seconds: 5, limit: 20_000, inside: .infinite) { part, facts, depth in
            if depth > 0, facts.role == role { found.append(part) }
            return true
        }
        return found
    }

    private func bringForward() throws {
        // Final Cut Pro turns its Share menu off while another app is in front.
        let result = try Command.run("/usr/bin/open", ["-a", try CreatorApp.finalCut.require().path], timeout: 20)
        guard result.status == 0 else { throw BridgeError("Final Cut Pro could not be brought to the front: \(result.usefulStderr)") }
        _ = try until("come to the front") { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleID ? true : nil }
    }

    private var running: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first }

    // MARK: The whole way

    func run(_ order: Order) throws {
        let before = NSWorkspace.shared.frontmostApplication
        defer { if let before, before.bundleIdentifier != Self.bundleID { before.activate() } }
        guard let process = running else { throw BridgeError("Final Cut Pro is not open. Open the library first, for example with fcp_import and open_in_app.") }
        let app = Element.app(process.processIdentifier)
        guard app.read("AXRole").error != .apiDisabled else { throw Access.missing(App(pid: process.processIdentifier, bundleID: Self.bundleID, name: "Final Cut Pro")) }
        try bringForward()
        try open(order, in: app)

        let known = Set(app.elements("AXWindows"))
        try ShareDesk.shared.expect(folder: order.folder, base: order.base, seconds: 60)
        do {
            let window = try exportWindow(in: app, known: known)
            do { try fill(window, for: order) } catch {
                window.element("AXCancelButton").map { _ = $0.perform("AXPress") }
                throw error
            }
        } catch {
            ShareDesk.shared.cancelExpected()
            throw error
        }
    }

    /// Final Cut Pro forgets the command when it is still opening the project, or when the user clicks into another app meanwhile.
    private func exportWindow(in app: Element, known: Set<Element>) throws -> Element {
        func new() -> Element? { app.elements("AXWindows").first { !known.contains($0) && $0.string("AXTitle") == ShareDestination.name } }
        for attempt in 1...3 {
            if attempt > 1 { try bringForward(); if let late = new() { return late } }
            try press(try destination(in: app), "open its export window")
            let end = Date().addingTimeInterval(5)
            while Date() < end { try check(); if let window = new() { return window }; usleep(200_000) }
            Log.write("share: no export window after try \(attempt), in front: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")")
        }
        throw BridgeError("Final Cut Pro did not open its export window after three tries, so nothing was exported. Look at it with screen_look; it may be showing a question.")
    }

    /// Selects the library by its path, then opens the one project in it with this name.
    private func open(_ order: Order, in app: Element) throws {
        let path = order.library.standardizedFileURL.resolvingSymlinksInPath().path
        // Rows of libraries carry their path in the help text. AXRows also holds those scrolled out of view.
        func row(_ window: Element) -> Element? {
            all("AXOutline", in: window).flatMap { $0.elements("AXRows") }.first { row in row.facts.map { row.name($0).hasSuffix(path) } ?? false }
        }
        func find() -> (window: Element, row: Element)? {
            for window in app.elements("AXWindows") { if let row = row(window) { return (window, row) } }
            return nil
        }
        if find() == nil {
            _ = try Command.run("/usr/bin/open", ["-a", try CreatorApp.finalCut.require().path, order.library.path], timeout: 20)
        }
        let (window, library) = try until("show the library \(order.library.lastPathComponent)", seconds: 20, find)
        try check()
        guard library.select() else { throw BridgeError("The library could not be selected in Final Cut Pro.") }

        // Projects and clips are groups with a picture and a name field, side by side in the browser.
        func projects() -> [Element] { all("AXGroup", in: window).filter { group in group.actions.contains("AXPress") && group.facts.map { group.name($0) } == order.project } }
        let found = try until("list a project called \(order.project)") { () -> [Element]? in let list = projects(); return list.isEmpty ? nil : list }
        guard found.count == 1 else { throw BridgeError("\(found.count) items in this library are called \(order.project). Rename one, so that the right one is exported.") }
        try press(found[0], "open the project")
        usleep(700_000)
    }

    /// Kurbel's own entry in the Share menu. Added when it is missing.
    private func destination(in app: Element) throws -> Element {
        func entry() -> Element? {
            guard let bar = app.element("AXMenuBar") else { return nil }
            func below(_ element: Element) -> [Element] { element.elements("AXChildren").flatMap { $0.string("AXRole") == "AXMenu" ? $0.elements("AXChildren") : [$0] } }
            // Not in the Apple menu: its recent items may hold a file of the same name.
            return below(bar).dropFirst().lazy.flatMap(below).flatMap(below).first { [ShareDestination.name, ShareDestination.name + "…", ShareDestination.name + "..."].contains($0.string("AXTitle") ?? "") }
        }
        if entry() == nil {
            let file = try ShareDestination.write(receiver: Bundle.main.bundleURL)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            _ = try Command.run("/usr/bin/open", ["-a", try CreatorApp.finalCut.require().path, file.path], timeout: 20)
            _ = try until("add Kurbel to its Share menu", entry)
        }
        return try until("turn on its Share menu", seconds: 30) { entry().flatMap { $0.read("AXEnabled").value as? Bool == false ? nil : $0 } }
    }

    private func fill(_ window: Element, for order: Order) throws {
        let title = try until("show what it exports") { all("AXTextField", in: window).first?.string("AXValue") }
        guard title == order.project else { throw BridgeError("Final Cut Pro was about to export \"\(title)\" and not \"\(order.project)\", so it was cancelled.") }

        // Info, Settings, Roles.
        let tabs = all("AXRadioButton", in: window)
        guard tabs.count >= 2 else { throw BridgeError("Final Cut Pro's export window looks different from version 13.0.1, so nothing was exported.") }
        try press(tabs[1], "show the settings")
        // The last menu says what happens to the finished file. Final Cut Pro asks Kurbel for the place only once it was chosen here.
        let action = try until("show the settings") { () -> Element? in let menus = all("AXPopUpButton", in: window); return menus.count >= 2 ? menus.last : nil }
        let own = FileManager.default.displayName(atPath: Bundle.main.bundlePath).replacingOccurrences(of: ".app", with: "")
        try press(action, "open the list of apps")
        let choice = try until("offer Kurbel as the receiving app") { all("AXMenuItem", in: action).first { $0.string("AXTitle") == own } }
        try press(choice, "choose Kurbel")
        _ = try until("choose Kurbel") { all("AXMenu", in: action).isEmpty && action.string("AXValue") == own ? true : nil }
        usleep(400_000)

        guard all("AXStaticText", in: window).contains(where: { $0.string("AXValue") == ".mov" }) else {
            throw BridgeError("The destination \"\(ShareDestination.name)\" is no longer set to a QuickTime movie, so it was cancelled. The user can delete it in Final Cut Pro > Settings > Destinations, and Kurbel adds a fresh one.")
        }
        guard let next = window.element("AXDefaultButton") else { throw BridgeError("Final Cut Pro's export window has no button to go on.") }
        try press(next, "start the export")

        let end = Date().addingTimeInterval(20)
        while ShareDesk.shared.announced(base: order.base, folder: order.folder, within: 0.3) == nil {
            try check()
            guard Date() < end else { throw BridgeError("Final Cut Pro did not ask Kurbel where the movie goes. If macOS is asking whether Final Cut Pro may control Kurbel, the user has to allow that once; then try again.") }
        }
    }
}

