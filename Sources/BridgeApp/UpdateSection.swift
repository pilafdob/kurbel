import BridgeCore
import BridgeHost
import SwiftUI

/// The part of the General settings about new versions.
struct UpdateSection: View {
    @ObservedObject var updater: Updater
    @AppStorage(Updater.automatic) private var checks = true

    var body: some View {
        Section {
            LabeledContent {
                switch updater.state {
                case .checking, .installing: ProgressView().controlSize(.small)
                default:
                    if updater.release == nil { Button("Check Now") { Task { await updater.check() } } }
                    else { Button("Install and Restart") { Task { await updater.install() } }.buttonStyle(.borderedProminent) }
                }
            } label: {
                Text(title)
                if let detail { Text(detail).foregroundStyle(Style.secondaryText).textSelection(.enabled) }
            }
            if let release = updater.release, !release.notes.isEmpty {
                ScrollView { Text(notes(release)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 130)
            }
            Toggle("Check for updates once a day", isOn: $checks).controlSize(.large)
        } header: { Text("Updates") } footer: {
            Text("\(Product.name) asks GitHub for the newest version and sends nothing about you. It installs only when you click.").footnote()
        }
    }

    private var title: String {
        switch updater.state {
        case .checking: "Checking…"
        case .installing(let step): step
        case .current: "\(Product.name) is up to date"
        case .failed: "The update didn't work"
        case .idle, .available: updater.release.map { "Version \($0.version) is available" } ?? "Look for a new version"
        }
    }

    private var detail: String? {
        if case .failed(let reason) = updater.state { return reason }
        guard updater.state == .available, let release = updater.release else { return nil }
        return updater.buildsFromSource ? "Your Mac builds it from the source on GitHub. That needs Xcode and takes a few minutes." : "Because \(Product.name) has no paid Apple certificate, macOS treats each version as a new app. It asks for permissions again, and you choose the apps for screen control again."
    }

    private func notes(_ release: Release) -> AttributedString {
        (try? AttributedString(markdown: release.notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(release.notes)
    }
}
