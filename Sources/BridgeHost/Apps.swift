import AppKit
import BridgeCore

extension CreatorApp {
    /// The name people know, also used by agents to ask for an app.
    public var title: String {
        switch self {
        case .finalCut: "Final Cut Pro"
        case .motion: "Motion"
        case .compressor: "Compressor"
        case .logic: "Logic Pro"
        case .pixelmator: "Pixelmator Pro"
        case .keynote: "Keynote"
        case .pages: "Pages"
        case .numbers: "Numbers"
        case .blender: "Blender"
        case .affinity: "Affinity"
        }
    }

    /// The bundle ID of the copy on this Mac, which differs between the subscription and the one-time purchase.
    public var bundleID: String { url.flatMap { Bundle(url: $0)?.bundleIdentifier } ?? rawValue }

    /// Finds an app by title, short name or bundle ID.
    public static func named(_ text: String) -> CreatorApp? {
        let wanted = text.trimmingCharacters(in: .whitespaces).lowercased()
        return allCases.first { [$0.title, "\($0)", $0.rawValue, $0.bundleID].contains { $0.lowercased() == wanted } }
    }
}

extension Collection where Element == CreatorApp {
    /// "Motion, Keynote, and Logic Pro", always in the same order.
    public var titles: String { CreatorApp.allCases.filter(contains).map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "en"))) }
}

/// Which app a background tool belongs to, judged by its name.
enum ToolOwner {
    case app(CreatorApp), anyApp, unknown

    private static let shared: Set<String> = ["status", "app_guide", "craft_context", "media_probe", "preview_frames", "iwork_servers"]
    private static let prefixes: [(String, CreatorApp)] = [
        ("fcp", .finalCut), ("final_cut", .finalCut), ("motion", .motion), ("render", .compressor), ("compressor", .compressor), ("logic", .logic),
        ("pixelmator", .pixelmator), ("keynote", .keynote), ("pages", .pages), ("numbers", .numbers),
        ("blender", .blender), ("affinity", .affinity),
    ]

    /// "fcp_build_timeline" becomes "Final Cut Pro: build timeline".
    static func title(_ tool: String) -> String {
        for (prefix, app) in prefixes where tool.hasPrefix(prefix + "_") && prefix != "render" {
            return "\(app.title): \(words(tool.dropFirst(prefix.count + 1)))"
        }
        let words = words(tool[...])
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    private static func words(_ name: Substring) -> String {
        name.split(separator: "_").map { ["midi", "pdf", "svg", "glb", "xml"].contains($0) ? $0.uppercased() : String($0) }.joined(separator: " ")
    }

    init(_ tool: String) {
        if Self.shared.contains(tool) { self = .anyApp; return }
        self = Self.prefixes.first { tool == $0.0 || tool.hasPrefix($0.0 + "_") }.map { .app($0.1) } ?? .unknown
    }
}

extension Work {
    /// These work live in the app itself. The other tools work on files, so the app stays free for the user.
    private static let live = ["pixelmator_", "logic_open", "logic_mixer", "keynote_export", "pages_export", "numbers_export", "affinity_open_copy"]

    /// The app this call is operating, if it operates one.
    public var operatedApp: CreatorApp? {
        guard Self.live.contains(where: tool.hasPrefix), tool != "pixelmator_reference", case .app(let app) = ToolOwner(tool) else { return nil }
        return app
    }
}
