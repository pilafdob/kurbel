import AppKit
import BridgeCore
import BridgeHost
import ControlKit
import SwiftUI

/// Which apps agents may work in: in the background, and optionally in the app's own windows.
struct AppsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(CreatorApp.allCases, id: \.self) { app in AppRow(app: app, model: model) }
            } header: {
                HStack {
                    Text("App")
                    Spacer()
                    Text("Background").frame(width: AppRow.column)
                    Text("Screen Control").frame(width: AppRow.column)
                }
            } footer: {
                Text(Access.isOffered
                     ? "In the background, agents work with files and with each app's own scripting. That is enough for most jobs. Screen control is extra: agents may ask you to let them click and type in the app's windows."
                     : "In the background, agents work with files and with each app's own scripting. Screen control needs macOS 27.3 or later.")
                    .footnote()
            }
            Section {
                LabeledContent {
                    Button("Automation Settings…", action: model.openAutomationSettings)
                } label: {
                    Text("Scripting")
                    Text("macOS asks once for each app.").foregroundStyle(Style.secondaryText)
                }
                if !model.policy.controlOn.isEmpty {
                    LabeledContent {
                        if model.canSeeScreen { Text("Allowed").foregroundStyle(Style.secondaryText) } else { Button("Allow Screen Recording…", action: model.requestScreenRecording) }
                    } label: {
                        Text("Screen Recording")
                        Text("Lets agents with screen control see the windows they work in.").foregroundStyle(Style.secondaryText)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 540)
    }
}

struct AppRow: View {
    static let column: CGFloat = 96
    let app: CreatorApp
    @ObservedObject var model: AppModel

    private var chosen: Bool { model.policy.allowsControl(app) }

    var body: some View {
        HStack {
            if let url = app.url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(app.title)
                if app.url == nil {
                    Text("Not installed").font(.callout).foregroundStyle(Style.secondaryText)
                } else if chosen, !model.allowedByMacOS.contains(app) {
                    Text("macOS doesn't allow control yet").font(.callout).foregroundStyle(Style.secondaryText)
                }
            }
            Spacer()
            Toggle("\(app.title), background", isOn: Binding { model.policy.allowsBackground(app) } set: { model.setBackground(app, $0) })
                .frame(width: Self.column)
            Toggle("\(app.title), screen control", isOn: Binding { chosen } set: { $0 ? explain() : model.removeControl(app) })
                .disabled(!Access.isOffered && !chosen)
                .frame(width: Self.column)
        }
        .toggleStyle(.switch)
        .controlSize(.large)
        .labelsHidden()
        .disabled(app.url == nil)
    }

    /// Says what macOS will ask before it asks.
    private func explain() {
        let alert = NSAlert()
        alert.messageText = "Let agents ask to control \(app.title)?"
        alert.informativeText = "macOS will ask whether \(Product.name) may control \(app.title), and only \(app.title). Each agent still has to ask you as well."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        // Choosing this is a decision, so Return doesn't make it.
        alert.buttons[0].keyEquivalent = ""
        guard let window = NSApp.keyWindow else { return }
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { model.chooseForControl(app) } }
    }
}
