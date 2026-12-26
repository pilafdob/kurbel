import BridgeCore
import BridgeHost
import SwiftUI

/// The agents that may take screen control without asking again.
struct AgentsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                if model.policy.approvals.isEmpty { Text("None").foregroundStyle(Style.secondaryText) }
                ForEach(model.policy.approvals) { approval in
                    LabeledContent {
                        Button("Remove") { model.revoke(approval) }.accessibilityLabel("Remove \(approval.clientTitle)")
                    } label: {
                        Text(approval.clientTitle)
                        Text("\(approval.apps.compactMap(CreatorApp.init).titles), since \(approval.date.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(Style.secondaryText)
                    }
                }
            } header: {
                Text("Always allowed to take screen control")
            } footer: {
                Text("When an agent asks for screen control, you can choose Always Allow. After you remove an agent here, it has to ask again.").footnote()
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 540)
    }
}
