import AppKit
import BridgeCore
import BridgeHost
import ControlKit
import ServiceManagement

/// Something that needs the user, shown in the Activity window instead of in an alert.
struct Problem: Identifiable, Equatable {
    enum Fix { case dismiss, appSettings, connect }
    let id: String
    let title: String
    let reason: String
    let fix: Fix
}

/// What the windows and the menu show: a snapshot of the host, taken on the main thread after every change.
final class AppModel: ObservableObject {
    let host: AgentHost
    var gate: Gate { host.gate }

    @Published var agents: [Agent] = []
    @Published var work: [Work] = []
    @Published var requests: [Gate.Request] = []
    @Published var policy = Policy()
    @Published var isStopped = false
    @Published var problems: [Problem] = []
    /// Chosen apps that macOS lets us operate.
    @Published var allowedByMacOS: Set<CreatorApp> = []
    @Published var canSeeScreen = false
    @Published var opensAtLogin = false
    @Published var loginNeedsApproval = false

    /// Set by the app delegate.
    var showSettings: (SettingsPane?) -> Void = { _ in }
    var showActivity: () -> Void = {}
    var showWelcome: () -> Void = {}
    /// The time the strip shows and the time that turns the crank. Only DemoVideo changes it.
    var clock: (Date) -> (now: Date, turning: Date) = { ($0, $0) }

    let updater = MainActor.assumeIsolated { Updater() }
    var skill = MainActor.assumeIsolated { ClaudeSkill() }

    private var refreshing = false
    private var noted: [Problem] = []
    private var dismissed: Set<String> = []

    init(host: AgentHost) {
        self.host = host
        host.onChange = { [weak self] in DispatchQueue.main.async { self?.refreshSoon() } }
        gate.onExpired = { [weak self] request in
            DispatchQueue.main.async {
                self?.note(Problem(id: request.id.uuidString, title: "\(request.client.displayName) asked to control \(request.apps.titles)",
                                   reason: "Nobody answered within 50 seconds, so it was denied. The agent can ask again.", fix: .dismiss))
            }
        }
    }

    var isWorking: Bool { work.contains { $0.ended == nil } }
    func currentWork(_ session: String) -> Work? { work.last { $0.session == session && $0.ended == nil } }

    // MARK: Updating

    /// Many agents can cause many changes at once. This takes one snapshot for all of them.
    private func refreshSoon() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in refreshing = false; refresh() }
    }

    func refresh() {
        agents = host.agents
        work = host.work
        requests = gate.requests
        policy = gate.policy
        isStopped = gate.isStopped
        allowedByMacOS = Set(CreatorApp.allCases.filter { policy.allowsControl($0) && Access.isAllowed($0.bundleID) })
        canSeeScreen = CGPreflightScreenCaptureAccess()
        let login = SMAppService.mainApp.status
        opensAtLogin = login == .enabled || login == .requiresApproval
        loginNeedsApproval = login == .requiresApproval
        problems = findProblems()
    }

    private func findProblems() -> [Problem] {
        var found = noted
        if gate.loadFailed {
            found.append(Problem(id: "load", title: "Your settings couldn't be read",
                                 reason: "The keychain is locked, or another program changed them. \(Product.name) uses its defaults: background work on, screen control off.", fix: .appSettings))
        }
        if gate.saveFailed {
            found.append(Problem(id: "save", title: "Your last change isn't saved",
                                 reason: "The keychain refused it. The change holds until \(Product.name) quits.", fix: .dismiss))
        }
        let controlling = agents.filter { !$0.control.isEmpty }
        let missing = controlling.reduce(into: Set<CreatorApp>()) { $0.formUnion($1.control) }.subtracting(allowedByMacOS)
        if !missing.isEmpty {
            found.append(Problem(id: "macos-\(missing.titles)", title: "macOS may not let \(Product.name) control \(missing.titles)",
                                 reason: "An agent has your approval, but macOS hasn't allowed it yet, or asks each time because of Ask First.", fix: .appSettings))
        }
        found += work.filter { $0.tool == "render" }.compactMap { render in
            render.failure.map { Problem(id: render.id.uuidString, title: "A render by \(render.agent) failed", reason: $0, fix: .dismiss) }
        }
        return found.filter { !dismissed.contains($0.id) }
    }

    func note(_ problem: Problem) { noted = Array((noted + [problem]).suffix(20)); refresh() }

    func dismiss(_ problem: Problem) {
        noted.removeAll { $0.id == problem.id }
        dismissed.insert(problem.id)
        refresh()
    }

    // MARK: Actions

    func stopAll() { host.stopAll(); refresh() }
    func resume() { Person.confirm("let agents work again") { [self] in host.resume(); refresh() } }

    func answer(_ request: Gate.Request, _ answer: Gate.Answer) {
        guard answer != .deny else { gate.answer(request.id, .deny); return refresh() }
        Person.confirm("let \(request.client.displayName) control \(request.apps.titles)") { [self] in
            gate.answer(request.id, answer)
            refresh()
        }
    }

    func endControl(_ session: String) { host.endControl(session); refresh() }
    func disconnect(_ session: String) { host.disconnect(session) }

    func setBackground(_ app: CreatorApp, _ on: Bool) {
        guard on else { return change { $0.backgroundOff.insert(app.rawValue) } }
        Person.confirm("let agents work in \(app.title)") { [self] in change { $0.backgroundOff.remove(app.rawValue) } }
    }

    func removeControl(_ app: CreatorApp) { change { $0.controlOn.remove(app.rawValue) } }

    /// macOS explains its own question. Only the first app needs our help, see `allowInMacOS`.
    func chooseForControl(_ app: CreatorApp) {
        Person.confirm("let agents ask to control \(app.title)") { [self] in
            change { $0.controlOn.insert(app.rawValue) }
            if !Access.isAllowed(app.bundleID) { allowInMacOS(app) }
        }
    }

    /// The first app has to be chosen in System Settings, because macOS doesn't ask by itself. After that it asks for each one.
    func allowInMacOS(_ app: CreatorApp) {
        guard !Access.isListed else { return Access.request(app.bundleID) }
        let alert = NSAlert()
        alert.messageText = "Choose \(app.title) in System Settings"
        alert.informativeText = """
            macOS wants you to do this by hand. The page is called System & App Protection Override, but \(Product.name) doesn't need that override.

            1. Click + and choose \(Product.name).
            2. Click Choose Apps. Don't click Override System Protections.
            3. Choose \(app.title). Set it to Always if macOS shouldn't ask each time. Every new agent still has to ask you here.
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        let open: (NSApplication.ModalResponse) -> Void = { [self] in
            if $0 == .alertFirstButtonReturn { self.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") }
        }
        if let window = NSApp.keyWindow, window.attachedSheet == nil { alert.beginSheetModal(for: window, completionHandler: open) } else { open(alert.runModal()) }
    }

    func revoke(_ approval: Policy.Approval) { change { $0.approvals.removeAll { $0.id == approval.id } } }

    /// macOS shows its own question the first time. After that, only System Settings can change the answer.
    func requestScreenRecording() {
        let asked = UserDefaults.standard.bool(forKey: "askedForScreenRecording")
        UserDefaults.standard.set(true, forKey: "askedForScreenRecording")
        if asked { open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") } else { CGRequestScreenCaptureAccess() }
    }

    func openAutomationSettings() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") }
    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    func setOpensAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            note(Problem(id: UUID().uuidString, title: "Open at Login couldn't be changed", reason: error.localizedDescription, fix: .dismiss))
        }
        refresh()
    }

    func showLog() { NSWorkspace.shared.activateFileViewerSelecting([Log.url]) }

    /// Facts for a bug report. No file names, reasons or tool arguments.
    var diagnostics: String {
        let apps = CreatorApp.allCases.map { app in
            "\(app.title): \(app.version ?? "not installed"), background \(policy.allowsBackground(app) ? "on" : "off"), screen control \(policy.allowsControl(app) ? "chosen" : "not chosen")\(allowedByMacOS.contains(app) ? ", allowed by macOS" : "")"
        }
        return (["\(Product.name) \(Server.version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
                 "Agents: \(agents.count). Calls: \(work.count), \(work.filter { $0.failure != nil }.count) failed\(isStopped ? ". Stopped" : "")",
                 "Screen Recording: \(canSeeScreen ? "allowed" : "not allowed")"] + apps).joined(separator: "\n")
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func change(_ edit: (inout Policy) -> Void) {
        // A failed save shows up under Needs Attention.
        dismissed.remove("save")
        do { try gate.change(edit) } catch { Log.write("policy: \(error)") }
        refresh()
    }

    private func open(_ address: String) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } }
}
