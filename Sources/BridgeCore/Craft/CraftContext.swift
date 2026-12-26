import Foundation

/// High-level creative craft domains stored in Kurbel's context layer.
/// Kept as pure Swift strings (no Bundle.module) so `scripts/app.sh` bundles work cleanly.
public enum CraftDomain: String, CaseIterable {
    case directing
    case editing
    case platforms
    case colorAndAudio = "color_and_audio"
    case motionAndDesign = "motion_and_design"
    case threeD = "three_d"

    public var title: String {
        switch self {
        case .directing: "Film Directing, Cinematography & Lighting"
        case .editing: "Good vs. Bad Editing Standards & Pacing"
        case .platforms: "Social, Web, Broadcast & Cinema Formats & Safe Zones"
        case .colorAndAudio: "Color Grading, Scopes & Audio Loudness/Mixing"
        case .motionAndDesign: "Motion Graphics, Typography, Subtitles & Design"
        case .threeD: "3D Modeling, PBR Materials, Studio Lighting & Rendering"
        }
    }

    public var uri: String {
        switch self {
        case .directing: "kurbel://craft/directing"
        case .editing: "kurbel://craft/editing"
        case .platforms: "kurbel://craft/platforms"
        case .colorAndAudio: "kurbel://craft/color-and-audio"
        case .motionAndDesign: "kurbel://craft/motion-and-design"
        case .threeD: "kurbel://craft/3d"
        }
    }

    public var summary: String {
        switch self {
        case .directing: "Shot sizes, lens focal lengths, 180/30-degree spatial continuity, motivated camera moves, framing, and 3-point/mood lighting."
        case .editing: "Walter Murch's Rule of Six, J/L-cuts, cutting on action, bad editing anti-patterns, transition discipline, hooks, and pacing."
        case .platforms: "2026 specs & UI safe zones for Instagram Reels/Stories/Feed/Carousels, TikTok, YouTube Shorts & Long-Form/Thumbnails, broadcast & cinema."
        case .colorAndAudio: "Rec.709/P3/HDR/ACES/AgX pipelines, Waveform IRE & Vectorscope skin-tone I-line, LUFS/LKFS loudness targets, and dialogue/music/SFX mixing."
        case .motionAndDesign: "Animation easing & overshoot, motion typography, 150-160 WPM subtitle rules, visual hierarchy, thumbnails, and 300 DPI print bleed."
        case .threeD: "Real-world metric scale, beveling 90-degree edges, PBR Principled BSDF albedo/metallic/roughness rules, studio lighting, 85-105mm cameras, and bad-3D traps."
        }
    }

    public var aliases: [String] {
        switch self {
        case .directing: ["film", "director", "cinematography", "camera", "shots", "lighting"]
        case .editing: ["edit", "cuts", "pacing", "timeline", "transitions", "bad_editing"]
        case .platforms: ["instagram", "reels", "stories", "carousel", "tiktok", "youtube", "shorts", "formats", "safe_zones", "specs", "social"]
        case .colorAndAudio: ["color", "colour", "grading", "audio", "sound", "lufs", "loudness", "mixing", "scopes", "color-and-audio"]
        case .motionAndDesign: ["motion", "typography", "subtitles", "captions", "design", "thumbnails", "print", "easing", "motion-and-design"]
        case .threeD: ["3d", "blender", "pbr", "cgi", "modeling", "rendering", "cycles", "eevee"]
        }
    }

    public static func find(_ raw: String) -> CraftDomain? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        if let exact = Self(rawValue: key) { return exact }
        return allCases.first { domain in
            domain.uri.lowercased() == raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                || domain.aliases.contains(key)
                || domain.title.lowercased() == raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }
}

/// One focused, metadata-tagged creative craft reference card.
public struct CraftCard {
    public let id: String
    public let domain: CraftDomain
    public let title: String
    public let summary: String
    public let apps: Set<String>
    public let media: Set<String>
    public let platforms: Set<String>
    public let tags: Set<String>
    /// 1 = essential default, 2 = standard craft detail, 3 = deep/specialized reference.
    public let priority: Int
    public let body: String

    public init(
        id: String,
        domain: CraftDomain,
        title: String,
        summary: String,
        apps: Set<String> = [],
        media: Set<String> = [],
        platforms: Set<String> = [],
        tags: Set<String> = [],
        priority: Int = 2,
        body: String
    ) {
        self.id = id
        self.domain = domain
        self.title = title
        self.summary = summary
        self.apps = Set(apps.map { $0.lowercased() })
        self.media = Set(media.map { $0.lowercased() })
        self.platforms = Set(platforms.map { $0.lowercased() })
        self.tags = Set(tags.map { $0.lowercased() })
        self.priority = priority
        self.body = body
    }
}

public enum CraftLibrary {
    public static let all: [CraftCard] =
        directingCards + editingCards + platformsCards + colorAudioCards + motionDesignCards + threeDCards

    public static func cards(in domain: CraftDomain) -> [CraftCard] {
        all.filter { $0.domain == domain }
    }

    public static func domainMarkdown(_ domain: CraftDomain) -> String {
        let cards = cards(in: domain)
        var lines = [
            "# \(domain.title)",
            "",
            domain.summary,
            "",
            "Contains \(cards.count) focused cards. Use `craft_context` with filters (`query`, `app`, `platform`, `media`, `tags`, `ids`, `detail`, `max_results`, `max_chars`) to pull only what you need.",
            "",
        ]
        for card in cards {
            lines.append("## \(card.title) (`\(card.id)`)")
            lines.append("")
            lines.append(card.body)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static let domainResourceDefinitions: [JSON] = CraftDomain.allCases.map { domain in
        [
            "uri": domain.uri,
            "name": "Craft: \(domain.title)",
            "description": domain.summary,
            "mimeType": "text/markdown",
        ]
    }

    public static func resource(uri: String) -> (uri: String, text: String)? {
        guard let domain = CraftDomain.allCases.first(where: { $0.uri == uri }) else { return nil }
        return (domain.uri, domainMarkdown(domain))
    }

    public static var catalogText: String {
        var lines = [
            "# Kurbel Creative Craft Context Layer",
            "",
            "High-signal craft standards for directing, editing, social/cinema formats, color grading, audio mixing, motion graphics, graphic design, and 3D rendering.",
            "Always filter by your task (`query`), `domain`, `app`, `platform`, `media`, or `tags` so you only load what is relevant.",
            "",
            "| domain | cards | resource URI | covers |",
            "|---|---|---|---|",
        ]
        for domain in CraftDomain.allCases {
            lines.append("| `\(domain.rawValue)` | \(cards(in: domain).count) | `\(domain.uri)` | \(domain.summary) |")
        }
        lines += [
            "",
            "### Filter Parameters",
            "- `query`: natural-language task or question (e.g. `\"instagram reel safe zones and pacing\"`, `\"bad editing mistakes\"`, `\"blender product render pbr\"`)",
            "- `domain`: `directing`, `editing`, `platforms`, `color_and_audio`, `motion_and_design`, `three_d`",
            "- `app`: `final_cut`, `motion`, `compressor`, `pixelmator`, `logic`, `keynote`, `pages`, `numbers`, `blender`, `affinity`",
            "- `platform`: `instagram`, `reels`, `stories`, `carousel`, `tiktok`, `youtube`, `shorts`, `broadcast`, `cinema`, `web`, `print`",
            "- `media`: `video`, `short_form`, `cinema`, `audio`, `motion_graphics`, `3d`, `image`, `print`, `thumbnail`",
            "- `tags`: list of tags (e.g. `[\"safe_zones\", \"anti_patterns\"]`)",
            "- `ids`: exact card IDs to fetch directly",
            "- `detail`: `brief` (1-line summaries only), `standard` (default, bounded full cards), or `full` (larger budget)",
            "- `max_results`: 1–15 (default 5); `max_chars`: 800–24000 (default 7000 for `standard`, 18000 for `full`, 3500 for `brief`)",
        ]
        return lines.joined(separator: "\n")
    }

    public static let tool: Tool = Tool(
        name: "craft_context",
        description: "Filtered creative craft standards for making great videos, 3D models, audio mixes, and images: film directing & cinematography, good vs. bad editing, Instagram/TikTok/YouTube/broadcast formats & safe zones, color grading & LUFS loudness, motion typography & subtitles, and 3D PBR/lighting. Pass query, domain, app, platform, media, tags, or ids — results are ranked and budget-capped so your context stays focused. Omit all arguments for the catalog.",
        schema: Schema.object([
            "query": Schema.field("string", "Task or question to rank relevant cards (e.g. 'instagram reel safe zones', 'bad editing mistakes', 'blender product lighting')"),
            "domain": Schema.field("string", "directing, editing, platforms, color_and_audio, motion_and_design, or three_d"),
            "app": Schema.field("string", "Filter for an app (final_cut, motion, compressor, pixelmator, logic, keynote, pages, numbers, blender, affinity)"),
            "platform": Schema.field("string", "Target platform (instagram, reels, stories, carousel, tiktok, youtube, shorts, broadcast, cinema, web, print)"),
            "media": Schema.field("string", "Medium (video, short_form, cinema, audio, motion_graphics, 3d, image, print, thumbnail)"),
            "tags": Schema.array(["type": "string"], "Specific tags to match (e.g. safe_zones, anti_patterns, lufs, pbr, easing)"),
            "ids": Schema.array(["type": "string"], "Exact card IDs to fetch directly"),
            "detail": Schema.field("string", "brief (summaries only), standard (default), or full"),
            "max_results": Schema.field("integer", "Maximum full cards to include (1 to 15, default 5)"),
            "max_chars": Schema.field("integer", "Hard character budget (800 to 24000, default 7000 for standard)"),
        ]),
        readOnly: true
    ) { args in
        let tags = args.raw["tags"] as? [String] ?? []
        let ids = args.raw["ids"] as? [String] ?? []
        let request = CraftRequest(
            query: args.optionalString("query"),
            domain: args.optionalString("domain"),
            app: args.optionalString("app"),
            platform: args.optionalString("platform"),
            media: args.optionalString("media"),
            tags: tags,
            ids: ids,
            detail: args.optionalString("detail"),
            maxResults: args.optionalDouble("max_results").map { Int($0) },
            maxChars: args.optionalDouble("max_chars").map { Int($0) }
        )
        if request.isEmpty {
            return textContent(catalogText)
        }
        let result = try CraftFilter.run(request)
        return textContent(result.rendered)
    }
}
