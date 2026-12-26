import Foundation

/// Built-in, Apple-documented guidance for a Creator Studio app (or cross-app workflows).
/// Stored as pure Swift strings rather than SwiftPM resources because `scripts/app.sh`
/// copies only the executables into the `.app` bundle.
public struct AppGuide {
    public struct Section {
        public let id: String
        public let title: String
        public let body: String

        public init(id: String, title: String, body: String) {
            self.id = id
            self.title = title
            self.body = body
        }
    }

    public static let standardSectionIDs = [
        "overview",
        "tools",
        "workflows",
        "ui_and_shortcuts",
        "pitfalls",
        "sources",
    ]

    public let id: String
    public let uri: String
    public let app: CreatorApp?
    public let title: String
    public let aliases: [String]
    public let summary: String
    public let sections: [Section]

    public init(
        id: String,
        uri: String,
        app: CreatorApp?,
        title: String,
        aliases: [String] = [],
        summary: String,
        sections: [Section]
    ) {
        self.id = id
        self.uri = uri
        self.app = app
        self.title = title
        self.aliases = aliases.map { $0.lowercased() }
        self.summary = summary
        self.sections = sections
    }

    public var markdown: String {
        let head = "# \(title)\n\n\(summary)"
        let body = sections.map { "## \($0.title)\n\n\($0.body)" }.joined(separator: "\n\n")
        return head + "\n\n" + body
    }

    public func sectionEntry(_ rawName: String) -> Section? {
        let normalized = Self.normalizeSection(rawName)
        return sections.first { $0.id == normalized }
    }

    public func section(_ rawName: String) -> String? {
        sectionEntry(rawName)?.body
    }

    public var resourceDefinition: JSON {
        [
            "uri": uri,
            "name": title,
            "description": summary,
            "mimeType": "text/markdown",
        ]
    }

    private static func normalizeSection(_ raw: String) -> String {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        switch key {
        case "shortcuts", "ui", "keyboard", "keyboard_shortcuts", "menus", "inspectors":
            return "ui_and_shortcuts"
        case "limits", "traps", "warnings", "gotchas", "safety":
            return "pitfalls"
        case "refs", "references", "links", "docs", "documentation":
            return "sources"
        case "workflow", "recipes", "steps":
            return "workflows"
        case "tool", "commands":
            return "tools"
        default:
            return key
        }
    }
}

public enum AppGuides {
    public static let all: [AppGuide] = [
        workflows,
        finalCut,
        motion,
        compressor,
        pixelmator,
        logic,
        keynote,
        pages,
        numbers,
        blender,
        affinity,
        xcode,
    ]

    public static func find(_ query: String) -> AppGuide? {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        return all.first { guide in
            if guide.id.lowercased() == key || guide.uri.lowercased() == key || guide.title.lowercased() == key {
                return true
            }
            if let app = guide.app {
                if app.rawValue.lowercased() == key || "\(app)".lowercased() == key {
                    return true
                }
            }
            return guide.aliases.contains(key)
        }
    }

    public static func resource(uri: String) -> AppGuide? {
        all.first { $0.uri == uri }
    }

    public static var indexText: String {
        var lines = [
            "# Kurbel App Guides",
            "",
            "Call `app_guide` with `app` (and optional `section`) or read the `kurbel://guides/...` MCP resource before non-trivial work in an app.",
            "",
            "| id | title | resource URI | summary |",
            "|---|---|---|---|",
        ]
        for guide in all {
            lines.append("| `\(guide.id)` | \(guide.title) | `\(guide.uri)` | \(guide.summary) |")
        }
        lines += [
            "",
            "Valid `section` values: `overview`, `tools`, `workflows`, `ui_and_shortcuts`, `pitfalls`, `sources`, or `all` (default).",
        ]
        return lines.joined(separator: "\n")
    }

    public static let tool: Tool = Tool(
        name: "app_guide",
        description: "Detailed official usage guide for each Creator Studio app (Final Cut Pro, Motion, Compressor, Pixelmator Pro, Logic Pro, Keynote, Pages, Numbers), Blender, Affinity, Xcode, and cross-app workflows: core model, 2026 features, Kurbel tools, step-by-step recipes, keyboard shortcuts, pitfalls, and documentation links. Call with no arguments for the index.",
        schema: Schema.object([
            "app": Schema.field("string", "Guide id, app name, bundle id, URI, or alias (e.g. workflows, final_cut, fcp, motion, compressor, pixelmator, logic, keynote, pages, numbers, blender, affinity, xcode). Omit for the index."),
            "section": Schema.field("string", "overview, tools, workflows, ui_and_shortcuts, pitfalls, sources, or all (default)."),
        ]),
        readOnly: true
    ) { args in
        guard let rawApp = args.optionalString("app") else {
            return textContent(indexText)
        }
        let lower = rawApp.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["all", "index", "list"].contains(lower) {
            return textContent(indexText)
        }
        guard let guide = find(rawApp) else {
            let names = all.map(\.id).joined(separator: ", ")
            throw BridgeError("Unknown app guide '\(rawApp)'. Available guides: \(names).")
        }
        guard let rawSection = args.optionalString("section"),
              rawSection.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "all" else {
            return textContent(guide.markdown)
        }
        guard let entry = guide.sectionEntry(rawSection) else {
            let valid = guide.sections.map(\.id).joined(separator: ", ")
            throw BridgeError("Unknown section '\(rawSection)' for \(guide.title). Sections: \(valid), all.")
        }
        return textContent("# \(guide.title) — \(entry.title)\n\n\(entry.body)")
    }
}
