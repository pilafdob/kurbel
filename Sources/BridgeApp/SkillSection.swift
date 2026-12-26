import BridgeCore
import BridgeHost
import SwiftUI

/// Puts the skill and the tools into the user's Claude Code, keeps them up to date, and takes them out again.
struct SkillSection: View {
    @ObservedObject var skill: ClaudeSkill

    var body: some View {
        Section {
            LabeledContent {
                switch skill.state {
                case .checking, .working: ProgressView().controlSize(.small)
                case .noClaude: Button("Look Again") { Task { await skill.look() } }
                case .none: Button("Install in Claude Code") { Task { await skill.install() } }
                case .failed: Button("Try Again") { Task { await skill.install() } }
                case .installed:
                    HStack {
                        Button("Remove") { Task { await skill.remove() } }
                        if skill.isOld { Button("Update Skill") { Task { await skill.install() } }.buttonStyle(.borderedProminent) }
                    }
                }
            } label: {
                Text(title)
                if let detail { Text(detail).foregroundStyle(Style.secondaryText).textSelection(.enabled) }
            }
        } header: { Text("Skill for Claude Code") } footer: {
            Text("The skill teaches Claude how to work with \(Product.name), and connects the tools. It comes with this app, so nothing is downloaded. Start a new Claude session afterwards.").footnote()
        }
        .task { await skill.look() }
    }

    private var title: String {
        switch skill.state {
        case .checking: "Looking for Claude Code…"
        case .noClaude: "Claude Code wasn't found"
        case .none: "Not installed"
        case .working: "Working…"
        case .failed: "That didn't work"
        case .installed(let version): skill.isOld ? "Version \(version) is installed, \(Server.version) is ready" : "Installed, version \(version)"
        }
    }

    private var detail: String? {
        switch skill.state {
        case .noClaude: "Install Claude Code from Anthropic first, or connect by hand below."
        case .failed(let reason): reason
        default: nil
        }
    }
}
