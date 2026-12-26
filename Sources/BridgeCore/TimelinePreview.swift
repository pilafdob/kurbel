import AVFoundation
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws frames of a timeline without Final Cut Pro: the right footage at the right moment, placed, cropped, scaled and
/// faded. It is a draft. What it cannot draw it lists in `omitted`, so nobody mistakes it for the finished picture.
final class TimelinePreview {
    private let timeline: TimelineDocument
    private let size: CGSize
    /// Preview pixels per timeline pixel.
    private let zoom: CGFloat
    private var generators: [URL: AVAssetImageGenerator] = [:]
    private var stills: [URL: CGImage] = [:]
    private(set) var omitted: Set<String> = []

    init(_ timeline: TimelineDocument, width: Int = 960) {
        self.timeline = timeline
        let format = timeline.resourcesByID[timeline.sequence.value("format") ?? ""]
        let full = CGSize(width: format?.value("width").flatMap(Double.init) ?? 1920, height: format?.value("height").flatMap(Double.init) ?? 1080)
        zoom = CGFloat(width) / max(full.width, full.height)
        size = CGSize(width: (full.width * zoom).rounded(), height: (full.height * zoom).rounded())
    }

    /// The frame at a timeline time, in seconds from its start.
    func frame(at seconds: Double) throws -> CGImage {
        try canvas { context in
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
            try draw(timeline.spine, at: seconds + timeline.origin.seconds, in: context)
        }
    }

    func jpeg(at seconds: Double) throws -> Data {
        let data = NSMutableData()
        guard let sink = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw BridgeError("Could not encode a frame.") }
        CGImageDestinationAddImage(sink, try frame(at: seconds), [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(sink) else { throw BridgeError("Could not encode a frame.") }
        return data as Data
    }

    private func canvas(_ draw: (CGContext) throws -> Void) throws -> CGImage {
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.coreMedia709)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw BridgeError("Could not draw a frame.") }
        try draw(context)
        guard let image = context.makeImage() else { throw BridgeError("Could not draw a frame.") }
        return image
    }

    // MARK: Which items show

    /// Draws what a storyline shows at a time in its own coordinates.
    private func draw(_ storyline: XMLElement, at time: Double, in context: CGContext) throws {
        let items = TimelineDocument.items(storyline)
        func start(_ item: XMLElement) -> Double { item.time("offset")?.seconds ?? 0 }
        func end(_ item: XMLElement) -> Double { start(item) + timeline.duration(item).seconds }
        let clips = items.filter { $0.tag != "transition" }
        let main = clips.first { start($0) <= time + 1e-6 && time + 1e-6 < end($0) }

        var under: [(Int, XMLElement, Double)] = [], over: [(Int, XMLElement, Double)] = []
        for clip in clips {
            for child in TimelineDocument.connected(clip) {
                let from = start(clip) + start(child) - (clip.time("start")?.seconds ?? 0), lane = Int(child.value("lane") ?? "") ?? 1
                if lane < 0 { under.append((lane, child, time - from)) } else { over.append((lane, child, time - from)) }
            }
        }
        for (_, child, since) in under.sorted(by: { $0.0 < $1.0 }) { try drawConnected(child, since: since, in: context) }
        if let index = items.firstIndex(where: { $0.tag == "transition" && start($0) <= time && time < end($0) }) {
            // Every transition is shown as a dissolve between the footage it uses.
            let transition = items[index], name = transition.value("name") ?? "transition"
            if name != "Cross Dissolve" { omitted.insert("transition \(name), shown as a dissolve") }
            let progress = (time - start(transition)) / timeline.duration(transition).seconds
            if index > 0 { try draw(items[index - 1], since: time - start(items[index - 1]), opacity: index + 1 < items.count ? 1 : 1 - progress, in: context) }
            if index + 1 < items.count { try draw(items[index + 1], since: time - start(items[index + 1]), opacity: progress, in: context) }
        } else if let main {
            try draw(main, since: time - start(main), opacity: 1, in: context)
        }
        for (_, child, since) in over.sorted(by: { $0.0 < $1.0 }) { try drawConnected(child, since: since, in: context) }
    }

    private func drawConnected(_ item: XMLElement, since: Double, in context: CGContext) throws {
        if item.tag == "spine" { return since >= 0 ? try draw(item, at: since, in: context) : () }
        guard since >= -1e-6, since < timeline.duration(item).seconds - 1e-6 else { return }
        try draw(item, since: since, opacity: 1, in: context)
    }

    // MARK: One item

    private func draw(_ item: XMLElement, since: Double, opacity: Double, in context: CGContext) throws {
        guard item.value("enabled") != "0", item.value("srcEnable") != "audio", item.tag != "gap" else { return }
        guard let picture = try picture(item, since: since) else { return }
        for filter in item.elements where filter.tag.hasPrefix("filter-video") && filter.value("enabled") != "0" { omitted.insert("effect \(filter.value("name") ?? "mask")") }

        let transform = item.first("adjust-transform").flatMap { $0.value("enabled") == "0" ? nil : $0 }
        let position = values(transform, "position", since: since, of: item) ?? [0, 0], scale = values(transform, "scale", since: since, of: item) ?? [1, 1]
        let rotation = values(transform, "rotation", since: since, of: item)?.first ?? 0
        let blend = item.first("adjust-blend")
        if let mode = blend?.value("mode"), !mode.hasPrefix("0") { omitted.insert("blend mode \(mode)") }
        let shown = opacity * (values(blend, "amount", since: since, of: item)?.first ?? 1) * fade(blend, since: since, of: item)

        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(max(0, min(1, shown)))
        // FCPXML gives positions in percent of the frame height, from the centre, with y up like Core Graphics.
        context.translateBy(x: size.width / 2 + position[0] / 100 * size.height, y: size.height / 2 + position[1] / 100 * size.height)
        context.rotate(by: rotation * .pi / 180)
        context.scaleBy(x: scale[0], y: scale.count > 1 ? scale[1] : scale[0])

        var box = fitted(picture, item)
        if let crop = item.first("adjust-crop"), crop.value("enabled") != "0", let rects = Optional(crop.elements.filter { $0.tag.hasSuffix("-rect") }), !rects.isEmpty {
            func inner(_ rect: XMLElement) -> CGRect {
                func edge(_ name: String) -> CGFloat { CGFloat(Double(rect.value(name) ?? "0") ?? 0) / 100 * box.height }
                return CGRect(x: box.minX + edge("left"), y: box.minY + edge("bottom"), width: box.width - edge("left") - edge("right"), height: box.height - edge("top") - edge("bottom"))
            }
            let mode = crop.value("mode") ?? "trim", chosen = rects.filter { $0.tag == mode + "-rect" }
            if var part = chosen.first.map(inner) {
                if mode == "pan", chosen.count > 1 {
                    let end = inner(chosen[1]), way = since / max(0.001, timeline.duration(item).seconds)
                    part = CGRect(x: part.minX + (end.minX - part.minX) * way, y: part.minY + (end.minY - part.minY) * way,
                                  width: part.width + (end.width - part.width) * way, height: part.height + (end.height - part.height) * way)
                }
                if mode != "trim", part.width > 0, part.height > 0 {
                    let grow = max(size.width / part.width, size.height / part.height)
                    box = CGRect(x: (box.minX - part.midX) * grow, y: (box.minY - part.midY) * grow, width: box.width * grow, height: box.height * grow)
                    part = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
                }
                context.clip(to: part)
            }
        }
        context.draw(picture, in: box)
    }

    /// Footage is fitted into the frame unless the clip says otherwise. Titles and nested timelines already have its size.
    private func fitted(_ picture: CGImage, _ item: XMLElement) -> CGRect {
        let width = CGFloat(picture.width), height = CGFloat(picture.height)
        let factor: CGFloat = switch item.first("adjust-conform")?.value("type") {
        case "fill": max(size.width / width, size.height / height)
        case "none": originalWidth(item).map { $0 * zoom / width } ?? 1
        default: min(size.width / width, size.height / height)
        }
        return CGRect(x: -width * factor / 2, y: -height * factor / 2, width: width * factor, height: height * factor)
    }
    private func originalWidth(_ item: XMLElement) -> CGFloat? {
        timeline.resource(item)?.value("format").flatMap { timeline.resourcesByID[$0]?.value("width") }.flatMap(Double.init).map { CGFloat($0) }
    }

    /// The value of an adjustment at a moment, between its keyframes if it has any.
    private func values(_ adjust: XMLElement?, _ name: String, since: Double, of item: XMLElement) -> [Double]? {
        func numbers(_ text: String?) -> [Double]? { text.map { $0.split(separator: " ").compactMap { Double($0) } }.flatMap { $0.isEmpty ? nil : $0 } }
        guard let adjust else { return nil }
        let keys = (adjust.elements(forName: "param").first { $0.value("name") == name }?.first("keyframeAnimation")?.elements(forName: "keyframe") ?? [])
            .compactMap { key in key.time("time").flatMap { time in numbers(key.value("value")).map { (time.seconds, $0) } } }
        guard let first = keys.first, let last = keys.last else { return numbers(adjust.value(name)) }
        let now = (item.time("start")?.seconds ?? 0) + since
        if now <= first.0 { return first.1 }
        guard let next = keys.firstIndex(where: { $0.0 > now }) else { return last.1 }
        let (a, b) = (keys[next - 1], keys[next]), way = (now - a.0) / (b.0 - a.0)
        return zip(a.1, b.1).map { $0 + ($1 - $0) * way }
    }

    private func fade(_ blend: XMLElement?, since: Double, of item: XMLElement) -> Double {
        let parameter = blend?.elements(forName: "param").first { $0.value("name") == "amount" }
        var out = 1.0
        if let length = parameter?.first("fadeIn")?.time("duration")?.seconds, length > 0 { out *= min(1, since / length) }
        if let length = parameter?.first("fadeOut")?.time("duration")?.seconds, length > 0 { out *= min(1, (timeline.duration(item).seconds - since) / length) }
        return max(0, out)
    }

    // MARK: Pictures

    private func picture(_ item: XMLElement, since: Double) throws -> CGImage? {
        let local = (item.time("start") ?? .zero).seconds + since, source = timeline.resource(item)
        switch item.tag {
        case "title", "caption":
            if item.tag == "title" { omitted.insert("title design and animation: only the words are drawn") }
            return try words(item)
        case "ref-clip":
            guard let sequence = source?.first("sequence"), let spine = sequence.first("spine") else { return nil }
            let media = TimelineDocument.mediaTime(item, at: rounded(local))
            return try canvas { try draw(spine, at: media + (TimelineDocument.items(spine).first?.time("offset")?.seconds ?? 0) - (sequence.time("tcStart")?.seconds ?? 0), in: $0) }
        case "clip", "sync-clip":
            let inside = item.elements.filter { (FCPXML.story.contains($0.tag) || $0.tag == "spine") && ($0.value("lane") ?? "0") == "0" }
            let media = TimelineDocument.mediaTime(item, at: rounded(local))
            return try canvas { context in
                for part in inside {
                    let since = media - (part.time("offset")?.seconds ?? 0)
                    if part.tag == "spine" { try draw(part, at: since, in: context) } else if since >= 0 { try draw(part, since: since, opacity: 1, in: context) }
                }
            }
        case "asset-clip", "video":
            guard let source, source.tag == "asset" else {
                omitted.insert("generator \(item.value("name") ?? "")")
                return nil
            }
            guard source.value("hasVideo") == "1" else { return nil }
            guard let file = timeline.file(item), FileManager.default.fileExists(atPath: file.path) else {
                omitted.insert("missing file \(timeline.file(item)?.lastPathComponent ?? "?")")
                return nil
            }
            if source.time("duration") == .zero { return still(file) }
            return try movie(file, at: TimelineDocument.mediaTime(item, at: rounded(local)) - (source.time("start") ?? .zero).seconds)
        default:
            omitted.insert("\(TimelineDocument.kind(item, source)) \(item.value("name") ?? "")")
            return nil
        }
    }

    private func rounded(_ seconds: Double) -> Time { Time(Int((seconds * 720_000).rounded()), 720_000) }

    private func still(_ file: URL) -> CGImage? {
        if let known = stills[file] { return known }
        let options: JSON = [kCGImageSourceCreateThumbnailFromImageAlways as String: true, kCGImageSourceCreateThumbnailWithTransform as String: true,
                             kCGImageSourceThumbnailMaxPixelSize as String: Int(max(size.width, size.height)) * 2]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        stills[file] = image
        return image
    }

    private func movie(_ file: URL, at seconds: Double) throws -> CGImage {
        let generator = generators[file] ?? {
            let new = AVAssetImageGenerator(asset: AVURLAsset(url: file))
            new.appliesPreferredTrackTransform = true
            new.maximumSize = CGSize(width: max(size.width, size.height) * 2, height: max(size.width, size.height) * 2)
            new.requestedTimeToleranceBefore = .zero; new.requestedTimeToleranceAfter = .zero
            generators[file] = new
            return new
        }()
        // The middle of a frame, so that rounding never picks its neighbour.
        let time = CMTime(seconds: max(0, seconds) + timeline.rate.frame.seconds / 2, preferredTimescale: 720_000)
        return try waitFor {
            let length = try await generator.asset.load(.duration)
            return try await generator.image(at: min(time, length - CMTime(value: 1, timescale: 100))).image
        }
    }

    private func words(_ item: XMLElement) throws -> CGImage {
        let caption = item.tag == "caption", text = NSMutableAttributedString()
        for line in item.elements(forName: "text") {
            if text.length > 0 { text.append(NSAttributedString(string: "\n")) }
            let runs = line.elements(forName: "text-style")
            for run in runs.isEmpty ? [line] : runs {
                let style = item.elements(forName: "text-style-def").first { $0.value("id") == run.value("ref") }?.first("text-style")
                let points = (caption ? 48 : Double(style?.value("fontSize") ?? "") ?? 72) * zoom
                let font = CTFontCreateWithName((caption ? "Helvetica" : style?.value("font") ?? "Helvetica Neue") as CFString, points, nil)
                let parts = (style?.value("fontColor") ?? "1 1 1 1").split(separator: " ").compactMap { Double($0) }
                let color = CGColor(srgbRed: parts.first ?? 1, green: parts.count > 1 ? parts[1] : 1, blue: parts.count > 2 ? parts[2] : 1, alpha: 1)
                text.append(NSAttributedString(string: run.stringValue ?? "", attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color]))
            }
        }
        var centre = CTTextAlignment.center
        let style = withUnsafePointer(to: &centre) { CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: $0)], 1) }
        text.addAttribute(.init(kCTParagraphStyleAttributeName as String), value: style, range: NSRange(location: 0, length: text.length))
        return try canvas { context in
            let setter = CTFramesetterCreateWithAttributedString(text)
            let needed = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: size.width * 0.9, height: size.height), nil)
            let box = CGRect(x: size.width * 0.05, y: caption ? size.height * 0.06 : (size.height - needed.height) / 2, width: size.width * 0.9, height: needed.height + 2)
            CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box, transform: nil), nil), context)
        }
    }
}
