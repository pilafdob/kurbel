import Foundation

public struct CraftRequest {
    public var query: String?
    public var domain: String?
    public var app: String?
    public var platform: String?
    public var media: String?
    public var tags: [String]
    public var ids: [String]
    public var detail: String?
    public var maxResults: Int?
    public var maxChars: Int?

    public init(
        query: String? = nil,
        domain: String? = nil,
        app: String? = nil,
        platform: String? = nil,
        media: String? = nil,
        tags: [String] = [],
        ids: [String] = [],
        detail: String? = nil,
        maxResults: Int? = nil,
        maxChars: Int? = nil
    ) {
        self.query = query
        self.domain = domain
        self.app = app
        self.platform = platform
        self.media = media
        self.tags = tags
        self.ids = ids
        self.detail = detail
        self.maxResults = maxResults
        self.maxChars = maxChars
    }

    public var isEmpty: Bool {
        query == nil && domain == nil && app == nil && platform == nil && media == nil && tags.isEmpty && ids.isEmpty
    }
}

public struct CraftResult {
    public let included: [CraftCard]
    public let overflow: [CraftCard]
    public let rendered: String
    public let truncatedByBudget: Bool
}

/// Deterministic, multi-dimensional context filter with hard result and character budgets
/// so models receive only the craft rules relevant to their current task.
public enum CraftFilter {
    private static let synonyms: [String: [String]] = [
        "ig": ["instagram", "reels"],
        "insta": ["instagram"],
        "reel": ["reels", "instagram", "short_form"],
        "story": ["stories", "instagram"],
        "stories": ["stories", "instagram"],
        "carousel": ["carousel", "instagram"],
        "yt": ["youtube"],
        "short": ["shorts", "short_form"],
        "shorts": ["shorts", "youtube", "short_form"],
        "tiktok": ["tiktok", "short_form"],
        "vertical": ["reels", "shorts", "tiktok", "short_form", "safe_zones"],
        "fcp": ["final_cut"],
        "fcpx": ["final_cut"],
        "finalcut": ["final_cut"],
        "pixelmatorpro": ["pixelmator"],
        "logicpro": ["logic"],
        "3d": ["three_d", "3d", "blender"],
        "cgi": ["three_d", "pbr", "anti_patterns"],
        "bad": ["anti_patterns", "bad_editing", "bad_3d"],
        "mistakes": ["anti_patterns", "bad_editing", "bad_3d"],
        "avoid": ["anti_patterns"],
        "wrong": ["anti_patterns"],
        "dont": ["anti_patterns"],
        "sound": ["audio", "lufs", "mixing"],
        "mix": ["audio", "mixing", "lufs"],
        "volume": ["audio", "lufs", "mixing"],
        "loudness": ["lufs", "audio"],
        "grade": ["color", "grading", "scopes"],
        "grading": ["color", "grading", "scopes"],
        "lut": ["color", "grading"],
        "colour": ["color"],
        "text": ["typography", "subtitles", "lower_thirds"],
        "font": ["typography"],
        "caption": ["subtitles", "captions"],
        "captions": ["subtitles", "captions"],
        "subtitle": ["subtitles", "captions"],
        "subtitles": ["subtitles", "captions"],
        "thumb": ["thumbnail", "thumbnails"],
        "thumbnail": ["thumbnail", "thumbnails", "youtube"],
        "thumbnails": ["thumbnail", "thumbnails", "youtube"],
        "cut": ["cuts", "editing", "pacing"],
        "cuts": ["cuts", "editing", "pacing"],
        "jcut": ["j_cut", "editing"],
        "lcut": ["l_cut", "editing"],
        "murch": ["murch", "rule_of_six", "editing"],
        "director": ["directing", "cinematography"],
        "directing": ["directing", "cinematography"],
        "film": ["directing", "cinema", "cinematography"],
        "lens": ["focal_length", "camera"],
        "bevel": ["bevel", "topology", "pbr"],
        "material": ["pbr", "materials"],
        "materials": ["pbr", "materials"],
        "shader": ["pbr", "materials"],
        "product": ["product", "lighting", "focal_length", "pbr"],
        "print": ["print", "bleed", "cmyk", "dpi"],
        "bleed": ["print", "bleed"],
        "safe": ["safe_zones"],
        "safezone": ["safe_zones"],
        "safezones": ["safe_zones"],
        "ease": ["easing", "animation"],
        "easing": ["easing", "animation"],
    ]

    private static let stopWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "best", "by", "can", "do", "for", "from", "good",
        "how", "i", "in", "into", "is", "it", "make", "my", "of", "on", "or", "rules", "should",
        "standards", "that", "the", "this", "to", "use", "using", "what", "when", "with",
    ]

    public static func run(_ request: CraftRequest, in cards: [CraftCard] = CraftLibrary.all) throws -> CraftResult {
        let detail = try parseDetail(request.detail)
        let maxResults = min(max(request.maxResults ?? 5, 1), 15)
        let defaultChars: Int = switch detail {
        case "brief": 3500
        case "full": 18000
        default: 7000
        }
        let maxChars = min(max(request.maxChars ?? defaultChars, 800), 24000)

        // Direct ID lookup bypasses scoring and returns requested cards in order.
        if !request.ids.isEmpty {
            let wanted = request.ids.map { normalize($0) }
            var found: [CraftCard] = []
            var missing: [String] = []
            for id in wanted {
                if let card = cards.first(where: { normalize($0.id) == id }) {
                    found.append(card)
                } else {
                    missing.append(id)
                }
            }
            if !missing.isEmpty {
                throw BridgeError("Unknown craft card id(s): \(missing.joined(separator: ", ")). Call craft_context with no arguments for the catalog.")
            }
            return format(ranked: found, detail: detail, maxResults: max(maxResults, found.count), maxChars: maxChars, request: request)
        }

        var candidates = cards

        if let rawDomain = request.domain {
            guard let domain = CraftDomain.find(rawDomain) else {
                let valid = CraftDomain.allCases.map(\.rawValue).joined(separator: ", ")
                throw BridgeError("Unknown craft domain '\(rawDomain)'. Domains: \(valid).")
            }
            candidates = candidates.filter { $0.domain == domain }
        }

        if let rawApp = request.app {
            let app = canonicalApp(rawApp)
            candidates = candidates.filter { $0.apps.contains(app) }
        }

        if let rawPlatform = request.platform {
            let expanded = expandToken(normalize(rawPlatform))
            candidates = candidates.filter { card in
                !card.platforms.isDisjoint(with: expanded) || !card.tags.isDisjoint(with: expanded)
            }
        }

        if let rawMedia = request.media {
            let expanded = expandToken(normalize(rawMedia))
            candidates = candidates.filter { card in
                !card.media.isDisjoint(with: expanded) || !card.tags.isDisjoint(with: expanded)
            }
        }

        if !request.tags.isEmpty {
            let expandedTags = Set(request.tags.flatMap { expandToken(normalize($0)) })
            candidates = candidates.filter { card in
                !card.tags.isDisjoint(with: expandedTags)
                    || !card.platforms.isDisjoint(with: expandedTags)
                    || !card.media.isDisjoint(with: expandedTags)
            }
        }

        let queryTokens = tokenize(request.query ?? "")
        let scored: [(card: CraftCard, score: Int)] = candidates.compactMap { card in
            var score = (4 - min(max(card.priority, 1), 3)) * 2
            if !queryTokens.isEmpty {
                let qScore = relevanceScore(card: card, tokens: queryTokens)
                guard qScore > 0 else { return nil }
                score += qScore
            }
            return (card, score)
        }
        .sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.card.priority != rhs.card.priority { return lhs.card.priority < rhs.card.priority }
            return lhs.card.id < rhs.card.id
        }

        let ranked = scored.map(\.card)
        guard !ranked.isEmpty else {
            let msg = "No craft cards matched those filters. Broaden your query or call `craft_context` with no arguments to see all domains and valid filter values."
            return CraftResult(included: [], overflow: [], rendered: msg, truncatedByBudget: false)
        }
        return format(ranked: ranked, detail: detail, maxResults: maxResults, maxChars: maxChars, request: request)
    }

    /// Everything returned counts towards `maxChars`: headings, cards, notes and the list of further cards.
    private static func format(ranked: [CraftCard], detail: String, maxResults: Int, maxChars: Int, request: CraftRequest) -> CraftResult {
        let brief = detail == "brief"
        let head = "# Craft Context (matching cards: \(ranked.count), detail: `\(detail)`)"
        let moreHead = "## More Matching Cards (load with `ids`)", cut = "\n\n*Shortened to fit. Raise `max_chars` for the rest of this card.*"
        let dated = "*Platform limits change. These were collected in December 2026, so check the platform's own help page before the final export.*"
        var included: [CraftCard] = [], blocks: [String] = [], truncated = false
        // Leaves room for the heading, the note and a few lines about further cards.
        var room = maxChars - head.count - dated.count - 8 - (ranked.count > 1 ? min(600, maxChars / 5) : 0)

        for card in ranked where included.count < maxResults {
            let block = brief
                ? "- **\(card.title)** (`\(card.id)`, domain: `\(card.domain.rawValue)`): \(card.summary)"
                : "## \(card.title) (`\(card.id)`)\n*\(card.domain.rawValue): \(card.summary)*\n\n\(card.body)"
            if block.count + 2 <= room {
                included.append(card); blocks.append(block); room -= block.count + 2
            } else {
                truncated = true
                // The best match is worth having in part. Cut between lines, so no rule is left half finished.
                guard included.isEmpty else { continue }
                var part = String(block.prefix(max(0, room - cut.count - 2)))
                if let end = part.lastIndex(of: "\n") { part = String(part[..<end]) }
                included.append(card); blocks.append(part + cut); room = 0
            }
        }

        var text = head + "\n\n" + blocks.joined(separator: brief ? "\n" : "\n\n")
        if !brief, included.contains(where: { $0.domain == .platforms }) { text += "\n\n" + dated }
        let chosen = Set(included.map(\.id)), overflow = ranked.filter { !chosen.contains($0.id) }
        var more = ""
        for card in overflow.prefix(8) {
            let line = "\n- `\(card.id)`: \(card.title)"
            guard text.count + moreHead.count + 2 + more.count + line.count <= maxChars else { break }
            more += line
        }
        if !more.isEmpty { text += "\n\n" + moreHead + more }
        return CraftResult(included: included, overflow: overflow, rendered: text, truncatedByBudget: truncated)
    }

    private static func parseDetail(_ raw: String?) throws -> String {
        guard let raw else { return "standard" }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["brief", "standard", "full"].contains(key) else {
            throw BridgeError("Unknown detail '\(raw)'. Use brief, standard, or full.")
        }
        return key
    }

    private static func canonicalApp(_ raw: String) -> String {
        let key = normalize(raw)
        switch key {
        case "fcp", "fcpx", "finalcut", "final_cut_pro": return "final_cut"
        case "pixelmator_pro", "pixelmatorpro": return "pixelmator"
        case "logic_pro", "logicpro": return "logic"
        default: return key
        }
    }

    private static func normalize(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
    }

    private static func tokenize(_ query: String) -> [String] {
        let raw = query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !stopWords.contains($0) }
        return raw
    }

    private static func expandToken(_ token: String) -> Set<String> {
        var out: Set<String> = [token]
        if let extra = synonyms[token] {
            out.formUnion(extra)
        }
        if token.hasSuffix("s") && token.count > 3 {
            let singular = String(token.dropLast())
            out.insert(singular)
            if let extra = synonyms[singular] { out.formUnion(extra) }
        }
        return out
    }

    private static func relevanceScore(card: CraftCard, tokens: [String]) -> Int {
        let idNorm = normalize(card.id)
        let titleLower = card.title.lowercased()
        let summaryLower = card.summary.lowercased()
        let bodyLower = card.body.lowercased()
        var score = 0

        for raw in tokens {
            let expanded = expandToken(raw)
            var matchedToken = false
            for term in expanded {
                if idNorm == term || idNorm.contains(term) {
                    score += 20
                    matchedToken = true
                }
                if card.tags.contains(term) || card.platforms.contains(term) || card.media.contains(term) || card.apps.contains(term) {
                    score += 12
                    matchedToken = true
                }
                if titleLower.contains(term.replacingOccurrences(of: "_", with: " ")) || titleLower.contains(term) {
                    score += 10
                    matchedToken = true
                }
                if summaryLower.contains(term.replacingOccurrences(of: "_", with: " ")) {
                    score += 6
                    matchedToken = true
                }
                if !matchedToken && bodyLower.contains(term.replacingOccurrences(of: "_", with: " ")) {
                    score += 2
                    matchedToken = true
                }
            }
        }
        return score
    }
}
