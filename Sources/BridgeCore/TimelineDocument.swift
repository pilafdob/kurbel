import Foundation

/// One project inside an FCPXML document, opened for reading or editing. Works on the XML itself, so anything it does
/// not know is kept exactly as Final Cut Pro wrote it.
final class TimelineDocument {
    let document: XMLDocument
    let resources: XMLElement
    let project: XMLElement, sequence: XMLElement, spine: XMLElement
    let rate: FrameRate
    /// Ids given to clips when the document was opened. They depend on the clip's media, name, source position and text,
    /// so they survive moves and unrelated edits, and stop matching once the clip itself changed.
    private(set) var ids: [ObjectIdentifier: String] = [:]
    private(set) var byID: [String: XMLElement] = [:]

    // MARK: Opening

    static func projects(in document: XMLDocument) -> [(event: String?, name: String, element: XMLElement)] {
        (document.rootElement()?.descendants ?? []).filter { $0.tag == "project" }.map {
            (($0.parent as? XMLElement).flatMap { $0.tag == "event" ? $0.value("name") : nil }, $0.value("name") ?? "Untitled", $0)
        }
    }

    init(_ document: XMLDocument, project wanted: String? = nil) throws {
        let all = Self.projects(in: document)
        let list = all.map { "\($0.event.map { $0 + "/" } ?? "")\($0.name)" }
        guard !all.isEmpty else { throw BridgeError("There is no project in this document, only clips or events.") }
        let matches = wanted == nil ? all : all.filter { $0.name == wanted || "\($0.event ?? "")/\($0.name)" == wanted }
        guard matches.count == 1 else {
            throw BridgeError((matches.isEmpty ? "No project is called '\(wanted ?? "")'." : "There are several projects, so give 'project'.") + " Projects: \(list.joined(separator: ", ")).")
        }
        project = matches[0].element
        guard let resources = document.rootElement()?.first("resources"), let sequence = project.first("sequence"), let spine = sequence.first("spine") else {
            throw BridgeError("The project '\(matches[0].name)' has no timeline.")
        }
        self.document = document; self.resources = resources; self.sequence = sequence; self.spine = spine
        let format = resources.elements.first { $0.value("id") == sequence.value("format") }
        guard let frame = format?.time("frameDuration"), let rate = FrameRate(frameDuration: frame) else {
            throw BridgeError("The project does not state its frame rate, so its cuts cannot be placed exactly.")
        }
        self.rate = rate
        assignIDs()
    }

    // MARK: Structure

    /// Clips and transitions of a storyline, in order.
    static func items(_ storyline: XMLElement) -> [XMLElement] { storyline.elements.filter { FCPXML.story.contains($0.tag) } }
    static func connected(_ clip: XMLElement) -> [XMLElement] {
        // Children without a lane are a container's own content, not something connected to it.
        clip.elements.filter { FCPXML.anchored.contains($0.tag) && ($0.value("lane") ?? "0") != "0" }
    }

    /// Every item of the project: the story first to last, each followed by what is connected to it.
    private func walk(_ body: (_ item: XMLElement, _ start: Time, _ depth: Int) -> Void) {
        func visit(_ item: XMLElement, _ start: Time, _ depth: Int) {
            body(item, start, depth)
            if item.tag == "spine" { Self.items(item).forEach { visit($0, start + ($0.time("offset") ?? .zero), depth + 1) }; return }
            for child in Self.connected(item) { visit(child, start + (child.time("offset") ?? .zero) - (item.time("start") ?? .zero), depth + 1) }
        }
        // Offsets count from the project's start timecode, which is not always zero.
        let origin = self.origin
        var position = Time.zero
        for item in Self.items(spine) {
            let start = item.time("offset").map { $0 - origin } ?? position
            visit(item, start, 0)
            if item.tag != "transition" { position = start + duration(item) }
        }
    }

    var origin: Time { Self.items(spine).first { $0.tag != "transition" }?.time("offset") ?? sequence.time("tcStart") ?? .zero }

    private(set) lazy var resourcesByID: [String: XMLElement] = index()
    private func index() -> [String: XMLElement] {
        Dictionary(resources.elements.compactMap { item in item.value("id").map { ($0, item) } }) { first, _ in first }
    }
    func resource(_ item: XMLElement) -> XMLElement? { item.value("ref").flatMap { resourcesByID[$0] } }
    func add(resource: XMLElement) { resources.addChild(resource); resourcesByID = index() }

    func duration(_ item: XMLElement) -> Time {
        // An audition is as long as its chosen clip, which comes first.
        if item.tag == "audition" { return item.elements.first.map(duration) ?? .zero }
        return item.time("duration") ?? resource(item)?.time("duration") ?? .zero
    }

    func file(_ item: XMLElement) -> URL? {
        let source = resource(item) ?? item.elements.lazy.filter { ["video", "audio", "asset-clip"].contains($0.tag) }.compactMap(resource).first
        guard source?.tag == "asset" else { return nil }
        let copies = source?.elements(forName: "media-rep") ?? []
        return (copies.first { $0.value("kind") != "proxy-media" } ?? copies.first)?.value("src").flatMap(URL.init(string:))
    }

    // MARK: Ids

    static func kind(_ item: XMLElement, _ source: XMLElement?) -> String {
        switch item.tag {
        case "asset-clip", "clip": return "clip"
        case "ref-clip": return "compound"
        case "mc-clip": return "multicam"
        case "sync-clip": return "synchronized"
        case "spine": return "storyline"
        case "video": return source?.tag == "effect" ? "generator" : source?.time("duration") == .zero ? "still" : "clip"
        default: return item.tag
        }
    }

    static func text(_ item: XMLElement) -> [String] {
        item.elements(forName: "text").map { text in
            let runs = text.elements(forName: "text-style")
            return runs.isEmpty ? text.stringValue ?? "" : runs.map { $0.stringValue ?? "" }.joined()
        }
    }

    private func assignIDs() {
        var used: [String: Int] = [:], last = ""
        walk { item, _, _ in
            var facts = [item.tag, item.value("name") ?? "", (item.time("start") ?? .zero).description, self.file(item)?.lastPathComponent ?? self.resource(item)?.value("uid") ?? ""]
            facts += Self.text(item)
            if item.tag == "transition" { facts = ["transition", last] } else if item.tag != "spine" { last = facts.joined(separator: "|") }
            if item.tag == "spine" { facts = ["spine"] + Self.items(item).map { $0.value("name") ?? "" } }
            // FNV-1a: short, and the same in every process.
            let hash = facts.joined(separator: "|").utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            let base = (item.tag == "transition" ? "x" : String(Self.kind(item, self.resource(item)).prefix(1))) + String(format: "%05x", hash & 0xFFFFF)
            used[base, default: 0] += 1
            let id = used[base]! == 1 ? base : "\(base)-\(used[base]!)"
            self.ids[ObjectIdentifier(item)] = id
            self.byID[id] = item
        }
    }

    func name(id: String, _ item: XMLElement) { ids[ObjectIdentifier(item)] = id; byID[id] = item }

    func item(_ id: String) throws -> XMLElement {
        guard let item = byID[id], item.rootDocument === document else {
            throw BridgeError("No clip has the id '\(id)'. Ids change when a clip is changed, so read the timeline again with fcp_timeline_read.")
        }
        return item
    }

    // MARK: Speed

    /// Pairs of clip time and media time, when the clip is retimed.
    static func speedPoints(_ item: XMLElement) -> [(time: Time, value: Time)] {
        (item.first("timeMap")?.elements(forName: "timept") ?? []).compactMap { point in
            guard let time = point.time("time"), let value = point.time("value") else { return nil }
            return (time, value)
        }
    }

    /// Media speed: 1 is normal, 2 twice as fast, -1 backwards. Nil when it varies.
    static func speed(_ item: XMLElement) -> Double? {
        let points = speedPoints(item)
        guard let first = points.first, let last = points.last, points.count > 1 else { return 1 }
        guard points.count == 2, last.time > first.time else { return nil }
        return (last.value - first.value).seconds / (last.time - first.time).seconds
    }

    /// The media time shown at a moment of the clip's own time.
    static func mediaTime(_ item: XMLElement, at time: Time) -> Double {
        let points = speedPoints(item)
        guard points.count > 1, let after = points.firstIndex(where: { $0.time >= time }) ?? points.indices.last else { return time.seconds }
        let b = points[max(1, after)], a = points[max(1, after) - 1]
        guard b.time > a.time else { return a.value.seconds }
        return a.value.seconds + (time - a.time).seconds / (b.time - a.time).seconds * (b.value - a.value).seconds
    }

    /// The stretch of the clip's own time that has media behind it. Nil when there is no limit (stills, titles) or it is unknown.
    func available(_ item: XMLElement) -> ClosedRange<Time>? {
        let points = Self.speedPoints(item)
        if let first = points.first, let last = points.last, last.time > first.time { return first.time...last.time }
        guard let source = resource(item) else { return nil }
        let media = source.tag == "media" ? source.elements.first : source
        guard ["asset", "sequence", "multicam"].contains(media?.tag ?? ""), let length = media?.time("duration"), length > .zero else { return nil }
        let start = media?.time(source.tag == "media" ? "tcStart" : "start") ?? .zero
        return start...(start + length)
    }

    // MARK: Summary

    /// One line per item, so that a long timeline stays readable: the story in order, connected items indented below it.
    func summary(from: Double? = nil, to: Double? = nil, limit: Int = 300) -> String {
        var lines: [String] = [], left = 0
        walk { item, start, depth in
            let end = item.tag == "spine" ? start + Self.items(item).filter { $0.tag != "transition" }.reduce(.zero) { $0 + self.duration($1) } : start + self.duration(item)
            guard end.seconds >= from ?? 0, start.seconds <= to ?? .infinity else { return }
            guard lines.count < limit else { left += 1; return }
            lines.append(String(repeating: "  ", count: depth) + Self.line(self.describe(item, start: start, end: end)))
        }
        let format = resourcesByID[sequence.value("format") ?? ""]
        var head: JSON = ["project": project.value("name") ?? "", "duration": (sequence.time("duration") ?? .zero).shown, "fps": (1000 * Double(rate.denominator) / Double(rate.numerator)).rounded() / 1000]
        if let width = format?.value("width"), let height = format?.value("height") { head["size"] = "\(width)x\(height)" }
        if let event = (project.parent as? XMLElement)?.value("name") { head["event"] = event }
        var out = [Self.line(head)] + lines
        if left > 0 { out.append("\(left) more items. Use from and to (seconds) to read the rest.") }
        return out.joined(separator: "\n")
    }

    /// Compact JSON with the keys in a fixed, readable order.
    private static func line(_ values: JSON) -> String {
        let order = ["project", "id", "kind", "name", "text", "at", "duration", "in", "file", "lane"]
        let keys = order.filter { values[$0] != nil } + values.keys.filter { !order.contains($0) }.sorted()
        func text(_ value: Any) -> String {
            if let value = value as? Double { return value == value.rounded() ? "\(Int(value))" : "\(value)" }
            if let list = value as? [JSON] { return "[" + list.map(line).joined(separator: ", ") + "]" }
            let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            return data.map { String(decoding: $0, as: UTF8.self) } ?? "null"
        }
        return "{" + keys.map { "\"\($0)\": \(text(values[$0]!))" }.joined(separator: ", ") + "}"
    }

    private func describe(_ item: XMLElement, start: Time, end: Time) -> JSON {
        let source = resource(item), local = item.time("start") ?? .zero
        var out: JSON = ["id": ids[ObjectIdentifier(item)] ?? "", "kind": Self.kind(item, source), "at": start.shown, "duration": (end - start).shown]
        if let name = item.value("name") ?? source?.value("name") { out["name"] = name }
        if let lane = item.value("lane").flatMap(Int.init), lane != 0 { out["lane"] = lane }
        if item.value("enabled") == "0" { out["enabled"] = false }
        if item.tag == "transition" {
            out["effect"] = out["name"]; out["name"] = nil
            return out
        }
        let text = Self.text(item)
        if !text.isEmpty { out["text"] = text.count == 1 ? text[0] : text }
        if let source, source.tag == "asset", let length = source.time("duration"), length > .zero {
            out["in"] = ((Self.mediaTime(item, at: local) - (source.time("start") ?? .zero).seconds) * 1000).rounded() / 1000
        }
        if let file = file(item) { out["file"] = file.lastPathComponent }
        if !Self.speedPoints(item).isEmpty { out["speed"] = Self.speed(item).map { ($0 * 1000).rounded() / 1000 as Any } ?? "varies" }
        for (key, tag, attribute) in [("volume", "adjust-volume", "amount"), ("opacity", "adjust-blend", "amount"), ("position", "adjust-transform", "position"),
                                      ("scale", "adjust-transform", "scale"), ("rotation", "adjust-transform", "rotation"), ("crop", "adjust-crop", "mode")] {
            guard let adjust = item.first(tag) else { continue }
            if let value = adjust.value(attribute) { out[key] = value }
            for part in adjust.elements(forName: "param") where part.value("name") == attribute {
                if let keys = part.first("keyframeAnimation")?.elements(forName: "keyframe") { out[key] = "animated " + keys.compactMap { $0.value("value") }.joined(separator: " > ") }
                if let fade = part.first("fadeIn")?.time("duration") { out["fade_in"] = fade.shown }
                if let fade = part.first("fadeOut")?.time("duration") { out["fade_out"] = fade.shown }
            }
        }
        let filters = item.elements.flatMap { $0.tag == "filter-video-mask" ? $0.elements(forName: "filter-video") : [$0] }
        let effects = filters.filter { ["filter-video", "filter-audio"].contains($0.tag) }.map(effectName)
        if !effects.isEmpty { out["effects"] = effects }
        if let role = item.value("role") ?? item.value("videoRole") { out["role"] = role }
        if let role = item.value("audioRole"), role != "dialogue" { out["audio_role"] = role }
        if item.tag == "title", let style = item.elements(forName: "text-style-def").first?.first("text-style") {
            if let size = style.value("fontSize").flatMap(Double.init) { out["size"] = size }
            if let font = style.value("font") { out["font"] = [font, style.value("fontFace") ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }
        }
        let markers = item.elements.filter { ["marker", "chapter-marker"].contains($0.tag) }.map { marker -> JSON in
            ["at": (start + (marker.time("start") ?? .zero) - local).shown, "text": marker.value("value") ?? "",
             "kind": marker.tag == "chapter-marker" ? "chapter" : marker.value("completed") == nil ? "marker" : "to-do"]
        }
        if !markers.isEmpty { out["markers"] = markers }
        let keywords = item.elements(forName: "keyword").compactMap { $0.value("value") }
        if !keywords.isEmpty { out["keywords"] = keywords.joined(separator: ",") }
        return out
    }
}

extension TimelineDocument {
    private func effectName(_ filter: XMLElement) -> String {
        let name = filter.value("name") ?? resource(filter)?.value("name") ?? "effect"
        // Values such as "Color Adjustments (Exposure 22)". A library lists every parameter, so zeros and inner ones are left out.
        let set = filter.elements(forName: "param").compactMap { part -> String? in
            guard let title = part.value("name"), title.first?.isUppercase == true, !["Control Range", "Mix"].contains(title) else { return nil }
            if let value = part.value("value"), value.count < 30, value.contains(where: { "123456789".contains($0) }) { return "\(title) \(value)" }
            return part.first("keyframeAnimation") == nil ? nil : "\(title) animated"
        }
        return name + (set.isEmpty ? "" : " (\(set.joined(separator: ", ")))") + (filter.value("enabled") == "0" ? " (off)" : "")
    }
}

/// Opens libraries and FCPXML files for the timeline tools.
enum TimelineSource {
    static func open(_ path: String) throws -> XMLDocument {
        let url = try Paths.existing(path)
        switch url.pathExtension {
        case "fcpbundle": return try FCPXML.load(try exported(url))
        case "fcpxml": return try FCPXML.load(url)
        case "fcpxmld":
            // The result is saved elsewhere, so links into the package must not depend on where the file is.
            let document = try FCPXML.load(url)
            for item in document.rootElement()?.descendants ?? [] {
                for key in ["src", "url"] {
                    guard let link = item.value(key), URL(string: link)?.scheme == nil, let whole = URL(string: link, relativeTo: url.appendingPathComponent("Info.fcpxml")) else { continue }
                    item.set(key, whole.absoluteString)
                }
            }
            return document
        default: throw BridgeError("Give a .fcpbundle library, .fcpxml or .fcpxmld, not \(url.lastPathComponent).")
        }
    }

    /// Exporting takes many seconds, so the result is kept until the library changes.
    private static func exported(_ library: URL) throws -> URL {
        let files = FileManager.default.enumerator(at: library, includingPropertiesForKeys: [.contentModificationDateKey])
        var newest = 0.0
        while let file = files?.nextObject() as? URL {
            // Only the databases say what is in the library; its media and caches can hold thousands of files.
            if ["Original Media", "Transcoded Media", "Render Files", "Analysis Files"].contains(file.lastPathComponent) { files?.skipDescendants(); continue }
            guard file.lastPathComponent.hasPrefix("CurrentVersion") else { continue }
            newest = max(newest, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
        }
        let folder = try Caches.folder("timelines")
        let key = "\(library.path)|\(newest)".utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        let output = folder.appendingPathComponent(String(format: "%016llx.fcpxml", key))
        if newest > 0, FileManager.default.fileExists(atPath: output.path) { return output }
        let fresh = folder.appendingPathComponent("\(UUID().uuidString).fcpxml")
        defer { try? FileManager.default.removeItem(at: fresh) }
        try FinalCut.export(library, to: fresh)
        _ = try? FileManager.default.replaceItemAt(output, withItemAt: fresh)
        return output
    }
}

enum Caches {
    /// A private folder in ~/Library/Caches/Kurbel. Files older than a week are removed.
    static func folder(_ name: String) throws -> URL {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/Kurbel/\(name)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for file in (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now
            if changed.timeIntervalSinceNow < -7 * 86400 { try? FileManager.default.removeItem(at: file) }
        }
        return url
    }
}
