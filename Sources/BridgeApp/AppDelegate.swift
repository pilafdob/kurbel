import AppKit
import BridgeCore
import BridgeHost
import StudioKit
import SwiftUI

/// Owns the host and the windows. Only the very first launch opens one, and nothing is asked at launch.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    private(set) lazy var approval = ApprovalPanel(model: model)
    private(set) lazy var settings = SettingsWindow(model: model)
    private(set) lazy var status = StatusMenu(model: model) { [weak self] in self?.approval.focus() }
    private(set) var activity: NSWindow?
    private(set) var welcome: NSWindow?
    private lazy var border = ControlBorder(model: model)
    private var isServing = false

    init(store: PolicyStore = KeychainStore(service: Bundle.main.bundleIdentifier ?? Product.command)) {
        let gate = Gate(store: store)
        model = AppModel(host: AgentHost(gate: gate, background: { VideoTools.all + StudioTools.all }, screen: .live(gate)))
        super.init()
        model.showSettings = { [weak self] in self?.settings.show($0) }
        model.showActivity = { [weak self] in self?.showActivity() }
        model.showWelcome = { [weak self] in self?.showWelcome() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        OwnCopy.remember()
        Compressor.holderExecutable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(Product.command)")
        NSApp.mainMenu = makeMainMenu()
        _ = approval
        status.show()
        border.start()
        let monitor = DispatchQueue(label: "Kurbel render monitor", qos: .utility)
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let host = model.host
            monitor.async { host.checkRenders() }
            // macOS doesn't report permission changes, so look again while someone can see them.
            if NSApp.isActive { model.refresh() }
        }
        do {
            try BridgeSocket.listen(model.host.serve)
            isServing = true
            BridgeSocket.wasQuit = false
        } catch { Log.write("host: \(error)"); NSApp.terminate(nil) }
        model.refresh()
        Log.write("app started")
        lookForUpdates()
        receiveMovies()
        // An agent may have started the app; then someone has set it up already, and a window would only be in the way.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !UserDefaults.standard.bool(forKey: WelcomeView.seen), model.host.agents.isEmpty else { return }
            showWelcome()
        }
    }

    /// After the user quits, agents leave the app closed. Logging out, restarting the Mac and updates don't count:
    /// macOS gives a reason for the first two, and the updater and scripts/app.sh end the app with a signal, which doesn't come through here.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: FourCharCode(kAEQuitReason))?.enumCodeValue ?? 0
        if isServing, reason == 0 || reason == FourCharCode(kAEQuitAll) {
            BridgeSocket.wasQuit = true
            Log.write("app quit by the user")
        }
        return .terminateNow
    }

    func showWelcome() {
        UserDefaults.standard.set(true, forKey: WelcomeView.seen)
        let window = welcome ?? makeWelcome()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func makeWelcome(isInstalled: Bool = OwnCopy.isInstalled) -> NSWindow {
        let content = NSHostingController(rootView: WelcomeView(model: model, isInstalled: isInstalled) { [weak self] in self?.welcome?.close() })
        content.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: content)
        window.title = "Welcome to \(Product.name)"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        welcome = window
        return window
    }

    /// Final Cut Pro talks to a share destination in Apple events. See ShareDesk.
    private func receiveMovies() {
        for (kind, id) in [("core", "crel"), ("core", "getd"), ("aevt", "odoc")] {
            func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 + FourCharCode($1) } }
            NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(answer(_:reply:)), forEventClass: code(kind), andEventID: code(id))
        }
    }

    @objc private func answer(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard reply.descriptorType != FourCharCode(0x6E756C6C) else { _ = ShareDesk.shared.answer(event); return }
        if let answer = ShareDesk.shared.answer(event) { reply.setParam(answer, forKeyword: FourCharCode(0x2D2D2D2D)) } else {
            // errAENoSuchObject. What was asked goes to the log, because Apple's pages leave some of it open.
            reply.setParam(.init(int32: -1728), forKeyword: FourCharCode(0x6572726E))
            Log.write("share: no answer to \(event)")
        }
    }

    /// Says how the last update went, then looks for the next one now and every hour. The updater itself keeps to once a day.
    @MainActor private func lookForUpdates() {
        let updater = model.updater
        updater.isBusy = { [weak model] in model?.isWorking ?? false }
        if let done = updater.finishedUpdate() {
            if !done.worked {
                model.note(Problem(id: "update", title: "The update to \(done.version) didn't work", reason: "You still have version \(Server.version). Details are in update.log, next to the log.", fix: .dismiss))
            } else if OwnCopy.isFromDownload, !model.gate.policy.controlOn.isEmpty {
                model.note(Problem(id: "again", title: "Allow your apps again", reason: "To macOS, version \(done.version) is a new app, so it forgot which apps \(Product.name) may control. Background work isn't affected.", fix: .appSettings))
            }
        }
        Task { @MainActor [model] in
            await model.skill.look()
            if model.skill.isOld {
                model.note(Problem(id: "skill", title: "The skill in Claude Code is from an older version", reason: "Update it so that Claude knows this version's tools.", fix: .connect))
            }
        }
        // A little later: right after an update, the installer may still be checking this app.
        Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { _ in Task { await updater.cleanUp() } }
        for (delay, repeats) in [(20.0, false), (3600.0, true)] {
            Timer.scheduledTimer(withTimeInterval: delay, repeats: repeats) { _ in Task { await updater.checkIfDue() } }
        }
    }

    /// Opening the app again, for example from Finder, helps when the menu bar has no room for the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showActivity()
        return false
    }

    func showActivity() {
        let window = activity ?? makeActivity()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func makeActivity() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ActivityView(model: model)))
        window.title = "Activity"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 760, height: 520))
        window.center()
        window.setFrameAutosaveName("Activity")
        activity = window
        return window
    }

    /// Not visible for a menu bar app, but it gives our windows their usual shortcuts.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title), parent = NSMenuItem()
            items.forEach(menu.addItem)
            parent.submenu = menu
            main.addItem(parent)
        }
        func item(_ title: String, _ action: Selector, _ key: String, _ target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            return item
        }
        add(Product.name, [item("About \(Product.name)", #selector(StatusMenu.showAbout), "", status), .separator(),
                           item("Settings…", #selector(StatusMenu.showSettings), ",", status), .separator(),
                           item("Quit \(Product.name)", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [item("Copy", #selector(NSText.copy(_:)), "c"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Agents", [item("Answer Request…", #selector(StatusMenu.answerRequest), "r", status), item("Stop All Agents", #selector(StatusMenu.stopAll), ".", status)])
        add("Window", [item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
                       .separator(), item("Activity", #selector(StatusMenu.showActivity), "1", status)])
        return main
    }
}
