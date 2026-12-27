import AppKit
import BridgeCore
import BridgeHost
import SwiftUI
import UniformTypeIdentifiers

/// Who asks, for which apps, and why. What we found out ourselves comes first; what the agent says is quoted.
struct ApprovalView: View {
    let request: Gate.Request
    @ObservedObject var readiness: ApprovalPanel.Readiness
    let answer: (Gate.Answer) -> Void

    private var client: Client { request.client }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(nsImage: icon).resizable().frame(width: 44, height: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Let \(client.displayName) control \(request.apps.titles)?").font(.headline).accessibilityAddTraits(.isHeader)
                    Text("The agent could see \(request.apps.count == 1 ? "its" : "their") windows and click, type and drag in them.")
                }
            }
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("App").foregroundStyle(Style.secondaryText)
                    Label(signature, systemImage: isVerified ? "checkmark.seal" : "exclamationmark.triangle")
                }
                if let program = client.program {
                    GridRow {
                        Text("Started by").foregroundStyle(Style.secondaryText)
                        Text(program.signer.map { "\(program.name), signed by \($0)" } ?? "\(program.name), not signed").help(program.path)
                    }
                }
                GridRow {
                    Text("Calls itself").foregroundStyle(Style.secondaryText)
                    Text("“\(client.name)”, which can't be checked")
                }
                GridRow {
                    Text("Its reason").foregroundStyle(Style.secondaryText)
                    Text("“\(request.reason)”")
                }
            }
            VStack(spacing: 8) {
                Button { answer(.allow) } label: { Text("Allow Until This Agent Quits").frame(maxWidth: .infinity) }
                    .help("Until \(client.displayName) or the program it started quits, or you take control away")
                Button { answer(.always) } label: { Text("Always Allow This Agent").frame(maxWidth: .infinity) }
                    .disabled(!request.canRemember)
                    .help(request.canRemember ? "You can take this back in Settings." : "Only possible when the app and the program that started the agent are signed.")
                Button { answer(.deny) } label: { Text("Deny").frame(maxWidth: .infinity) }
            }
            .controlSize(.large)
            .disabled(!readiness.isReady)
            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
                Text("\(Product.name) denies this by itself after 50 seconds.").font(.callout).foregroundStyle(Style.secondaryText)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 400)
    }

    private var isVerified: Bool { (client.app ?? client.program)?.isVerified ?? false }

    private var signature: String {
        guard let shown = client.app ?? client.program else { return "Unknown. The program that asked has already closed." }
        return shown.signer.map { "\(shown.name), signed by \($0)" } ?? "\(shown.name), not signed, so anyone could have made it"
    }

    private var icon: NSImage {
        if let path = client.app?.path, FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}
