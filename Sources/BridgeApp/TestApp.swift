import BridgeCore
import BridgeHost
import ControlKit
import Foundation
import AppKit

/// For developers. Both commands know one app only, our own test app, and no tool or socket message leads here.
///     open -n ~/Applications/Kurbel.app --args --ask-for-test-app     macOS asks whether we may control it
///     open -n ~/Applications/Kurbel.app --args --serve-test-app       control tools for it, without the gate, for 30 minutes
///     KURBEL_SOCKET="$HOME/Library/Application Support/Kurbel/test.sock" .../Helpers/kurbel     connects to that
enum TestApp {
    private static let bundleID = "local.creator-bridge.fixture"

    /// Exercises the real menu and windows with a policy in memory: no agent socket, no keychain, no permission call.
    /// scripts/install_staged.py runs it before it replaces the installed app.
    static func checkMenu() -> Never {
        NSApplication.shared.setActivationPolicy(.accessory)
        func check(_ passed: Bool, _ what: String) {
            guard !passed else { return }
            print("FAIL \(what)")
            exit(1)
        }
        func wait(_ what: String, _ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !done(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            check(done(), what)
        }
        let delegate = AppDelegate(store: MemoryStore()), model = delegate.model, gate = model.gate
        let menu = NSMenu()
        func item(_ title: String) -> NSMenuItem? { delegate.status.menuNeedsUpdate(menu); return menu.item(withTitle: title) }
        func press(_ title: String) { _ = item(title); menu.performActionForItem(at: menu.indexOfItem(withTitle: title)) }

        check(item("Answer Request…")?.isEnabled == false, "nothing to answer at first")
        check(model.policy.controlOn.isEmpty, "no app chosen by default")
        model.setBackground(.logic, false)
        check(!gate.policy.allowsBackground(.logic), "turning an app off")

        try? gate.change { $0.controlOn = [CreatorApp.motion.rawValue] }
        _ = delegate.approval
        for escape in [true, false] {
            var refused = false
            let client = Client(name: "test", program: nil, app: nil, usesOurTool: false, origin: "check-\(escape)")
            Thread.detachNewThread {
                do { _ = try gate.start(session: "test", client: client, apps: ["Motion"], reason: "Check") } catch { refused = true }
            }
            wait("the question appears") { delegate.approval.panel?.isVisible == true }
            guard let panel = delegate.approval.panel else { exit(1) }
            check(!panel.isKeyWindow && !NSApp.isActive, "the question leaves the keyboard alone")
            check(panel.defaultButtonCell == nil, "no default button")
            check(item("Answer Request…")?.isEnabled == true, "the menu offers to answer")
            for code: UInt16 in [36, 49, 76] {
                let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                           characters: code == 49 ? " " : "\r", charactersIgnoringModifiers: code == 49 ? " " : "\r", isARepeat: false, keyCode: code)!
                panel.sendEvent(key)
                _ = panel.performKeyEquivalent(with: key)
            }
            check(gate.requests.count == 1 && gate.apps(for: "test").isEmpty, "Return and Space do nothing")
            if escape { panel.cancelOperation(nil) } else { press("Stop All Agents") }
            wait("the request is refused") { refused }
            wait("the question closes") { delegate.approval.panel == nil }
            check(gate.apps(for: "test").isEmpty, "nothing was allowed")
        }
        check(gate.isStopped && item("Resume Agents") != nil, "Stop All")
        for pane in SettingsPane.allCases { check(delegate.settings.make().contentViewController != nil, "Settings, \(pane.title)") }
        check(delegate.makeActivity().contentView != nil, "Activity")
        check(delegate.makeWelcome().contentView != nil && item("Welcome")?.isEnabled == true, "Welcome")
        print("PASS menu, defaults, question without focus or default button, Escape and Stop All, windows")
        exit(0)
    }

    static func ask() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            guard Access.isOffered, !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
                Log.write("access: start Creator Bridge Fixture before requesting access on macOS 27.3+")
                exit(1)
            }
            Access.request(bundleID)
            Log.write("access: submitted fixture request to macOS, prompt visibility unknown")
            let deadline = Date().addingTimeInterval(120)
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                let allowed = Access.isAllowed(bundleID)
                if allowed || Date() >= deadline {
                    Log.write("access: test app allowed: \(allowed)")
                    exit(allowed ? 0 : 1)
                }
            }
        }
        app.run()
        exit(1)
    }

    static func serve() -> Never {
        ControlTools.isAllowed = { $0 == bundleID }
        ControlTools.isAllowedForSession = { $1 == bundleID }
        setenv("KURBEL_SOCKET", (BridgeSocket.path as NSString).deletingLastPathComponent + "/test.sock", 1)
        do {
            try BridgeSocket.listen { handle, _ in
                let server = Server(tools: { ControlTools.coordination + ControlTools.all }, write: { try? handle.write(contentsOf: $0) })
                forEachLine(in: handle, server.receive)
                ControlTools.end(session: server.session)
                server.waitForCalls()
            }
        } catch { Log.write("test host: \(error)"); exit(1) }
        Log.write("test host: serving the test app for 30 minutes")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1800) { exit(0) }
        // Let AppKit process changes to the running application list during a test.
        if CommandLine.arguments.contains("--until-socket-removed") {
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                if !FileManager.default.fileExists(atPath: BridgeSocket.path) { exit(0) }
            }
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
        exit(0)
    }
}
