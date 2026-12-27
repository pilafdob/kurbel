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
                     ? "In the background, agents work with files and with each app's own scripting. That is enough for most jobs. Exporting a finished movie from Final Cut Pro needs screen control: agents may then ask you to let them use the app's menus, buttons and text fields."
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
                        Text("Optional. Without it, agents with screen control work from the list of buttons and texts, without pictures.").foregroundStyle(Style.secondaryText)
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
                    Text("Not allowed yet, or set to Ask First").font(.callout).foregroundStyle(Style.secondaryText)
                }
            }
            Spacer()
            if chosen, app.url != nil, !model.allowedByMacOS.contains(app) {
                Button("Set Up…") { model.allowInMacOS(app) }.controlSize(.small).accessibilityLabel("Set up \(app.title) in System Settings")
            }
            Toggle("\(app.title), background", isOn: Binding { model.policy.allowsBackground(app) } set: { model.setBackground(app, $0) })
                .frame(width: Self.column)
            Toggle("\(app.title), screen control", isOn: Binding { chosen } set: { $0 ? model.chooseForControl(app) : model.removeControl(app) })
                .disabled(!Access.isOffered && !chosen)
                .frame(width: Self.column)
        }
        .toggleStyle(.switch)
        .controlSize(.large)
        .labelsHidden()
        .disabled(app.url == nil)
    }
}
