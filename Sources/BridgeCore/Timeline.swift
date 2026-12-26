import Foundation

/// Turns a simple list of clips, titles and audio into FCPXML, with the same parts the editor uses.
public enum TimelineBuilder {
    public static func build(_ spec: Arguments, probe: @escaping (URL) throws -> MediaInfo = MediaInfo.probe) throws -> (xml: String, summary: String) {
        let fps = spec.optionalDouble("fps") ?? 30
        guard let rate = FrameRate.nearest(to: fps) else {
            throw BridgeError("fps \(fps) is not supported. Use 23.976, 24, 25, 29.97, 30, 50, 59.94 or 60.")
        }
        let clips = spec.list("clips")
        guard !clips.isEmpty else { throw BridgeError("A timeline needs at least one clip.") }
        let timeline = try empty(name: try spec.string("name"), event: spec.optionalString("event"), rate: rate,
                                 width: Int(spec.optionalDouble("width") ?? 1920), height: Int(spec.optionalDouble("height") ?? 1080))
        let editor = TimelineEditor(timeline, probe: probe)

        // Each part becomes an edit; errors name the field it came from.
        func run(_ field: String, _ verb: String, _ change: (Int, JSON) throws -> JSON) throws {
            for (index, item) in (spec.raw[field] as? [JSON] ?? []).enumerated() {
                var edit = try change(index, item)
                edit["do"] = verb
                do { try editor.apply([Arguments(edit)]) } catch {
                    throw BridgeError("\(error)".replacingOccurrences(of: "edits[0] \(verb)", with: "\(field)[\(index)]"))
                }
            }
        }
        try run("clips", "insert") { index, clip in clip.merging(["new_id": "clip \(index)"]) { $1 } }
        try run("titles", "connect") { _, title in title }
        try run("connected", "connect") { _, clip in clip }
        try run("audio", "connect") { _, clip in clip.merging(["sound_only": true, "at": clip["at"] ?? 0]) { $1 } }
        try run("captions", "connect") { _, line in
            var line = line
            line["caption"] = line.removeValue(forKey: "text")
            return line
        }
        // Last, because they need the clips on both sides to be final.
        try run("transitions", "transition") { index, transition in
            var transition = transition
            guard let after = (transition.removeValue(forKey: "after_clip") as? NSNumber)?.intValue, clips.indices.contains(after) else {
                throw BridgeError("transitions[\(index)]: after_clip is the number of a clip, counting from 0.")
            }
            transition["after"] = "clip \(after)"
            return transition
        }
        try run("markers", "marker") { _, marker in marker }

        let xml = String(decoding: FCPXML.data(timeline.document, tidy: true), as: UTF8.self)
        // Read the finished document again, so the ids are the ones fcp_timeline_edit will see.
        return (xml, try TimelineDocument(try XMLDocument(xmlString: xml)).summary())
    }

    private static func empty(name: String, event: String?, rate: FrameRate, width: Int, height: Int) throws -> TimelineDocument {
        let format = XMLElement("format", ["id": "r1", "width": "\(width)", "height": "\(height)", "frameDuration": "\(rate.numerator)/\(rate.denominator)s", "colorSpace": "1-1-1 (Rec. 709)"])
        if width == 1920, height == 1080 { format.set("name", "FFVideoFormat1080p\(rate.label)") }
        let sequence = XMLElement("sequence", ["format": "r1", "duration": "0s", "tcStart": "0s", "tcFormat": "NDF"], children: [XMLElement(name: "spine")])
        let project = XMLElement("project", ["name": name], children: [sequence])
        let root = XMLElement("fcpxml", ["version": "1.13"], children: [
            XMLElement("resources", children: [format]),
            XMLElement("library", children: [XMLElement("event", ["name": event ?? name], children: [project])]),
        ])
        return try TimelineDocument(XMLDocument(rootElement: root))
    }
}

public struct Color {
    public let components: [Double]
    public init(hex: String) throws {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = Int(digits, radix: 16) else { throw BridgeError("'\(hex)' is not a colour like #FF8800.") }
        components = [16, 8, 0].map { Double((value >> $0) & 0xFF) / 255 }
    }
}
