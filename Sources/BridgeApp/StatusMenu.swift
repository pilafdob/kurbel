import AppKit
import BridgeCore
import BridgeHost
import Combine

/// The menu bar item. Its menu says who is working on what; choices live in the windows.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let answer: () -> Void
    private var item: NSStatusItem?
    private var step = 0
    private var turning: Timer?
    private var watching: AnyCancellable?

    /// `answer` brings the open question to the front.
    init(model: AppModel, answer: @escaping () -> Void) {
        self.model = model; self.answer = answer
    }

    func show() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
        watching = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(update), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        update()
    }

    // MARK: Icon

    private var state: CrankIcon.State {
        if model.isStopped { return .stopped }
        if !model.requests.isEmpty { return .asking }
        if model.agents.contains(where: { !$0.control.isEmpty }) { return .controlling }
        return model.isWorking ? .working : .idle
    }

    @objc private func update() {
        let turns = model.isWorking && !model.isStopped && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if turns, turning == nil {
            // One turn in four seconds: slow enough to ignore, clear when you look.
            turning = Timer.scheduledTimer(withTimeInterval: 4 / Double(CrankIcon.steps), repeats: true) { [weak self] _ in self?.step += 1; self?.draw() }
            turning?.tolerance = 0.1
        } else if !turns {
            turning?.invalidate(); turning = nil; step = 0
        }
        draw()
    }

    private func draw() {
        // Without motion, a working crank stands still with its handle down.
        let shown = model.isWorking && turning == nil && !model.isStopped ? CrankIcon.steps / 2 : step % CrankIcon.steps
        item?.button?.image = CrankIcon.menuBar(state, step: shown)
        item?.button?.setAccessibilityLabel("\(Product.name), \(summary)")
        item?.button?.toolTip = summary
    }

    private var summary: String {
        if model.isStopped { return "All Agents Stopped" }
        guard !model.agents.isEmpty else { return "No Agents Connected" }
        let working = Set(model.work.filter { $0.ended == nil }.map(\.session)).count
        return "\(model.agents.count) \(model.agents.count == 1 ? "Agent" : "Agents")" + (working > 0 ? ", \(working) Working" : "")
            + (model.requests.isEmpty ? "" : ", Waiting for Your Answer")
    }

    // MARK: Menu

    /// The commands keep their places and are disabled when there is nothing to do.
    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refresh()
        fill(menu)
    }

    func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: summary))
        for agent in model.agents.prefix(10) { menu.addItem(agentItem(agent)) }
        if model.agents.count > 10 { menu.addItem(command("\(model.agents.count - 10) More in Activity", #selector(showActivity))) }

        menu.addItem(.separator())
        let waiting = model.requests.count
        menu.addItem(command(waiting > 1 ? "Answer \(waiting) Requests…" : "Answer Request…", #selector(answerRequest), "r", enabled: waiting > 0))
        menu.addItem(model.isStopped ? command("Resume Agents", #selector(resume), ".") : command("Stop All Agents", #selector(stopAll), "."))

        menu.addItem(.separator())
        let activity = command("Activity", #selector(showActivity), "1")
        if !model.problems.isEmpty { activity.badge = NSMenuItemBadge(string: "\(model.problems.count) need\(model.problems.count == 1 ? "s" : "") attention") }
        menu.addItem(activity)
        if let release = MainActor.assumeIsolated({ model.updater.release }) { menu.addItem(command("Update to \(Product.name) \(release.version)…", #selector(showUpdate))) }
        menu.addItem(command("Settings…", #selector(showSettings), ","))
        menu.addItem(.separator())
        menu.addItem(command("Welcome", #selector(showWelcome)))
        menu.addItem(command("About \(Product.name)", #selector(showAbout)))
        menu.addItem(command("Quit \(Product.name)", #selector(quit), "q"))
    }

    private func agentItem(_ agent: Agent) -> NSMenuItem {
        let work = model.currentWork(agent.id)
        let item = NSMenuItem(title: agent.title, action: nil, keyEquivalent: "")
        item.subtitle = (work?.title ?? "Idle") + (agent.control.isEmpty ? "" : ", controls \(agent.control.titles)")
        item.image = Self.dot(filled: work != nil)
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        submenu.addItem(.sectionHeader(title: "In \(agent.client.displayName)"))
        submenu.addItem(command("End Screen Control", #selector(endControl), enabled: !agent.control.isEmpty, about: agent.id))
        submenu.addItem(command("Disconnect", #selector(disconnect), about: agent.id))
        item.submenu = submenu
        return item
    }

    /// Filled in our colour while working, an outline otherwise.
    private static func dot(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            if filled { Style.workingNS.setFill(); circle.fill() } else { NSColor.secondaryLabelColor.setStroke(); circle.lineWidth = 1.2; circle.stroke() }
            return true
        }
        image.accessibilityDescription = filled ? "Working" : "Idle"
        return image
    }

    private func command(_ title: String, _ action: Selector, _ key: String = "", enabled: Bool = true, about: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self; item.isEnabled = enabled; item.representedObject = about
        return item
    }

    @objc func answerRequest() { answer() }
    @objc func stopAll() { model.stopAll() }
    @objc func resume() { model.resume() }
    @objc func showActivity() { model.showActivity() }
    @objc func showSettings() { model.showSettings(nil) }
    @objc private func showUpdate() { model.showSettings(.general) }
    @objc private func showWelcome() { model.showWelcome() }
    @objc func showAbout() { NSApp.activate(); NSApp.orderFrontStandardAboutPanel(nil) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func endControl(_ item: NSMenuItem) { (item.representedObject as? String).map(model.endControl) }
    @objc private func disconnect(_ item: NSMenuItem) { (item.representedObject as? String).map(model.disconnect) }
}
