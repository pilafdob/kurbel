import BridgeCore
import SwiftUI

/// How to add Kurbel to Claude: with one click for Claude Code, or by hand.
struct ConnectPane: View {
    let model: AppModel

    private var tool: String {
        let app = Bundle.main.bundleURL
        // A development build isn't in a bundle.
        return (app.pathExtension == "app" ? app.path : "/Applications/\(Product.name).app") + "/Contents/Helpers/\(Product.command)"
    }
    private var command: String { "claude mcp add --scope user \(Product.command) -- \"\(tool)\"" }
    private var configuration: String { jsonText(["mcpServers": [Product.command: ["command": tool]]]) }

    var body: some View {
        Form {
            SkillSection(skill: model.skill)
            CopySection(title: "Claude Code, by hand", about: "Only if you don't install the skill: this connects the tools without it. Run it in Terminal, then start a new session.", text: command, button: "Copy Command", model: model)
            CopySection(title: "Claude for Mac", about: "In Claude, open Settings > Developer > Edit Config. Add this to the file, then restart Claude. If the file already lists servers, add only the inner part.",
                        text: configuration, button: "Copy Configuration", model: model)
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 540)
    }
}

struct CopySection: View {
    let title: String, about: String, text: String, button: String
    let model: AppModel

    var body: some View {
        Section(title) {
            Text(about)
            Text(text).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Spacer()
                Button(button, systemImage: "doc.on.doc") { model.copy(text) }
            }
        }
    }
}
