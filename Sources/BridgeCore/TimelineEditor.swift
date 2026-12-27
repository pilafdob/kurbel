import Foundation

/// Changes a timeline the way an editor would: the main story closes up behind every change, and what is connected to a
/// clip travels with it. Edits run in order, each on the result of the one before.
final class TimelineEditor {
    let timeline: TimelineDocument, factory: ItemFactory, look: Look
    private(set) var notes: [String] = []
    /// How far each transition starts before its cut, so that it keeps its place when clips move.
    private var leads: [ObjectIdentifier: Time] = [:]
    /// Transitions that were already short of footage when the document was opened are not our business.
    private var excused: Set<ObjectIdentifier> = []
    private var rate: FrameRate { timeline.rate }

    init(_ timeline: TimelineDocument, probe: @escaping (URL) throws -> MediaInfo = MediaInfo.probe) {
        self.timeline = timeline
        factory = ItemFactory(timeline: timeline, probe: probe)
        look = Look(timeline: timeline, factory: factory)
        for storyline in storylines {
            var position = storyline === timeline.spine ? timeline.origin : .zero
            for item in TimelineDocument.items(storyline) {
                if item.tag == "transition" { leads[ObjectIdentifier(item)] = position - (item.time("offset") ?? position) }
                else { position = (item.time("offset") ?? position) + timeline.duration(item) }
            }
            for transition in TimelineDocument.items(storyline) where transition.tag == "transition" && (try? checkFootage(transition, in: storyline)) == nil {
                excused.insert(ObjectIdentifier(transition))
            }
        }
    }

    // MARK: Layout

    private var storylines: [XMLElement] { [timeline.spine] + timeline.spine.descendants.filter { $0.tag == "spine" && $0.value("lane") != nil } }

    /// Gives every clip its place after the one before it.
    private func layout() {
        let origin = timeline.sequence.time("tcStart") ?? .zero
        for storyline in storylines {
            let start = storyline === timeline.spine ? origin : .zero
            var position = start
            for item in TimelineDocument.items(storyline) {
                if item.tag == "transition" { item.set("offset", (position - (leads[ObjectIdentifier(item)] ?? .zero)).description) }
                else { item.set("offset", position.description); position = position + timeline.duration(item) }
            }
        }
        // Final Cut Pro counts connected clips that run past the end of the story.
        timeline.sequence.set("duration", ([length] + overhanging.map { start(of: $0) + span($0) }).max()!.description)
    }

    private var story: [XMLElement] { TimelineDocument.items(timeline.spine).filter { $0.tag != "transition" } }
    var length: Time { story.reduce(.zero) { $0 + timeline.duration($1) } }

    private var overhanging: [XMLElement] { story.flatMap(TimelineDocument.connected).filter { start(of: $0) + span($0) > length } }

    private func storyline(of item: XMLElement) -> XMLElement? { (item.parent as? XMLElement).flatMap { $0.tag == "spine" ? $0 : nil } }

    /// Where an item starts on the timeline.
    func start(of item: XMLElement) -> Time {
        guard let parent = item.parent as? XMLElement else { return .zero }
        let offset = item.time("offset") ?? .zero
        if parent === timeline.spine { return offset - (timeline.sequence.time("tcStart") ?? .zero) }
        if parent.tag == "spine" { return start(of: parent) + offset }
        return start(of: parent) + offset - local(parent)
    }

    private func local(_ item: XMLElement) -> Time { item.time("start") ?? .zero }
    private func title(_ item: XMLElement) -> String { "'\(item.value("name") ?? item.tag)'" }

    private func storyItem(at time: Time) throws -> XMLElement {
        guard time >= .zero, let item = story.last(where: { start(of: $0) <= time }), time < length else {
            throw BridgeError("\(time.shown) s is outside the timeline, which is \(length.shown) s long.")
        }
        return item
    }

    // MARK: Attaching

    /// Connects an item to whatever plays in the main story at that moment, in the first free lane.
    func connect(_ item: XMLElement, at time: Time, below: Bool) throws {
        let parent = try storyItem(at: time)
        guard parent.tag != "audition" else { throw BridgeError("Nothing can be connected to the audition \(title(parent)). Choose a time over another clip.") }
        let end = time + span(item)
        var taken: Set<Int> = []
        for other in story.flatMap(TimelineDocument.connected) where other !== item {
            let from = start(of: other)
            if from < end, time < from + span(other), let lane = other.value("lane").flatMap(Int.init) { taken.insert(lane) }
        }
        let lane = (1...).lazy.map { below ? -$0 : $0 }.first { !taken.contains($0) }!
        item.set("lane", "\(lane)")
        item.set("offset", (local(parent) + time - start(of: parent)).description)
        parent.insertInOrder(item)
    }

    /// The length of an item, or of a whole connected storyline.
    private func span(_ item: XMLElement) -> Time {
        item.tag == "spine" ? TimelineDocument.items(item).filter { $0.tag != "transition" }.reduce(.zero) { $0 + timeline.duration($1) } : timeline.duration(item)
    }

    private func isBelow(_ item: XMLElement) -> Bool {
        if let lane = item.value("lane").flatMap(Int.init), lane != 0 { return lane < 0 }
        return look.hasSound(item) && !look.hasPicture(item)
    }

    /// Takes a clip out of its storyline. The cut changes, so transitions touching it go too.
    private func lift(_ item: XMLElement) {
        if let storyline = storyline(of: item) {
            let items = TimelineDocument.items(storyline), index = items.firstIndex { $0 === item }!
            for near in [index - 1, index + 1] where items.indices.contains(near) && items[near].tag == "transition" { drop(items[near]) }
        }
        let holder = item.parent as? XMLElement
        item.detach()
        if let holder, holder.tag == "spine", holder !== timeline.spine, TimelineDocument.items(holder).isEmpty { holder.detach() }
    }

    private func drop(_ transition: XMLElement) {
        notes.append("Removed the transition \(title(transition)) because its cut changed.")
        transition.detach()
    }

    /// Puts an item into a storyline beside another one.
    private func place(_ item: XMLElement, beside other: XMLElement, after: Bool) throws {
        guard let storyline = storyline(of: other), other.tag != "transition" else {
            throw BridgeError("\(title(other)) is connected, not part of a storyline. Use 'at' to place something at a time.")
        }
        guard !["caption", "spine"].contains(item.tag) else { throw BridgeError("A \(item.tag == "spine" ? "connected storyline" : "caption") can only be moved to a time with 'at'.") }
        let items = TimelineDocument.items(storyline), index = items.firstIndex { $0 === other }!, near = after ? index + 1 : index - 1
        if items.indices.contains(near), items[near].tag == "transition" { drop(items[near]) }
        item.set("lane", nil)
        storyline.insertChild(item, at: after ? other.index + 1 : other.index)
    }

    private func reattach(_ items: [(item: XMLElement, at: Time)]) {
        for (item, time) in items {
            let below = isBelow(item)
            item.detach()
            do { try connect(item, at: min(time, length - rate.frame), below: below) } catch { notes.append("Removed \(title(item)): \(error)") }
        }
    }

    private func attachments(_ item: XMLElement) -> [(item: XMLElement, at: Time)] { TimelineDocument.connected(item).map { ($0, start(of: $0)) } }

    // MARK: Edits

    static let verbs = ["trim", "move", "delete", "split", "insert", "connect", "replace", "change", "transition", "marker", "compound"]

    func apply(_ edits: [Arguments]) throws {
        layout()
        for (index, edit) in edits.enumerated() {
            let verb = try edit.string("do"), label = "edits[\(index)] \(verb)"
            do { try apply(verb, edit, label: label) } catch let error as BridgeError {
                throw BridgeError(error.description.hasPrefix(label) ? error.description : "\(label): \(error)")
            }
            layout()
        }
        try verify()
        for item in overhanging { notes.append("\(title(item)) runs past the end of the main story, at \(length.shown) s.") }
    }

    private func item(_ edit: Arguments, _ key: String = "clip") throws -> XMLElement { try timeline.item(try edit.string(key)) }

    private func clips(_ edit: Arguments) throws -> [XMLElement] {
        if let list = edit.raw["clips"] as? [String], !list.isEmpty { return try list.map(timeline.item) }
        return [try item(edit)]
    }

    private func apply(_ verb: String, _ edit: Arguments, label: String) throws {
        switch verb {
        case "trim": try trim(try item(edit), edit)
        case "move": try move(try item(edit), edit)
        case "delete": try clips(edit).forEach { try delete($0, edit) }
        case "split": try split(edit)
        case "insert": try insert(edit, label: label)
        case "connect": try connect(edit, label: label)
        case "replace": try replace(try item(edit), edit, label: label)
        case "change": try clips(edit).forEach { try change($0, edit, label: label) }
        case "transition": try transition(edit, label: label)
        case "marker": try marker(edit)
        case "compound": try compound(edit)
        default: throw BridgeError("There is no edit called '\(verb)'. Use \(Self.verbs.joined(separator: ", ")).")
        }
    }

    private func requireClip(_ item: XMLElement) throws {
        guard !["transition", "spine"].contains(item.tag) else { throw BridgeError("\(title(item)) is a \(item.tag == "spine" ? "storyline" : "transition"), not a clip.") }
        guard item.tag != "audition" else { throw BridgeError("This is an audition. It can be moved and deleted here; its clips can only be changed in Final Cut Pro.") }
    }

    private func trim(_ item: XMLElement, _ edit: Arguments) throws {
        guard item.tag != "transition" else { throw BridgeError("Set a transition again with do: transition to change its length.") }
        try requireClip(item)
        guard edit.raw["in"] != nil || edit.raw["duration"] != nil else { throw BridgeError("Give in, duration or both.") }
        var start = local(item), duration = timeline.duration(item)
        if let wanted = edit.optionalDouble("in") {
            guard let source = timeline.resource(item), source.tag == "asset", source.time("duration") != .zero, let speed = TimelineDocument.speed(item) else {
                throw BridgeError("\(title(item)) has no source position. Use duration, or split and delete.")
            }
            // From media time back to the clip's own, possibly retimed, time.
            let media = (source.time("start") ?? .zero).seconds + wanted
            let new = rate.snap(start.seconds + (media - TimelineDocument.mediaTime(item, at: start)) / speed)
            if edit.raw["duration"] == nil { duration = duration - (new - start) }
            start = new
        }
        if let wanted = edit.optionalDouble("duration") { duration = rate.snap(wanted) }
        guard duration > .zero else { throw BridgeError("Nothing would be left of \(title(item)).") }
        if let range = timeline.available(item), start < range.lowerBound || start + duration > range.upperBound {
            let left = (range.upperBound - start).shown
            throw BridgeError("\(title(item)) does not have that much footage: " + (start < range.lowerBound ? "'in' is before its start." : "from there, \(max(0, left)) s are left."))
        }
        let end = start + duration
        for child in TimelineDocument.connected(item) {
            guard let offset = child.time("offset"), offset < start || offset >= end else { continue }
            child.set("offset", (offset < start ? start : end - rate.frame).description)
            notes.append("\(title(child)) was connected to a part of \(title(item)) that is gone, so it now starts at the nearest remaining frame.")
        }
        for marker in item.elements where ["marker", "chapter-marker"].contains(marker.tag) {
            if let at = marker.time("start"), at < start || at >= end { marker.detach(); notes.append("Removed the marker '\(marker.value("value") ?? "")', which was in the trimmed part.") }
        }
        item.set("start", start.description); item.set("duration", duration.description)
    }

    private func move(_ item: XMLElement, _ edit: Arguments) throws {
        guard item.tag != "transition" else { throw BridgeError("Transitions belong to a cut. Delete it and set a new one.") }
        if let (other, after) = try neighbour(edit) {
            guard other !== item else { throw BridgeError("A clip cannot be placed beside itself.") }
            lift(item)
            try place(item, beside: other, after: after)
        } else if let seconds = edit.optionalDouble("at") {
            let time = rate.snap(seconds), carried = attachments(item), old = start(of: item), below = isBelow(item)
            guard story.count > 1 || storyline(of: item) !== timeline.spine else { throw BridgeError("This is the only clip of the main story, so it cannot be connected to it.") }
            lift(item)
            layout()
            try connect(item, at: time, below: below)
            // Connected clips cannot carry others in Final Cut Pro, so those follow at the same distance.
            reattach(carried.map { ($0.item, time + $0.at - old) })
        } else {
            throw BridgeError("Say where to: after or before (a clip id) puts it into the story, at (seconds) connects it there.")
        }
    }

    private func neighbour(_ edit: Arguments) throws -> (XMLElement, Bool)? {
        if edit.optionalString("after") != nil { return (try item(edit, "after"), true) }
        if edit.optionalString("before") != nil { return (try item(edit, "before"), false) }
        return nil
    }

    private func delete(_ item: XMLElement, _ edit: Arguments) throws {
        guard item.tag != "transition" else { return item.detach() }
        guard let storyline = storyline(of: item) else { return item.detach() }
        let carried = attachments(item)
        if edit.raw["leave_gap"] as? Bool == true {
            let gap = factory.gap(timeline.duration(item))
            for child in TimelineDocument.connected(item) {
                child.set("offset", ((child.time("offset") ?? .zero) - local(item) + ItemFactory.hour).description)
                child.detach(); gap.insertInOrder(child)
            }
            storyline.insertChild(gap, at: item.index)
            lift(item)
            return
        }
        guard storyline !== timeline.spine || story.count > 1 else { throw BridgeError("This is the only clip of the main story. Insert another one first.") }
        lift(item)
        guard !carried.isEmpty else { return }
        if edit.raw["keep_connected"] as? Bool == true { layout(); reattach(carried) }
        else { notes.append("Deleted with \(title(item)): \(carried.map { title($0.item) }.joined(separator: ", ")), which were connected to it. Use keep_connected to keep such clips.") }
    }

    @discardableResult
    private func split(_ item: XMLElement, at time: Time) throws -> XMLElement {
        try requireClip(item)
        let cut = time - start(of: item), duration = timeline.duration(item)
        guard cut > .zero, cut < duration else { throw BridgeError("\(time.shown) s is not inside \(title(item)).") }
        let second = item.copy() as! XMLElement, middle = local(item) + cut
        second.renameTextStyles()
        func travels(_ child: XMLElement) -> Time? {
            if ["marker", "chapter-marker"].contains(child.tag) { return child.time("start") ?? .zero }
            return FCPXML.anchored.contains(child.tag) && (child.value("lane") ?? "0") != "0" ? child.time("offset") ?? .zero : nil
        }
        // The originals are moved rather than copied, so their ids stay valid.
        second.elements.filter { travels($0) != nil }.forEach { $0.detach() }
        for child in item.elements { if let at = travels(child), at >= middle { child.detach(); second.insertInOrder(child) } }
        // The fade in stays with the first part, the fade out with the second.
        for (part, gone) in [(item, "fadeOut"), (second, "fadeIn")] {
            for adjust in part.elements where adjust.tag.hasPrefix("adjust-") { adjust.descendants.filter { $0.tag == gone }.forEach { $0.detach() } }
        }
        item.set("duration", cut.description)
        second.set("start", middle.description); second.set("duration", (duration - cut).description)
        if let storyline = storyline(of: item) { storyline.insertChild(second, at: item.index + 1) }
        else { second.set("offset", ((item.time("offset") ?? .zero) + cut).description); (item.parent as? XMLElement)?.insertChild(second, at: item.index + 1) }
        return second
    }

    private func split(_ edit: Arguments) throws {
        let time = rate.snap(try edit.double("at")), item = edit.raw["clip"] == nil ? try storyItem(at: time) : try item(edit)
        name(try split(item, at: time), edit)
    }

    private func name(_ item: XMLElement, _ edit: Arguments) { if let id = edit.optionalString("new_id") { timeline.name(id: id, item) } }

    private func make(_ edit: Arguments, label: String, soundOnly: Bool = false, limit: Time? = nil) throws -> XMLElement {
        try factory.make(edit, label: label, soundOnly: soundOnly, limit: limit)
    }

    /// Looks need the item in the document, because effects and roles depend on it.
    private func dress(_ item: XMLElement, _ edit: Arguments, label: String) throws {
        try look.apply(edit, to: item, label: label)
        name(item, edit)
    }

    private func insert(_ edit: Arguments, label: String) throws {
        let new = try make(edit, label: label)
        if let (other, after) = try neighbour(edit) {
            try place(new, beside: other, after: after)
        } else {
            let time = rate.snap(edit.optionalDouble("at") ?? length.seconds)
            if story.isEmpty || time == length {
                if let last = TimelineDocument.items(timeline.spine).last, last.tag == "transition" { drop(last) }
                timeline.spine.addChild(new)
            } else {
                let item = try storyItem(at: time)
                try place(new, beside: start(of: item) == time ? item : try split(item, at: time), after: false)
            }
        }
        layout()
        try dress(new, edit, label: label)
    }

    private func connect(_ edit: Arguments, label: String) throws {
        let time = rate.snap(try edit.double("at")), sound = edit.raw["sound_only"] as? Bool == true
        _ = try storyItem(at: time)
        var new = try make(edit, label: label, soundOnly: sound, limit: length - time)
        if edit.raw["muted"] as? Bool == true, new.tag == "asset-clip" { new.set("srcEnable", "video") }
        // A file without picture belongs below the story even when nobody said so.
        if new.tag == "asset-clip", !sound, !look.hasPicture(new) { new = try make(edit, label: label, soundOnly: true, limit: length - time) }
        try connect(new, at: time, below: isBelow(new))
        try dress(new, edit, label: label)
    }

    private func replace(_ item: XMLElement, _ edit: Arguments, label: String) throws {
        try requireClip(item)
        var spec = edit.raw
        spec["duration"] = edit.optionalDouble("duration") ?? timeline.duration(item).seconds
        let sound = item.value("srcEnable") == "audio"
        let new = try factory.make(Arguments(spec), label: label, soundOnly: sound)
        let shift = local(new) - local(item)
        for key in ["lane", "offset", "enabled", "srcEnable", "audioRole", "videoRole", "role"] where item.value(key) != nil && (new.tag == item.tag || ["lane", "offset", "enabled"].contains(key)) { new.set(key, item.value(key)) }
        Look.shift(item) { $0 + shift }
        // Speed, sound channels and conforming describe the old file; the rest describes the edit.
        var lost: [String] = []
        for child in item.elements {
            child.detach()
            if ["timeMap", "conform-rate", "audio-channel-source", "metadata", "text", "text-style-def", "param", "note"].contains(child.tag) { if child.tag == "timeMap" { lost.append("speed") }; continue }
            if new.tag != "asset-clip", ["adjust-volume", "adjust-panner", "filter-audio"].contains(child.tag) { lost.append("sound settings"); continue }
            new.insertInOrder(child)
        }
        if !lost.isEmpty { notes.append("\(title(item)) had \(Set(lost).sorted().joined(separator: " and ")) that did not carry over to the new file.") }
        guard let parent = item.parent as? XMLElement else { return }
        parent.replaceChild(at: item.index, with: new)
        timeline.name(id: timeline.ids[ObjectIdentifier(item)] ?? "", new)
        spec["duration"] = nil
        try dress(new, Arguments(spec), label: label)
    }

    private func change(_ item: XMLElement, _ edit: Arguments, label: String) throws {
        try requireClip(item)
        if edit.raw["text"] != nil || ["font", "face", "size", "color"].contains(where: { edit.raw[$0] != nil }) {
            let new = ItemFactory.texts(edit.raw["text"]), old = TimelineDocument.text(item)
            try factory.setText(new, of: item, style: edit)
            // Titles are named after their text; keep that readable in the timeline.
            if let first = new.first, edit.raw["name"] == nil, item.value("name") == old.first.map({ String($0.prefix(40)) }) { item.set("name", String(first.prefix(40))) }
        }
        try look.apply(edit, to: item, label: label)
    }

    private func transition(_ edit: Arguments, label: String) throws {
        guard let (item, after) = try neighbour(edit), let storyline = storyline(of: item), item.tag != "transition" else {
            throw BridgeError("Say which cut: after or before a clip of a storyline.")
        }
        let effect = try Effects.find(edit.optionalString("effect") ?? "Cross Dissolve", kinds: [.transition])
        let items = TimelineDocument.items(storyline), index = items.firstIndex { $0 === item }!, near = after ? index + 1 : index - 1
        if items.indices.contains(near), items[near].tag == "transition" { items[near].detach() }
        let duration = rate.snap(edit.optionalDouble("duration") ?? 1)
        guard duration > rate.frame else { throw BridgeError("A transition needs at least two frames.") }

        let filter = XMLElement("filter-video", ["ref": factory.effect(uid: effect.uid, name: effect.name), "name": effect.name])
        let new = XMLElement("transition", ["name": effect.name, "duration": duration.description], children: [filter])
        storyline.insertChild(new, at: after ? item.index + 1 : item.index)
        let now = TimelineDocument.items(storyline), place = now.firstIndex { $0 === new }!
        // Centred on a cut (the odd frame goes before it, as in Final Cut Pro), but entirely inside the only clip at either end of the storyline.
        leads[ObjectIdentifier(new)] = place == 0 ? .zero : place == now.count - 1 ? duration : rate.snap(duration.seconds / 2 + rate.frame.seconds / 4)
        try look.setParameters(of: filter, effect: effect, edit, on: new, label: label)
        name(new, edit)
    }

    private func marker(_ edit: Arguments) throws {
        let time = rate.snap(try edit.double("at")), item = edit.raw["clip"] == nil ? try storyItem(at: time) : try item(edit)
        let at = local(item) + time - start(of: item), kind = edit.optionalString("kind") ?? "marker"
        guard at >= local(item), at < local(item) + timeline.duration(item) else { throw BridgeError("\(time.shown) s is not inside \(title(item)).") }
        guard ["marker", "chapter", "to-do"].contains(kind) else { throw BridgeError("kind must be marker, chapter or to-do.") }
        let new = XMLElement(kind == "chapter" ? "chapter-marker" : "marker", ["start": at.description, "duration": rate.frame.description, "value": try edit.string("text")])
        if kind == "chapter" { new.set("posterOffset", "0s") }
        if kind == "to-do" { new.set("completed", "0") }
        item.insertInOrder(new)
    }

    private func compound(_ edit: Arguments) throws {
        let chosen = try clips(edit), name = try edit.string("name"), items = TimelineDocument.items(timeline.spine)
        let places = chosen.compactMap { clip in items.firstIndex { $0 === clip } }.sorted()
        guard places.count == chosen.count, let first = places.first, let last = places.last, !items[first...last].contains(where: { item in item.tag != "transition" && !chosen.contains { $0 === item } }) else {
            let outside = chosen.filter { clip in !items.contains { $0 === clip } }.map(title)
            throw BridgeError(outside.isEmpty ? "Give clips of the main story that follow each other without a gap in the list." : "Give only clips of the main story; what is connected to them comes along by itself. Not in the main story: \(outside.joined(separator: ", ")).")
        }
        for near in [first - 1, last + 1] where items.indices.contains(near) && items[near].tag == "transition" { drop(items[near]) }
        let id = factory.freshID(), duration = chosen.reduce(Time.zero) { $0 + timeline.duration($1) }
        let holder = XMLElement("ref-clip", ["ref": id, "name": name, "duration": duration.description])
        timeline.spine.insertChild(holder, at: items[first].index)
        let begin = items[first].time("offset") ?? .zero
        for item in items[first...last] { item.set("offset", ((item.time("offset") ?? .zero) - begin).description); item.detach() }
        timeline.add(resource: XMLElement("media", ["id": id, "name": name], children: [
            XMLElement("sequence", ["format": timeline.sequence.value("format") ?? "", "duration": duration.description, "tcStart": "0s", "tcFormat": timeline.sequence.value("tcFormat") ?? "NDF"],
                       children: [XMLElement("spine", children: Array(items[first...last]))]),
        ]))
        self.name(holder, edit)
    }

    // MARK: Checks

    /// A transition shows both clips at once, so each needs unused footage beyond the cut. Without it Final Cut Pro
    /// drops the transition on import.
    private func checkFootage(_ transition: XMLElement, in storyline: XMLElement) throws {
        let items = TimelineDocument.items(storyline), index = items.firstIndex { $0 === transition }!
        let before = index > 0 ? items[index - 1] : nil, after = index + 1 < items.count ? items[index + 1] : nil
        let duration = timeline.duration(transition), lead = leads[ObjectIdentifier(transition)] ?? .zero, tail = duration - lead
        guard before?.tag != "transition", after?.tag != "transition", before != nil || after != nil else { throw BridgeError("Two transitions cannot follow each other.") }
        if let before, after != nil {
            let spare = timeline.available(before).map { $0.upperBound - (local(before) + timeline.duration(before)) }
            if let spare, spare < tail { throw shortage(before, "after its end", spare, tail, transition, hint: "Trim its end") }
        }
        if let after, before != nil {
            let spare = timeline.available(after).map { local(after) - $0.lowerBound }
            if let spare, spare < lead { throw shortage(after, "before its start", spare, lead, transition, hint: "Set a later 'in'") }
        }
        for (clip, need) in [(before, lead), (after, tail)] {
            guard let clip, timeline.duration(clip) < need else { continue }
            throw BridgeError("The transition \(title(transition)) is longer than \(title(clip)).")
        }
    }

    private func shortage(_ clip: XMLElement, _ place: String, _ spare: Time, _ need: Time, _ transition: XMLElement, hint: String) -> BridgeError {
        BridgeError("The transition \(title(transition)) needs \(need.shown) s of unused footage \(place) in \(title(clip)), which has \(max(0, spare.shown)) s. \(hint) by \((need - max(spare, .zero)).shown) s, or make the transition shorter.")
    }

    private func verify() throws {
        guard !story.isEmpty else { throw BridgeError("The timeline would be empty.") }
        for storyline in storylines {
            for item in TimelineDocument.items(storyline) where item.tag == "transition" && !excused.contains(ObjectIdentifier(item)) { try checkFootage(item, in: storyline) }
        }
    }

    // MARK: Result

    /// A document with only this project, under a new name, so that importing it never replaces the original.
    func result(name: String?) -> XMLDocument {
        timeline.project.set("name", name ?? "\(timeline.project.value("name") ?? "Project") edited")
        for key in ["uid", "modDate", "id"] { timeline.project.set(key, nil) }
        let event = XMLElement("event", ["name": (timeline.project.parent as? XMLElement)?.value("name") ?? "Kurbel"])
        timeline.project.detach()
        event.addChild(timeline.project)
        let root = timeline.document.rootElement()!
        root.elements.filter { $0 !== timeline.resources }.forEach { $0.detach() }
        root.addChild(XMLElement("library", children: [event]))

        // Leave out the media of the other projects.
        var used: Set<String> = [], queue = [event]
        while let next = queue.popLast() {
            for element in [next] + next.descendants {
                for key in ["ref", "format", "tracking", "dataLocator"] {
                    guard let id = element.value(key), used.insert(id).inserted, let resource = timeline.resourcesByID[id] else { continue }
                    queue.append(resource)
                }
            }
        }
        timeline.resources.elements.filter { !used.contains($0.value("id") ?? "") }.forEach { $0.detach() }
        return timeline.document
    }
}
