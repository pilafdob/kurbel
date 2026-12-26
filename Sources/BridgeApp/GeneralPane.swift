import AppKit
import BridgeCore
import SwiftUI

struct GeneralPane: View {
    @ObservedObject var model: AppModel
    @AppStorage(ControlBorder.setting) private var showsBorder = true

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(Product.name).font(.headline)
                        Text("Version \(Server.version)").foregroundStyle(Style.secondaryText)
                    }
                }
            }
            UpdateSection(updater: model.updater)
            Section {
                Toggle("Show a pink border around apps in use", isOn: $showsBorder).controlSize(.large)
            } footer: {
                Text("You see it while an agent works in an app's windows. Work on files in the background has no border.").footnote()
            }
            Section {
                Toggle("Open at login", isOn: Binding { model.opensAtLogin } set: { model.setOpensAtLogin($0) }).controlSize(.large)
                if model.loginNeedsApproval {
                    LabeledContent("macOS is waiting for your approval in Login Items.") { Button("Open Login Items…", action: model.openLoginItems) }
                }
            } footer: {
                Text("\(Product.name) also opens by itself when an agent needs it.").footnote()
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 540)
    }
}
