import CoreGraphics
import CoreText
import Foundation

/// Lines of a title or caption, as Core Text would set them.
enum TitleText {
    /// `scale` turns points into pixels.
    static func lines(_ item: XMLElement, scale: Double) -> [CTLine] {
        let caption = item.tag == "caption"
        return item.elements(forName: "text").flatMap { block -> [CTLine] in
            let whole = NSMutableAttributedString(), runs = block.elements(forName: "text-style")
            for run in runs.isEmpty ? [block] : runs {
                let style = item.elements(forName: "text-style-def").first { $0.value("id") == run.value("ref") }?.first("text-style")
                let points = (caption ? 48 : Double(style?.value("fontSize") ?? "") ?? 72) * scale
                var wanted: [CFString: Any] = [kCTFontFamilyNameAttribute: caption ? "Helvetica" : style?.value("font") ?? "Helvetica Neue"]
                if let face = style?.value("fontFace"), !face.isEmpty { wanted[kCTFontStyleNameAttribute] = face }
                let font = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(wanted as CFDictionary), points, nil)
                let parts = (style?.value("fontColor") ?? "1 1 1 1").split(separator: " ").compactMap { Double($0) }
                let color = CGColor(srgbRed: parts.first ?? 1, green: parts.count > 1 ? parts[1] : 1, blue: parts.count > 2 ? parts[2] : 1, alpha: 1)
                whole.append(NSAttributedString(string: run.stringValue ?? "", attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color]))
            }
            // Runs can hold line breaks.
            var lines: [CTLine] = [], rest = whole as NSAttributedString
            while true {
                let end = (rest.string as NSString).rangeOfCharacter(from: .newlines)
                guard end.location != NSNotFound else { break }
                lines.append(CTLineCreateWithAttributedString(rest.attributedSubstring(from: NSRange(location: 0, length: end.location))))
                rest = rest.attributedSubstring(from: NSRange(location: NSMaxRange(end), length: rest.length - NSMaxRange(end)))
            }
            return lines + [CTLineCreateWithAttributedString(rest)]
        }
    }
}

extension TimelineDocument {
    /// The size of the project's picture.
    var frameSize: CGSize { formatSize(sequence.value("format")) ?? CGSize(width: 1920, height: 1080) }
    /// The size of a clip's own footage, if it is known.
    func pictureSize(_ item: XMLElement) -> CGSize? { ["asset-clip", "video"].contains(item.tag) ? formatSize(resource(item)?.value("format")) : nil }

    private func formatSize(_ id: String?) -> CGSize? {
        guard let format = id.flatMap({ resourcesByID[$0] }), let width = format.value("width").flatMap(Double.init), let height = format.value("height").flatMap(Double.init), width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// Finds what almost always is a mistake and otherwise shows only after an export.
enum TimelineCheck {
    static func warnings(_ xml: String) throws -> [String] { warnings(try TimelineDocument(try XMLDocument(xmlString: xml))) }

    static func warnings(_ timeline: TimelineDocument) -> [String] {
        let frame = timeline.frameSize, story = TimelineDocument.items(timeline.spine)
        var found: [String] = []
        for item in story {
            if let text = empty(item, timeline, frame) { found.append(text) }
            for title in [item] + TimelineDocument.connected(item) where title.tag == "title" { if timeline.resource(title)?.value("name") == "Basic Title", let text = wide(title, frame) { found.append(text) } }
        }
        return found
    }

    /// Black areas around a clip of the main story. Smaller pictures on top are usually meant that way.
    private static func empty(_ item: XMLElement, _ timeline: TimelineDocument, _ frame: CGSize) -> String? {
        guard let picture = timeline.pictureSize(item), item.value("srcEnable") != "audio" else { return nil }
        let transform = item.first("adjust-transform")
        guard transform?.value("rotation").map({ $0 == "0" }) ?? true, !(transform?.elements(forName: "param").contains { $0.first("keyframeAnimation") != nil } ?? false) else { return nil }
        func pair(_ name: String, _ usual: Double) -> [Double] {
            let numbers = (transform?.value(name) ?? "").split(separator: " ").compactMap { Double($0) }
            return numbers.count == 2 ? numbers : [usual, usual]
        }
        let scale = pair("scale", 1), shift = pair("position", 0).map { $0 / 100 * frame.height }, fitted = min(frame.width / picture.width, frame.height / picture.height)
        let shown = CGRect(x: shift[0] - picture.width * fitted * scale[0] / 2, y: shift[1] - picture.height * fitted * scale[1] / 2, width: picture.width * fitted * scale[0], height: picture.height * fitted * scale[1])
        let whole = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height), covered = shown.intersection(whole)
        let part = 1 - (covered.isNull ? 0 : covered.width * covered.height) / (whole.width * whole.height)
        guard part > 0.02 else { return nil }
        let name = item.value("name") ?? "clip", room = [shown.width - whole.width, shown.height - whole.height].map { $0 / 2 / frame.height * 100 }
        let advice = room.contains { $0 < -0.5 } ? "Use fit: fill to cover the frame." : "At this scale, position can go up to \(Int(max(0, room[0]))) to the side and \(Int(max(0, room[1]))) up or down."
        return "\(name) leaves \(Int((part * 100).rounded())) percent of the picture black. \(advice)"
    }

    private static func wide(_ title: XMLElement, _ frame: CGSize) -> String? {
        // Only for Basic Title; other templates place their text themselves.
        let scale = (title.first("adjust-transform")?.value("scale") ?? "1").split(separator: " ").first.flatMap { Double($0) } ?? 1
        let width = TitleText.lines(title, scale: frame.height / 1080).map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0
        guard width * scale > frame.width * 0.95 else { return nil }
        let size = title.elements(forName: "text-style-def").first?.first("text-style")?.value("fontSize").flatMap(Double.init) ?? 72
        let words = title.elements(forName: "text").map { $0.stringValue ?? "" }.joined(separator: " ").replacingOccurrences(of: "\n", with: " ").prefix(40)
        return "The title \"\(words)\" is \(Int(width * scale / frame.width * 100)) percent as wide as the picture. Titles don't wrap: break the line, or use a size of about \(Int(size * frame.width * 0.85 / (width * scale)))."
    }
}
