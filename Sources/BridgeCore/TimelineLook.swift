import Foundation

/// How a clip looks and sounds: volume, opacity, position, effects and so on. The same fields work when a clip is made
/// and when it is changed, and only what is named is touched.
struct Look {
    let timeline: TimelineDocument, factory: ItemFactory
    private var rate: FrameRate { timeline.rate }

    static let eases = ["linear", "ease", "easeIn", "easeOut"]
    private static let keyframe = Schema.array(Schema.object([
        "at": Schema.field("number", "Seconds from the clip's start"), "value": ["description": "Number, or [x, y] for position"], "ease": Schema.field("string", "linear (default), ease, easeIn or easeOut"),
    ], required: ["at", "value"]), "")

    /// Tool schema of every field below.
    static let schema: JSON = [
        "name": Schema.field("string", "Clip name"), "enabled": Schema.field("boolean", "false hides it"),
        "volume_db": Schema.field("number", "0 leaves the volume unchanged"), "opacity": Schema.field("number", "0 to 1"),
        "position": Schema.array(["type": "number"], "[x, y] from the centre, both in percent of the frame height; y points up"),
        "scale": Schema.field("number", "1 is full size"), "rotation": Schema.field("number", "Degrees, positive turns left, around the middle of the frame-sized picture"),
        "crop": Schema.field("object", "{left, top, right, bottom} in percent of the image height. Add fill: true to enlarge the rest to the frame, or to: {…} for a slow pan and zoom"),
        "fit": Schema.field("string", "fit (default, whole picture), fill (covers the frame, such as landscape clips in vertical video) or none (original size). Kurbel turns it into a scale; a scale given with it counts on top"),
        "fade_in": Schema.field("number", "Seconds, picture and sound"), "fade_out": Schema.field("number", "Seconds"),
        "sound_fade_in": Schema.field("number", "Seconds, sound only. 0.05 to 0.25 hides a cut in speech"), "sound_fade_out": Schema.field("number", "Seconds, sound only"),
        "speed": Schema.field("number", "2 is twice as fast, -1 backwards. Changes the length"),
        "keyframes": Schema.field("object", "Animation: {opacity | position | scale | rotation | volume_db: [{at, value, ease}]}, at in seconds from the clip's start, ease linear, ease, easeIn or easeOut"),
        "effects": Schema.array(Schema.object([
            "effect": Schema.field("string", "Name or uid from fcp_effects"), "parameters": Schema.field("object", "{name: value}"), "keyframes": Schema.field("object", "{name: [{at, value}]}"),
        ], required: ["effect"]), "Video or audio effects to add, or to adjust if the clip has them. Color Adjustments is the one for exposure and colour"),
        "remove_effects": Schema.array(["type": "string"], "Effect names"),
        "parameters": Schema.field("object", "Settings of the title or generator template itself, {name: value}"),
        "role": Schema.field("string", "Video role"), "audio_role": Schema.field("string", "Such as dialogue, music, effects or Voice.Anna"),
        "keywords": Schema.array(["type": "string"], "For the whole clip"),
    ]

    func apply(_ spec: Arguments, to item: XMLElement, label: String) throws {
        let raw = spec.raw
        if let name = spec.optionalString("name") { item.set("name", name) }
        if let enabled = raw["enabled"] as? Bool { item.set("enabled", enabled ? nil : "0") }
        if raw["speed"] != nil { try setSpeed(of: item, to: try spec.double("speed"), label: label) }

        let picture = ["opacity", "position", "scale", "rotation", "crop", "fit"].filter { raw[$0] != nil }
        let animated = raw["keyframes"] as? JSON ?? [:]
        if !picture.isEmpty || animated.keys.contains(where: { $0 != "volume_db" }) { try requirePicture(item, label) }
        if raw["volume_db"] != nil || animated["volume_db"] != nil { try requireSound(item, label) }

        if let opacity = spec.optionalDouble("opacity") {
            guard (0...1).contains(opacity) else { throw BridgeError("\(label): opacity goes from 0 to 1.") }
            set("adjust-blend", "amount", number(opacity), on: item)
        }
        if let volume = spec.optionalDouble("volume_db") { set("adjust-volume", "amount", number(volume) + "dB", on: item) }
        if raw["position"] != nil { set("adjust-transform", "position", try pair(raw["position"]!, "\(label): position"), on: item) }
        // Final Cut Pro 13.0.1 keeps adjust-conform but draws every clip as "fit" (tested), so the enlargement goes into the scale.
        let enlarged = try spec.optionalString("fit").map { try enlargement($0, of: item, label: label) }
        if enlarged != nil { item.first("adjust-conform")?.detach() }
        if raw["scale"] != nil || enlarged != nil { set("adjust-transform", "scale", try pair(raw["scale"] ?? 1, "\(label): scale", times: enlarged ?? 1), on: item) }
        if let rotation = spec.optionalDouble("rotation") { set("adjust-transform", "rotation", number(rotation), on: item) }
        if let crop = raw["crop"] as? JSON { try setCrop(crop, on: item, label: label) }
        for (name, points) in animated { try animate(name, points, on: item, label: label, times: name == "scale" ? enlarged ?? 1 : 1) }
        try setFades(spec, on: item, label: label)

        for name in raw["remove_effects"] as? [String] ?? [] { try removeEffect(name, from: item, label: label) }
        for effect in spec.list("effects") { try addEffect(effect, to: item, label: label) }
        if let settings = raw["parameters"] as? JSON { try setTemplate(settings, of: item, label: label) }

        if let role = spec.optionalString("role") { item.set(item.tag == "asset-clip" ? "videoRole" : "role", role) }
        if let role = spec.optionalString("audio_role") { try setAudioRole(role, of: item, label: label) }
        for word in raw["keywords"] as? [String] ?? [] {
            item.insertInOrder(XMLElement("keyword", ["start": start(item).description, "duration": timeline.duration(item).description, "value": word]))
        }
    }

    // MARK: What an item can have

    private func start(_ item: XMLElement) -> Time { item.time("start") ?? .zero }

    func hasPicture(_ item: XMLElement) -> Bool {
        guard FCPXML.pictured.contains(item.tag), item.value("srcEnable") != "audio" else { return false }
        return item.tag != "asset-clip" || timeline.resource(item)?.value("hasVideo") == "1"
    }

    func hasSound(_ item: XMLElement) -> Bool {
        guard FCPXML.sounding.contains(item.tag), item.value("srcEnable") != "video" else { return false }
        return item.tag != "asset-clip" || timeline.resource(item)?.value("hasAudio") == "1"
    }

    private func requirePicture(_ item: XMLElement, _ label: String) throws {
        if item.tag == "mc-clip" { throw BridgeError("\(label): the picture of a multicam clip belongs to its angles, which these tools leave alone.") }
        guard hasPicture(item) else { throw BridgeError("\(label): this item has no picture to change.") }
    }
    private func requireSound(_ item: XMLElement, _ label: String) throws {
        guard hasSound(item) else { throw BridgeError("\(label): this item has no sound.") }
    }

    // MARK: Adjustments

    private func number(_ value: Double) -> String { value == value.rounded() ? "\(Int(value))" : String(format: "%.6g", value) }

    private func pair(_ raw: Any, _ label: String, times: Double = 1) throws -> String {
        if let one = raw as? NSNumber { return "\(number(one.doubleValue * times)) \(number(one.doubleValue * times))" }
        guard let two = raw as? [NSNumber], two.count == 2 else { throw BridgeError("\(label) must be two numbers.") }
        return two.map { number($0.doubleValue * times) }.joined(separator: " ")
    }

    /// How much larger than fitted into the frame the picture has to be.
    private func enlargement(_ fit: String, of item: XMLElement, label: String) throws -> Double {
        guard ["fit", "fill", "none"].contains(fit) else { throw BridgeError("\(label): fit must be fit, fill or none.") }
        guard fit != "fit" else { return 1 }
        guard let picture = timeline.pictureSize(item) else { throw BridgeError("\(label): the size of this clip's picture isn't known, so use scale instead of fit.") }
        let frame = timeline.frameSize, ways = [frame.width / picture.width, frame.height / picture.height]
        return (fit == "fill" ? ways.max()! : 1) / ways.min()!
    }

    private func adjust(_ tag: String, on item: XMLElement) -> XMLElement {
        if let known = item.first(tag) { return known }
        let new = XMLElement(name: tag)
        item.insertInOrder(new)
        return new
    }

    private func parameter(_ name: String, in adjust: XMLElement) -> XMLElement? {
        adjust.elements(forName: "param").first { $0.value("name") == name }
    }

    /// A fixed value replaces any animation; fades stay.
    private func set(_ tag: String, _ name: String, _ value: String, on item: XMLElement) {
        let adjust = adjust(tag, on: item)
        adjust.set(name, value)
        guard let animated = parameter(name, in: adjust) else { return }
        animated.elements(forName: "keyframeAnimation").forEach { $0.detach() }
        animated.elements(forName: "param").forEach { $0.detach() }
        animated.set("value", nil)
        if animated.elements.isEmpty { animated.detach() }
    }

    private func setCrop(_ crop: JSON, on item: XMLElement, label: String) throws {
        func edges(_ tag: String, _ values: JSON) -> XMLElement {
            let rect = XMLElement(name: tag)
            for edge in ["left", "top", "right", "bottom"] { if let value = (values[edge] as? NSNumber)?.doubleValue { rect.set(edge, number(value)) } }
            return rect
        }
        let unknown = Set(crop.keys).subtracting(["left", "top", "right", "bottom", "fill", "to"])
        guard unknown.isEmpty else { throw BridgeError("\(label): crop takes left, top, right, bottom, fill and to, not \(unknown.sorted().joined(separator: ", ")).") }
        item.first("adjust-crop")?.detach()
        let adjust = adjust("adjust-crop", on: item)
        if let end = crop["to"] as? JSON {
            adjust.set("mode", "pan"); adjust.setChildren([edges("pan-rect", crop), edges("pan-rect", end)])
        } else {
            let mode = crop["fill"] as? Bool == true ? "crop" : "trim"
            adjust.set("mode", mode); adjust.setChildren([edges(mode + "-rect", crop)])
        }
    }

    private func keyframes(_ raw: Any, on item: XMLElement, label: String, value: (Any) throws -> String) throws -> XMLElement {
        guard let points = raw as? [JSON], !points.isEmpty else { throw BridgeError("\(label): keyframes must be a list of {at, value}.") }
        var out: [(Time, XMLElement)] = []
        for point in points {
            guard let at = (point["at"] as? NSNumber)?.doubleValue, let new = point["value"] else { throw BridgeError("\(label): every keyframe needs at and value.") }
            guard at >= 0, rate.snap(at) <= timeline.duration(item) else { throw BridgeError("\(label): a keyframe at \(at) s is outside the clip, which is \(timeline.duration(item).shown) s long.") }
            let time = start(item) + rate.snap(at), key = XMLElement("keyframe", ["time": time.description, "value": try value(new)])
            if let ease = point["ease"] as? String {
                guard Self.eases.contains(ease) else { throw BridgeError("\(label): ease must be \(Self.eases.joined(separator: ", ")).") }
                key.set("interp", ease)
            }
            out.append((time, key))
        }
        return XMLElement("keyframeAnimation", children: out.sorted { $0.0 < $1.0 }.map(\.1))
    }

    private func animate(_ name: String, _ points: Any, on item: XMLElement, label: String, times: Double) throws {
        let targets = ["opacity": ("adjust-blend", "amount"), "volume_db": ("adjust-volume", "amount"), "position": ("adjust-transform", "position"),
                       "scale": ("adjust-transform", "scale"), "rotation": ("adjust-transform", "rotation")]
        guard let (tag, attribute) = targets[name] else { throw BridgeError("\(label): '\(name)' cannot be animated here. Use \(targets.keys.sorted().joined(separator: ", ")), or keyframes inside an effect.") }
        let animation = try keyframes(points, on: item, label: "\(label): \(name)") { value in
            if ["position", "scale"].contains(name) { return try pair(value, "\(label): \(name)", times: times) }
            guard let one = value as? NSNumber else { throw BridgeError("\(label): \(name) needs numbers.") }
            return number(one.doubleValue) + (name == "volume_db" ? "dB" : "")
        }
        let adjust = adjust(tag, on: item)
        let parameter = self.parameter(attribute, in: adjust) ?? { let new = XMLElement("param", ["name": attribute]); adjust.addChild(new); return new }()
        (parameter.elements(forName: "keyframeAnimation") + parameter.elements(forName: "param")).forEach { $0.detach() }
        parameter.set("value", nil); adjust.set(attribute, nil)
        parameter.addChild(animation)
    }

    private func setFades(_ spec: Arguments, on item: XMLElement, label: String) throws {
        for (field, tag) in [("fade_in", "fadeIn"), ("fade_out", "fadeOut"), ("sound_fade_in", "fadeIn"), ("sound_fade_out", "fadeOut")] {
            guard let seconds = spec.optionalDouble(field) else { continue }
            let length = rate.snap(seconds)
            guard length >= .zero, length <= timeline.duration(item) else { throw BridgeError("\(label): \(field) is longer than the clip (\(timeline.duration(item).shown) s).") }
            var targets: [String] = []
            if hasPicture(item), !field.hasPrefix("sound") { targets.append("adjust-blend") }
            if hasSound(item) { targets.append("adjust-volume") }
            guard !targets.isEmpty else { throw BridgeError("\(label): this item cannot fade.") }
            for target in targets {
                let adjust = adjust(target, on: item)
                let parameter = self.parameter("amount", in: adjust) ?? { let new = XMLElement("param", ["name": "amount"]); adjust.addChild(new); return new }()
                parameter.first(tag)?.detach()
                if length > .zero {
                    // The DTD wants fadeIn, fadeOut, then keyframes.
                    parameter.insertChild(XMLElement(tag, ["duration": length.description]), at: tag == "fadeOut" && parameter.first("fadeIn") != nil ? parameter.first("fadeIn")!.index + 1 : 0)
                }
                if parameter.elements.isEmpty { parameter.detach() }
            }
        }
    }

    private func setAudioRole(_ role: String, of item: XMLElement, label: String) throws {
        try requireSound(item, label)
        guard role.contains(".") else { return item.set(item.tag == "audio" ? "role" : "audioRole", role) }
        // On the clip itself Final Cut Pro drops the part after the dot; on its channels it keeps it (tested).
        guard item.tag == "asset-clip" else { throw BridgeError("\(label): a subrole such as '\(role)' only works on plain clips. Use the role before the dot.") }
        item.elements(forName: "audio-channel-source").forEach { $0.detach() }
        let channels = Int(timeline.resource(item)?.value("audioChannels") ?? "") ?? 2
        item.insertInOrder(XMLElement("audio-channel-source", ["srcCh": (1...max(1, channels)).map(String.init).joined(separator: ", "), "role": role]))
    }

    // MARK: Effects

    private func filters(_ item: XMLElement) -> [XMLElement] { item.elements.filter { ["filter-video", "filter-audio"].contains($0.tag) } }

    private func removeEffect(_ name: String, from item: XMLElement, label: String) throws {
        let found = item.elements.filter { element in
            let inside = element.tag == "filter-video-mask" ? element.elements(forName: "filter-video") : [element]
            return inside.contains { ["filter-video", "filter-audio"].contains($0.tag) && [$0.value("name"), timeline.resource($0)?.value("name"), timeline.resource($0)?.value("uid")].contains(name) }
        }
        guard !found.isEmpty else { throw BridgeError("\(label): the clip has no effect called '\(name)'.") }
        found.forEach { $0.detach() }
    }

    func addEffect(_ spec: Arguments, to item: XMLElement, label: String) throws {
        let effect = try Effects.find(try spec.string("effect"), kinds: [.effect, .audio]), sound = effect.kind == .audio
        if sound { try requireSound(item, label) } else { try requirePicture(item, label) }
        let known = filters(item).first { timeline.resource($0)?.value("uid") == effect.uid }
        let filter = known ?? XMLElement(sound ? "filter-audio" : "filter-video", ["ref": factory.effect(uid: effect.uid, name: effect.name), "name": effect.name])
        if known == nil { item.insertInOrder(filter) }
        if known == nil, effect.uid == Effects.colorAdjustments {
            // Without this Final Cut Pro assumes HLG and shifts the colours of ordinary video.
            let space = timeline.resourcesByID[timeline.sequence.value("format") ?? ""]?.value("colorSpace") ?? ""
            filter.addChild(XMLElement("param", ["name": "Control Range", "key": "19", "value": space.contains("HLG") ? "1" : space.contains("PQ") ? "2" : "0"]))
        }
        try setParameters(of: filter, effect: effect, spec, on: item, label: "\(label): \(effect.name)")
    }

    private func setTemplate(_ settings: JSON, of item: XMLElement, label: String) throws {
        guard let source = timeline.resource(item), source.tag == "effect", let uid = source.value("uid") else { throw BridgeError("\(label): only titles, generators and transitions have template parameters.") }
        try setParameters(of: item, effect: try Effects.find(uid, kinds: [.title, .generator]), Arguments(["parameters": settings]), on: item, label: label)
    }

    /// Writes parameters by name into a filter, title, generator or transition.
    func setParameters(of holder: XMLElement, effect: Effect, _ spec: Arguments, on item: XMLElement, label: String) throws {
        let fixed = spec.raw["parameters"] as? JSON ?? [:], animated = spec.raw["keyframes"] as? JSON ?? [:]
        guard !fixed.isEmpty || !animated.isEmpty else { return }
        let known = try effect.parameters()
        for name in Set(fixed.keys).union(animated.keys).sorted() {
            guard let parameter = known.first(where: { $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }) else {
                throw BridgeError("\(label) has no parameter '\(name)'. " + (known.isEmpty ? "It has none that can be set here." : "It has \(known.map(\.name).joined(separator: ", "))."))
            }
            holder.elements(forName: "param").first { $0.value("key") == parameter.key }?.detach()
            let element = XMLElement("param", ["name": parameter.name, "key": parameter.key])
            if let points = animated[name] {
                element.addChild(try keyframes(points, on: item, label: "\(label): \(name)") { try Effects.value($0, for: parameter) })
            } else {
                element.set("value", try Effects.value(fixed[name]!, for: parameter))
            }
            holder.insertInOrder(element)
        }
    }

    // MARK: Speed

    /// Keeps the same footage and changes how long it plays. What is attached to the clip stays with the picture it belongs to.
    func setSpeed(of item: XMLElement, to speed: Double, label: String) throws {
        guard speed != 0, abs(speed) >= 0.01, abs(speed) <= 100 else { throw BridgeError("\(label): speed goes from 0.01 to 100, or negative for backwards.") }
        guard TimelineDocument.speed(item) != nil else { throw BridgeError("\(label): this clip changes speed over time, which only Final Cut Pro can edit. Split it off or change it there.") }
        guard let source = timeline.resource(item), let media = source.tag == "media" ? source.elements.first : source,
              let length = media.time("duration"), length > .zero, ["asset-clip", "ref-clip", "video"].contains(item.tag) else {
            throw BridgeError("\(label): only clips with footage can change speed.")
        }
        let first = media.time(source.tag == "media" ? "tcStart" : "start") ?? .zero, last = first + length
        let oldStart = start(item), oldEnd = oldStart + timeline.duration(item)
        let before = item.copy() as! XMLElement
        func new(_ mediaTime: Double) -> Time {
            rate.snap(first.seconds + (speed > 0 ? mediaTime - first.seconds : last.seconds - mediaTime) / abs(speed))
        }
        func moved(_ local: Time) -> Time { new(TimelineDocument.mediaTime(before, at: local)) }
        let ends = [moved(oldStart), moved(oldEnd)].sorted()
        item.first("timeMap")?.detach()
        if speed != 1 {
            let end = rate.snap(first.seconds + length.seconds / abs(speed))
            item.insertInOrder(XMLElement("timeMap", children: [
                XMLElement("timept", ["time": first.description, "value": (speed > 0 ? first : last).description, "interp": "smooth2"]),
                XMLElement("timept", ["time": end.description, "value": (speed > 0 ? last : first).description, "interp": "smooth2"]),
            ]))
        }
        item.set("start", ends[0].description)
        item.set("duration", max(ends[1] - ends[0], rate.frame).description)
        Self.shift(item, moved)
    }

    /// Moves everything whose position is written in the clip's own time.
    static func shift(_ item: XMLElement, _ change: (Time) -> Time) {
        func update(_ element: XMLElement, _ key: String) { if let time = element.time(key) { element.set(key, change(time).description) } }
        for child in item.elements {
            if FCPXML.anchored.contains(child.tag) { if (child.value("lane") ?? "0") != "0" { update(child, "offset") } }
            else if FCPXML.markers.contains(child.tag) || child.tag == "mute" { update(child, "start") }
            else if child.tag != "timeMap" { child.descendants.filter { $0.tag == "keyframe" }.forEach { update($0, "time") } }
        }
    }
}
