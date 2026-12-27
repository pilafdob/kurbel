import Foundation

/// Making new clips, titles, captions and gaps, and the resources they refer to.
struct ItemFactory {
    static let basicTitle = ".../Titles.localized/Bumper:Opener.localized/Basic Title.localized/Basic Title.moti"
    /// Where still images, titles and gaps start in their own time. Final Cut Pro uses an hour, which leaves room to extend them.
    static let hour = Time(3600)

    let timeline: TimelineDocument
    let probe: (URL) throws -> MediaInfo
    private var rate: FrameRate { timeline.rate }

    // MARK: Resources

    func freshID() -> String {
        let used = Set((timeline.document.rootElement()?.descendants ?? []).compactMap { $0.value("id") })
        return (1...).lazy.map { "r\($0)" }.first { !used.contains($0) }!
    }

    func effect(uid: String, name: String) -> String {
        if let known = timeline.resources.elements(forName: "effect").first(where: { $0.value("uid") == uid }) { return known.value("id")! }
        let id = freshID()
        timeline.add(resource: XMLElement("effect", ["id": id, "name": name, "uid": uid]))
        return id
    }

    func format(width: Int, height: Int, rate: FrameRate?) -> String {
        let frame = rate.map { "\($0.numerator)/\($0.denominator)s" }
        let known = timeline.resources.elements(forName: "format").first {
            $0.value("width") == "\(width)" && $0.value("height") == "\(height)" && $0.time("frameDuration") == Time(frame) && $0.value("colorSpace") != "1-13-1"
        }
        if let known { return known.value("id")! }
        let element = XMLElement("format", ["id": freshID(), "width": "\(width)", "height": "\(height)"])
        if let rate {
            element.set("frameDuration", frame); element.set("colorSpace", "1-1-1 (Rec. 709)")
            if width == 1920, height == 1080, !rate.label.isEmpty { element.set("name", "FFVideoFormat1080p\(rate.label)") }
        } else {
            element.set("name", "FFVideoFormatRateUndefined")
        }
        timeline.add(resource: element)
        return element.value("id")!
    }

    func asset(_ url: URL) throws -> XMLElement {
        let known = timeline.resources.elements(forName: "asset").first { asset in
            asset.elements(forName: "media-rep").contains { $0.value("src").flatMap(URL.init(string:))?.standardizedFileURL.path == url.path }
        }
        if let known { return known }
        let info = try probe(url)
        let element = XMLElement("asset", ["name": url.deletingPathExtension().lastPathComponent,
                                           "start": info.isStill ? "0s" : rate.snap(info.startTimecode).description,
                                           // Rounded down: a clip must not reach past the last frame.
                                           "duration": info.isStill ? "0s" : Time(Int((info.duration * Double(rate.denominator) / Double(rate.numerator) + 0.01).rounded(.down)) * rate.numerator, rate.denominator).description])
        if info.hasVideo {
            element.set("hasVideo", "1")
            element.set("format", format(width: info.width, height: info.height, rate: info.isStill ? nil : FrameRate.nearest(to: info.fps, tolerance: 0.5) ?? rate))
        }
        if info.hasAudio {
            element.set("hasAudio", "1"); element.set("audioSources", "1")
            element.set("audioChannels", "\(info.audioChannels)"); element.set("audioRate", "\(info.audioRate)")
        }
        element.set("id", freshID())
        element.addChild(XMLElement("media-rep", ["kind": "original-media", "src": url.absoluteString]))
        timeline.add(resource: element)
        return element
    }

    // MARK: Items

    /// Exactly one of path, text, caption, generator or gap says what the item is.
    static let sources = ["path", "text", "caption", "generator", "gap"]

    func make(_ spec: Arguments, label: String, soundOnly: Bool = false, limit: Time? = nil) throws -> XMLElement {
        let given = Self.sources.filter { spec.raw[$0] != nil }
        guard given.count == 1 else { throw BridgeError("\(label): give one of \(Self.sources.joined(separator: ", ")).") }
        if given[0] == "path" { return try clip(spec, label: label, soundOnly: soundOnly, limit: limit) }
        guard let seconds = spec.optionalDouble("duration"), rate.frames(seconds) > 0 else { throw BridgeError("\(label): give a duration of at least one frame.") }
        let duration = rate.snap(seconds)
        switch given[0] {
        case "text": return try title(spec, duration: duration)
        case "caption": return caption(try spec.string("caption"), language: spec.optionalString("language") ?? "en", duration: duration)
        case "generator":
            let effect = try Effects.find(try spec.string("generator"), kinds: [.generator])
            return XMLElement("video", ["ref": self.effect(uid: effect.uid, name: effect.name), "name": effect.name, "start": Self.hour.description, "duration": duration.description])
        default: return gap(duration)
        }
    }

    func gap(_ duration: Time) -> XMLElement { XMLElement("gap", ["name": "Gap", "start": Self.hour.description, "duration": duration.description]) }

    private func clip(_ spec: Arguments, label: String, soundOnly: Bool, limit: Time?) throws -> XMLElement {
        let url = try Paths.existing(try spec.string("path")), source = try asset(url)
        let start = source.time("start") ?? .zero, length = source.time("duration") ?? .zero, still = length == .zero
        let from = rate.snap(spec.optionalDouble("in") ?? 0), left = length - from
        guard still || (from >= .zero && left > .zero) else { throw BridgeError("\(label): 'in' is past the end of \(url.lastPathComponent) (\(length.shown) s).") }
        guard !soundOnly || source.value("hasAudio") == "1" else { throw BridgeError("\(label): \(url.lastPathComponent) has no audio.") }

        let duration: Time
        if let wanted = spec.optionalDouble("duration") {
            duration = rate.snap(wanted)
            guard duration > .zero else { throw BridgeError("\(label): duration is shorter than one frame.") }
            guard still || duration <= left else {
                throw BridgeError("\(label): asks for \(wanted) s but only \(left.shown) s of \(url.lastPathComponent) is left after 'in'.")
            }
        } else if still {
            throw BridgeError("\(label): a still image needs a duration.")
        } else {
            duration = limit.map { min($0, left) } ?? left
        }
        let item = XMLElement(still ? "video" : "asset-clip", [
            "ref": source.value("id")!, "name": url.deletingPathExtension().lastPathComponent,
            "start": (still ? Self.hour : start + from).description, "duration": duration.description,
        ])
        if soundOnly { item.set("srcEnable", "audio"); item.set("audioRole", "music") }
        return item
    }

    private func title(_ spec: Arguments, duration: Time) throws -> XMLElement {
        let texts = Self.texts(spec.raw["text"])
        let uid = spec.optionalString("template_uid") ?? Self.basicTitle
        let template = uid == Self.basicTitle ? nil : try Effects.find(uid, kinds: [.title])
        let item = XMLElement("title", ["ref": effect(uid: template?.uid ?? uid, name: template?.name ?? "Basic Title"), "name": String((texts.first ?? "Title").prefix(40)),
                                        "start": Self.hour.description, "duration": duration.description])
        // Other templates bring their own look, so nothing is set unless asked for.
        var style = spec.raw
        if template == nil { for (key, value) in ["font": "Helvetica Neue", "size": 96, "color": "#FFFFFF", "alignment": "center"] as JSON where style[key] == nil { style[key] = value } }
        try setText(texts, of: item, style: Arguments(style))
        return item
    }

    private func caption(_ text: String, language: String, duration: Time) -> XMLElement {
        let line = XMLElement("text", ["placement": "bottom"]); line.stringValue = text
        return XMLElement("caption", ["name": String(text.prefix(40)), "start": Self.hour.description, "duration": duration.description, "role": "iTT?captionFormat=ITT.\(language)"], children: [line])
    }

    static func texts(_ raw: Any?) -> [String] { (raw as? [String]) ?? (raw as? String).map { [$0] } ?? [] }

    /// Replaces the words and keeps the look of the first letters. Only what `style` names is changed about the look.
    func setText(_ texts: [String], of item: XMLElement, style: Arguments) throws {
        guard ["title", "caption"].contains(item.tag) else { throw BridgeError("Only titles and captions have text.") }
        for (index, new) in texts.enumerated() {
            let existing = item.elements(forName: "text")
            let line = index < existing.count ? existing[index] : XMLElement(name: "text")
            if index >= existing.count { item.insertInOrder(line) }
            let run = line.first("text-style") ?? XMLElement(name: "text-style")
            guard run.value("ref") != nil else { line.stringValue = new; continue }
            run.stringValue = new
            line.setChildren(nil); line.addChild(run)
        }
        var look: [String: String] = [:]
        if let font = style.optionalString("font") { look["font"] = font; look["fontFace"] = style.optionalString("face") ?? "" }
        if let face = style.optionalString("face") { look["fontFace"] = face }
        if let size = style.optionalDouble("size") { look["fontSize"] = "\(size)" }
        if let alignment = style.optionalString("alignment") { look["alignment"] = alignment }
        if let color = style.optionalString("color") { look["fontColor"] = try Color(hex: color).components.map { String(format: "%.4g", $0) }.joined(separator: " ") + " 1" }
        guard !look.isEmpty else { return }
        // Final Cut Pro replaces a template's whole text style by the one given, so a colour alone would leave tiny words in another font.
        let unstyled = item.tag == "title" && item.first("text-style-def") == nil
        if unstyled, look["font"] == nil || look["fontSize"] == nil {
            throw BridgeError("This title template brings its own font and size, and loses both as soon as one of font, face, size or color is set here. Give font and size together with it, or leave all of them out. motion_inspect shows what the template uses, and motion_edit can change it there.")
        }
        for line in item.elements(forName: "text") {
            if line.first("text-style")?.value("ref") == nil {
                let id = "ts" + UUID().uuidString.prefix(8), run = XMLElement("text-style", ["ref": id])
                run.stringValue = line.stringValue
                line.setChildren(nil); line.addChild(run)
                item.insertInOrder(XMLElement("text-style-def", ["id": id], children: [XMLElement(name: "text-style")]))
            }
            for run in line.elements(forName: "text-style") {
                let definition = item.elements(forName: "text-style-def").first { $0.value("id") == run.value("ref") }?.first("text-style")
                for (key, value) in look { definition?.set(key, value.isEmpty ? nil : value) }
            }
        }
    }
}

extension XMLElement {
    /// Copies of a title must not share the names of their text styles.
    func renameTextStyles() {
        for definition in elements(forName: "text-style-def") {
            guard let old = definition.value("id") else { continue }
            let new = "ts" + UUID().uuidString.prefix(8)
            definition.set("id", new)
            for run in elements(forName: "text").flatMap({ $0.elements(forName: "text-style") }) where run.value("ref") == old { run.set("ref", new) }
        }
    }
}
