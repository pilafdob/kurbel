import AppKit
import BridgeCore
import SwiftUI

enum SettingsPane: String, CaseIterable {
    case general, apps, agents, connect

    var title: String {
        switch self {
        case .general: "General"
        case .apps: "Apps"
        case .agents: "Agents"
        case .connect: "Connect"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .apps: "square.grid.2x2"
        case .agents: "person.crop.circle.badge.checkmark"
        case .connect: "cable.connector"
        }
    }
}

/// A standard settings window: panes in the toolbar, the title follows the pane, and it opens where it was left.
final class SettingsWindow: NSObject {
    private static let lastPane = "settingsPane"
    private let model: AppModel
    private(set) var window: NSWindow?
    private var tabs: Tabs?

    init(model: AppModel) { self.model = model }

    func show(_ pane: SettingsPane?) {
        let window = window ?? make()
        let wanted = pane?.rawValue ?? UserDefaults.standard.string(forKey: Self.lastPane)
        tabs?.selectedTabViewItemIndex = SettingsPane.allCases.firstIndex { $0.rawValue == wanted } ?? 0
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func make() -> NSWindow {
        let tabs = Tabs()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            let content = NSHostingController(rootView: SettingsPaneView(pane: pane, model: model))
            content.sizingOptions = .preferredContentSize
            content.title = pane.title
            let item = NSTabViewItem(viewController: content)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isEnabled = false }
        window.center()
        window.setFrameAutosaveName("Settings")
        self.tabs = tabs; self.window = window
        return window
    }

    private final class Tabs: NSTabViewController {
        override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
            super.tabView(tabView, didSelect: item)
            view.window?.title = item?.label ?? ""
            if let index = item.map(tabView.indexOfTabViewItem), SettingsPane.allCases.indices.contains(index) {
                UserDefaults.standard.set(SettingsPane.allCases[index].rawValue, forKey: SettingsWindow.lastPane)
            }
        }
        override func viewWillAppear() {
            super.viewWillAppear()
            view.window?.title = tabViewItems[selectedTabViewItemIndex].label
        }
    }
}

struct SettingsPaneView: View {
    let pane: SettingsPane
    let model: AppModel

    var body: some View {
        switch pane {
        case .general: GeneralPane(model: model)
        case .apps: AppsPane(model: model)
        case .agents: AgentsPane(model: model)
        case .connect: ConnectPane(model: model)
        }
    }
}
