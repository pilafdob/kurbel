import AppKit
import BridgeCore
import BridgeHost
import Combine
import SwiftUI

/// Asks the user about screen control. The question can come while they type in another app, so the window never takes the
/// keyboard by itself, no button is the default, and nothing can be pressed in the first second.
final class ApprovalPanel: NSObject, NSWindowDelegate {
    private final class Panel: NSPanel {
        var deny: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { deny() }
    }

    /// Takes the first click although the app isn't active, since the window never activates it.
    private final class Content: NSHostingView<ApprovalView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    /// Turns true after a moment, so a click meant for another window can't answer.
    final class Readiness: ObservableObject {
        @Published var isReady = false
        init(after seconds: Double) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.isReady = true }
        }
    }

    private let model: AppModel
    private(set) var panel: NSPanel?
    private var shown: UUID?
    private var watching: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        super.init()
        watching = model.$requests.receive(on: DispatchQueue.main).sink { [weak self] in self?.show($0.first) }
    }

    /// Gives the open question the keyboard. Only called when the user asks for it.
    func focus() {
        guard let panel else { return }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        // Nothing is focused, so Space does nothing until the user moves to a button with Tab.
        panel.makeFirstResponder(nil)
    }

    private func show(_ request: Gate.Request?) {
        guard request?.id != shown else { return }
        panel?.orderOut(nil)
        panel = nil
        shown = request?.id
        guard let request else { return }

        let panel = makePanel(request)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - panel.frame.width - 16, y: screen.maxY - panel.frame.height - 12))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "\(request.client.displayName) asks to control \(request.apps.titles). Choose Answer Request in the \(Product.name) menu.",
            .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func makePanel(_ request: Gate.Request, delay: Double = 1) -> NSPanel {
        let panel = Panel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "\(Product.name) Request"
        panel.isReleasedWhenClosed = false
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { panel.standardWindowButton(button)?.isHidden = true }
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.deny = { [model] in model.answer(request, .deny) }
        panel.delegate = self
        let content = Content(rootView: ApprovalView(request: request, readiness: Readiness(after: delay)) { [model] in model.answer(request, $0) })
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        return panel
    }

    /// Closing the window is an answer too.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        (sender as? Panel)?.deny()
        return false
    }
}
