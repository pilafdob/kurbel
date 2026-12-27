import AppKit
import BridgeCore
import BridgeHost
import SwiftUI

/// The first window a new user sees. Everything here can be done later in Settings, and it asks macOS for nothing.
struct WelcomeView: View {
    static let seen = "sawWelcome"
    static let example = "Look at the clips in ~/Movies/Holiday and build a one minute Final Cut Pro timeline from the best moments, with a title at the start. Show me a preview before you finish."

    let model: AppModel
    var isInstalled = OwnCopy.isInstalled
    var close: () -> Void = {}

    private var found: [CreatorApp] { CreatorApp.allCases.filter { $0.url != nil } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Let Claude work in your creative apps").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("\(Product.name) runs in the menu bar. Look for the crank at the top of the screen.").foregroundStyle(Style.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding([.horizontal, .top], 20)
            Form {
                if !isInstalled {
                    Section("Move \(Product.name) first") {
                        LabeledContent {
                            Button("Quit \(Product.name)") { NSApp.terminate(nil) }
                        } label: {
                            Text("It isn't in the Applications folder yet")
                            Text("Quit, drag \(Product.name) into Applications, and open it there. Otherwise Claude can't find it later.").foregroundStyle(Style.secondaryText)
                        }
                    }
                }
                SkillSection(skill: model.skill)
                Section {
                    LabeledContent("Apps on this Mac") {
                        Text(found.isEmpty ? "None yet" : found.titles).multilineTextAlignment(.trailing)
                    }
                    LabeledContent {
                        Button("App Settings…") { model.showSettings(.apps) }
                    } label: {
                        Text("Exporting from Final Cut Pro")
                        Text("Needs your permission to use its menus. Most other work happens in the background without it.").foregroundStyle(Style.secondaryText)
                    }
                }
                CopySection(title: "Try it", about: "Paste this into a new Claude session, with a folder of your own:", text: Self.example, button: "Copy Example", model: model)
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("You'll find this again in the crank's menu, under Welcome.").foregroundStyle(Style.secondaryText)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction).controlSize(.large)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 560)
    }
}
