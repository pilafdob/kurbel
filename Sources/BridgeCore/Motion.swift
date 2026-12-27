import Foundation

/// Reads and edits Motion documents (.motn, .moti, .moef, .motr). The format, OZML, is XML that Apple does not
/// document for current versions, so this changes and copies what is there and never invents structure.
public final class MotionDocument {
    static let extensions = ["motn", "moti", "moef", "motr"]
    private static let objectTags: Set = ["scenenode", "layer", "footage", "clip", "audio", "style"]

    let document: XMLDocument
    let root: XMLElement
    private let factories: [String: String]

    public init(data: Data) throws {
        document = try XMLDocument(data: data, options: [.nodePreserveAll, .nodeLoadExternalEntitiesNever])
        guard let root = document.rootElement(), root.name == "ozml" else { throw BridgeError("This is not a Motion document.") }
        self.root = root
        var names: [String: String] = [:]
        for factory in root.elements(forName: "factory") {
            if let id = factory.value("id") { names[id] = factory.elements(forName: "description").first?.stringValue }
        }
        factories = names
    }

    public convenience init(url: URL) throws {
        guard Self.extensions.contains(url.pathExtension) else { throw BridgeError("Not a Motion document: \(url.path)") }
        try self.init(data: Data(contentsOf: Self.file(url)))
    }

    /// Pixelmator Pro exports a folder called "Name.motn" with the real document and its media inside.
    static func file(_ url: URL) throws -> URL {
        var isFolder: ObjCBool = false
        guard extensions.contains(url.pathExtension), FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return url }
        let inside = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil).filter { extensions.contains($0.pathExtension) }
        guard inside.count == 1 else { throw BridgeError("\(url.path) is a folder with \(inside.count) Motion documents. Give the path of one of them.") }
        return inside[0]
    }

    func data() -> Data { document.data(type: "ozxmlscene", options: .nodePreserveAll) }
    public func write(to url: URL) throws { try data().write(to: url, options: .withoutOverwriting) }

    // MARK: Reading

    public func outline() throws -> JSON {
        let settings = root.elements(forName: "scene").first?.elements(forName: "sceneSettings").first
        var scene: JSON = [:]
        for key in ["width", "height", "duration", "frameRate"] {
            if let value = settings?.elements(forName: key).first?.stringValue { scene[key] = value }
        }
        let children = root.elements(forName: "scene").flatMap(objects(in:))
        return ["ozml_version": root.value("version") ?? "?", "scene": scene, "objects": children.map(describe),
                "published": try published().map(\.json)]
    }

    /// Direct child objects, looking through wrappers such as <group>.
    private func objects(in element: XMLElement) -> [XMLElement] {
        (element.children ?? []).compactMap { $0 as? XMLElement }.flatMap { child -> [XMLElement] in
            if Self.objectTags.contains(child.name ?? "") { return [child] }
            return child.name == "parameter" ? [] : objects(in: child)
        }
    }

    private func describe(_ element: XMLElement) -> JSON {
        var out: JSON = ["id": element.value("id") ?? "", "name": element.value("name") ?? ""]
        out["kind"] = element.value("factoryID").flatMap { factories[$0] } ?? element.name ?? ""
        if let timing = element.first("timing"), element.tag != "style" {
            let start = seconds(timing.value("in")), end = seconds(timing.value("out")) + 1 / fps
            // Anything else covers the whole project, or its times mean something different.
            if end > start { out["start"] = shown(start); out["end"] = shown(end) }
        }
        if let link = element.first("pathURL")?.stringValue ?? element.first("relativeURL")?.stringValue { out["media"] = link }
        if let text = textNode(of: element)?.stringValue { out["text"] = text }
        let children = objects(in: element)
        if !children.isEmpty { out["children"] = children.map(describe) }
        return out
    }

    public func parameters(of id: String, matching filter: String? = nil) throws -> [JSON] {
        let object = try object(id), origin = self.origin(of: object)
        var out: [JSON] = []
        func walk(_ element: XMLElement, _ path: [String]) {
            for parameter in element.elements(forName: "parameter") {
                let here = path + [parameter.value("name") ?? "?"], joined = here.joined(separator: "/")
                if let value = Self.current(parameter), filter.map({ joined.localizedCaseInsensitiveContains($0) }) ?? true {
                    var item: JSON = ["path": joined, "value": value]
                    let points = keypoints(parameter)
                    if points.count > 1 { item["keyframes"] = points.prefix(40).map { ["at": shown(seconds($0.time) + origin), "value": $0.value] as JSON } }
                    out.append(item)
                }
                walk(parameter, here)
            }
        }
        walk(object, [])
        // Newer documents leave out what is at its default, but these can still be set.
        if canMove(object) {
            let known = Set(out.compactMap { $0["path"] as? String })
            for (path, value) in Self.standard.sorted(by: { $0.key < $1.key }) where !known.contains(path) && filter.map({ path.localizedCaseInsensitiveContains($0) }) ?? true {
                if (try? parameter(path, of: id, adding: false)) == nil { out.append(["path": path, "value": value]) }
            }
        }
        return out
    }

    /// Position, scale, rotation and opacity, which every visible object has. Their ids and flags are the same in all of
    /// the 1,100 documents of version 5.11 and later that ship with Motion and Final Cut Pro.
    private static let standard: [String: String] = {
        var out = ["Properties/Blending/Opacity": "1"]
        for axis in ["X", "Y", "Z"] { for (part, value) in ["Position": "0", "Rotation": "0", "Scale": "1"] { out["Properties/Transform/\(part)/\(axis)"] = value } }
        return out
    }()
    private static let standardIDs = ["Properties": 1, "Transform": 100, "Position": 101, "Scale": 105, "Rotation": 109, "Blending": 200, "Opacity": 202, "X": 1, "Y": 2, "Z": 3]

    private func canMove(_ object: XMLElement) -> Bool {
        (root.value("version") ?? "").hasPrefix("5.1") && (["layer", "group"].contains(object.tag) || ["Text", "Shape", "Image", "Generator", "Text Generator", "Replicator", "Emitter", "Clone Layer"].contains(kind(object)))
    }

    private func addStandard(_ path: String, to object: XMLElement) -> XMLElement {
        path.split(separator: "/").map(String.init).reduce(object) { holder, name in
            let id = Self.standardIDs[name]!, all = holder.elements(forName: "parameter")
            if let known = all.first(where: { $0.value("id") == "\(id)" }) { return known }
            let last = path.hasSuffix("/" + name), new = XMLElement("parameter", ["name": name, "id": "\(id)", "flags": last ? "8606711824" : "8589938704"])
            if last { new.set("default", Self.standard[path]); new.set("value", Self.standard[path]) }
            else if ["Position", "Scale", "Rotation"].contains(name) { let fold = XMLElement(name: "foldFlags"); fold.stringValue = "15"; new.addChild(fold) }
            let next = all.first { ($0.value("id").flatMap(Int.init) ?? 0) > id }
            holder.insertChild(new, at: next?.index ?? holder.childCount)
            return new
        }
    }

    /// The parameters a template offers in Final Cut Pro, with the keys FCPXML needs.
    ///
    /// A key is 9999, the ids of the objects from the top down to the published one, then the ids of the parameter.
    /// Filters, behaviours, text styles and the widgets of a rig add a number of their own in between. This was found by
    /// importing every kind of published object and seeing which keys fcptool accepted. Masks and text materials were
    /// never accepted, so they are left out.
    func published() throws -> [Effect.Parameter] {
        guard let scene = root.first("scene"), let settings = scene.first("publishSettings") else { return [] }
        var objects: [String: XMLElement] = [:]
        for element in scene.descendants where element.tag != "parameter" { if let id = element.value("id"), objects[id] == nil { objects[id] = element } }
        return settings.elements(forName: "target").compactMap { target in
            guard let id = target.value("object"), let object = objects[id], let channel = target.value("channel"), let name = target.value("name") else { return nil }
            var path: [String] = [], next: XMLElement? = object
            while let element = next, element !== scene {
                guard let id = element.value("id"), !["mask", "material"].contains(element.tag) else { return nil }
                let parent = element.parent as? XMLElement
                path.insert(id, at: 0)
                if let link = Self.link(element, in: parent, kind: kind) { path.insert(link, at: 0) }
                next = parent
            }
            let parts = channel.split(separator: "/").filter { $0 != "." }.map(String.init)
            var parameter: XMLElement? = object
            for part in parts { parameter = parameter?.elements(forName: "parameter").first { $0.value("id") == part } }
            // Text and fonts are set through the title itself.
            if parameter?.first("text") != nil || parameter?.first("font") != nil { return nil }
            return Self.describe(parameter, name: name, key: (["9999"] + path + parts).joined(separator: "/"), object: object)
        }
    }

    private func kind(_ element: XMLElement?) -> String { element?.value("factoryID").flatMap { factories[$0] } ?? "" }

    private static func link(_ element: XMLElement, in parent: XMLElement?, kind: (XMLElement?) -> String) -> String? {
        switch element.tag {
        case "filter": "3"
        case "behavior": "4"
        case "style": "5"
        default: kind(parent) == "Rig" ? "100" : kind(parent) == "Emitter" ? "300" : nil
        }
    }

    private static func describe(_ parameter: XMLElement?, name: String, key: String, object: XMLElement) -> Effect.Parameter {
        var out = Effect.Parameter(name: name, key: key)
        guard let parameter else { return out }
        out.value = parameter.value("value")
        out.choices = parameter.elements(forName: "entry").compactMap { entry in
            guard let name = entry.value("name"), let tag = entry.value("tag").flatMap(Int.init) else { return nil }
            return (name, tag)
        }
        if !out.choices.isEmpty { out.type = "choice"; return out }
        if parameter.value("name") == "Source Media" { out.type = "media"; out.value = nil; return out }
        if out.value == nil {
            // Channels at their default are left out of the file, so the name has to help.
            let inside = Set(parameter.elements(forName: "parameter").compactMap { $0.value("name") })
            let color = !inside.isDisjoint(with: ["Red", "Green", "Blue"]) || [name, parameter.value("name") ?? ""].contains { $0.localizedCaseInsensitiveContains("colo") || $0.hasPrefix("Remap") }
            out.type = color ? "color" : "point"
        } else if object.tag == "scenenode", let snapshots = object.elements(forName: "parameter").first(where: { $0.value("id") == "2" })?.elements(forName: "parameter").first(where: { $0.value("id") == "101" }) {
            // A rig's slider goes from its lowest to its highest snapshot, whatever numbers Final Cut Pro shows beside it.
            let stops = snapshots.elements(forName: "parameter").compactMap { $0.elements(forName: "parameter").first { $0.value("name") == "Value" }?.value("value").flatMap(Double.init) }
            if let low = stops.min(), let high = stops.max(), low < high { out.range = String(format: "%g to %g", low, high) }
        }
        return out
    }

    // MARK: Editing

    public func setText(_ text: String, of id: String) throws {
        let element = try object(id)
        guard let node = textNode(of: element), let holder = node.parent as? XMLElement else { throw BridgeError("Object \(id) has no text.") }
        node.stringValue = text

        // Keep the look that covered most of the old text, and stretch it over the new text.
        let runs = element.elements(forName: "styleRun")
        if let main = runs.max(by: { (Int($0.value("length") ?? "") ?? 0) < (Int($1.value("length") ?? "") ?? 0) }) {
            runs.filter { $0 !== main }.forEach { $0.detach() }
            main.set("offset", "0"); main.set("length", "\(text.utf16.count)")
        }
        // Older documents also list every character with its kerning.
        let characters = holder.elements(forName: "object")
        guard !characters.isEmpty else { return }
        characters.forEach { $0.detach() }
        for (index, unit) in text.utf16.enumerated() {
            let kerning = XMLElement("parameter", ["name": "Kerning", "id": "\(index + 1)", "flags": "16", "default": "0", "value": "0"])
            holder.insertChild(XMLElement("object", ["value": "\(unit)"], children: [kerning]), at: node.index + 1 + index)
        }
    }

    /// Sets a fixed value. If the parameter was animated, the animation is gone.
    public func setParameter(_ path: String, of id: String, to value: String) throws {
        guard Double(value) != nil else { throw BridgeError("Parameter values are numbers, not '\(value)'.") }
        fix(try valueParameter(path, of: id), at: value)
    }

    private func fix(_ parameter: XMLElement, at value: String) {
        let curve = parameter.first("curve")
        if parameter.value("value") == nil { parameter.set("default", curve?.value("default") ?? value) }
        parameter.set("value", value)
        curve?.detach()
    }

    private func valueParameter(_ path: String, of id: String) throws -> XMLElement {
        let parameter = try self.parameter(path, of: id)
        guard Self.current(parameter) != nil else { throw BridgeError("'\(path)' is a group, not a value. List the parameters to find the one inside it.") }
        return parameter
    }

    /// Replaces the animation of a parameter. Times are project seconds; the value moves in straight lines between them.
    public func setKeyframes(_ path: String, of id: String, _ points: [(at: Double, value: Double)]) throws {
        let parameter = try valueParameter(path, of: id), origin = origin(of: try object(id))
        guard points.count > 1 else { throw BridgeError("An animation needs at least two keyframes. For one fixed value, use value.") }
        guard parameter.first("curve_X") == nil else { throw BridgeError("'\(path)' follows a path, which cannot be keyframed here.") }
        let sorted = points.sorted { $0.at < $1.at }, first = String(format: "%.10g", sorted[0].value)
        let curve = parameter.first("curve") ?? XMLElement("curve", ["type": "1", "default": parameter.value("default") ?? first])
        curve.setChildren([XMLElement(name: "numberOfKeypoints")])
        curve.first("numberOfKeypoints")!.stringValue = "\(sorted.count)"
        curve.set("value", first)
        for point in sorted {
            let time = XMLElement(name: "time"), value = XMLElement(name: "value")
            time.stringValue = written(point.at - origin); value.stringValue = String(format: "%.10g", point.value)
            curve.addChild(XMLElement("keypoint", ["interpolation": "1", "flags": "0"], children: [time, value]))
        }
        if curve.parent == nil { parameter.addChild(curve) }
        parameter.set("value", nil); parameter.set("default", nil)
    }

    /// Moves an object to another start, with everything inside it and its animation, or changes only where it ends.
    public func setTiming(of id: String, start: Double?, end: Double?) throws {
        let object = try object(id)
        guard let timing = object.first("timing") else { throw BridgeError("Object \(id) has no place in time.") }
        if let start {
            let shift = start - seconds(timing.value("in"))
            // Everything inside has project times too. Media clips do not: they count from the start of their file.
            for part in ([object] + object.descendants) where part.tag != "clip" {
                guard let timing = part.first("timing") else { continue }
                for key in ["in", "out", "offset"] where timing.value(key) != nil { timing.set(key, written(seconds(timing.value(key)) + shift)) }
            }
        }
        if let end {
            guard end > seconds(timing.value("in")) else { throw BridgeError("The end must come after the start.") }
            timing.set("out", written(end - 1 / fps))
        }
    }

    /// Shows another file in a drop zone, image or movie layer.
    public func setMedia(_ url: URL, of id: String, info: MediaInfo) throws {
        var clip = try object(id)
        if clip.tag != "clip" {
            let link = clip.descendants.first { $0.tag == "parameter" && $0.value("name") == "Source Media" && $0.value("value") != nil }
            guard let source = link?.value("value"), source != "0" else { throw BridgeError("Object \(id) shows no media. Drop zones and images do; look for kind Image, or for objects with media.") }
            clip = try object(source)
        }
        guard info.hasVideo else { throw BridgeError("\(url.lastPathComponent) has no picture.") }
        guard let link = clip.first("pathURL") ?? clip.first("relativeURL") else { throw BridgeError("Object \(id) does not refer to a file.") }
        let path = XMLElement(name: "pathURL")
        path.stringValue = url.absoluteString
        clip.replaceChild(at: link.index, with: path)
        let frames = info.isStill ? 1 : max(1, Int((info.duration * (info.fps > 0 ? info.fps : fps)).rounded(.down)))
        for (tag, value) in ["missingWidth": "\(info.width)", "missingHeight": "\(info.height)", "missingDuration": "\(info.isStill ? 1 / fps : info.duration)", "creationDuration": "\(frames)"] { clip.first(tag)?.stringValue = value }
        clip.first("timing")?.set("out", written(info.isStill ? 0 : info.duration - 1 / fps))
        for parameter in clip.descendants where parameter.tag == "parameter" {
            switch parameter.value("name") {
            case "Fixed Width": parameter.set("value", "\(info.width)")
            case "Fixed Height": parameter.set("value", "\(info.height)")
            case "Frame Rate" where info.fps > 0: parameter.set("value", "\(info.fps)")
            default: break
            }
        }
        clip.set("name", url.deletingPathExtension().lastPathComponent)
    }

    /// Points media stored beside the document at its full path, so that the document works from another folder.
    public func anchorMedia(in folder: URL) {
        for clip in root.descendants where clip.tag == "clip" {
            guard let link = clip.first("relativeURL"), let path = link.stringValue, path.contains("/"), !path.hasPrefix("/") else { continue }
            let whole = XMLElement(name: "pathURL")
            whole.stringValue = folder.absoluteString + path
            clip.replaceChild(at: link.index, with: whole)
        }
    }

    /// Copies the files the document shows into a Media folder beside the new document.
    func collectMedia(from source: URL, into folder: URL) throws {
        let media = folder.appendingPathComponent("Media")
        for clip in root.descendants where clip.tag == "clip" {
            guard let link = clip.first("relativeURL") ?? clip.first("pathURL"), let text = link.stringValue else { continue }
            // An image sequence is written as "name_[###].png:1:14" and stands for all files of its folder.
            let sequence = text.range(of: #":\d+:\d+$"#, options: .regularExpression)
            guard let file = URL(string: String(text[..<(sequence?.lowerBound ?? text.endIndex)]), relativeTo: source)?.absoluteURL, file.isFileURL else { continue }
            let folderOfFile = file.deletingLastPathComponent()
            let files = sequence == nil ? [file] : (try? FileManager.default.contentsOfDirectory(at: folderOfFile, includingPropertiesForKeys: nil)) ?? []
            // Names without a file, such as "Drop Zone.tiff", are Motion's own placeholders.
            guard files.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }), !files.isEmpty else { continue }
            try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
            for file in files where !FileManager.default.fileExists(atPath: media.appendingPathComponent(file.lastPathComponent).path) {
                try FileManager.default.copyItem(at: file, to: media.appendingPathComponent(file.lastPathComponent))
            }
            let relative = XMLElement(name: "relativeURL")
            relative.stringValue = "Media/" + (text.components(separatedBy: "/").last ?? "")
            clip.replaceChild(at: link.index, with: relative)
        }
    }

    // MARK: Objects

    /// Ids are also written into behaviours, links and published settings. Short ones look like ordinary numbers, so
    /// only long ones are recognised as parameter values.
    private static func refers(_ element: XMLElement, to ids: Set<String>) -> Bool {
        if let object = element.value("object"), ids.contains(object) { return true }
        return element.tag == "parameter" && element.value("value").map { $0.count > 4 && ids.contains($0) } ?? false
    }
    private static func owned(_ object: XMLElement) -> [XMLElement] {
        ([object] + object.descendants).filter { !["parameter", "factory"].contains($0.tag) && $0.value("id") != nil }
    }

    public func remove(_ id: String) throws {
        let object = try object(id), ids = Set(Self.owned(object).compactMap { $0.value("id") }), inside = Set(object.descendants.map(ObjectIdentifier.init))
        let users = root.descendants.filter { !inside.contains(ObjectIdentifier($0)) && $0 !== object && Self.refers($0, to: ids) }
        let blocking = users.filter { $0.tag != "target" }
        guard blocking.isEmpty else {
            let names = Set(blocking.compactMap { user in sequence(first: user) { $0.parent as? XMLElement }.first { !["parameter", "affecting"].contains($0.tag) && $0.value("name") != nil }?.value("name") })
            throw BridgeError("Other objects depend on '\(object.value("name") ?? id)': \(names.sorted().joined(separator: ", ")). Make it invisible instead, with Properties/Blending/Opacity at 0.")
        }
        users.forEach { $0.detach() }
        object.detach()
    }

    /// Copies an object with everything in it, in front of the original. Returns the new id.
    public func duplicate(_ id: String, name: String) throws -> String {
        let object = try object(id), copy = object.copy() as! XMLElement
        guard let parent = object.parent as? XMLElement else { throw BridgeError("Object \(id) cannot be copied.") }
        var next = (root.descendants.filter { $0.tag != "parameter" }.compactMap { $0.value("id").flatMap(Int.init) }.max() ?? 10_000) + 1, new: [String: String] = [:]
        for part in Self.owned(copy) { new[part.value("id")!] = "\(next)"; next += 1 }
        for part in [copy] + copy.descendants {
            if part.tag != "parameter", let old = part.value("id"), let fresh = new[old] { part.set("id", fresh) }
            for key in ["object", "style"] { if let old = part.value(key), let fresh = new[old] { part.set(key, fresh) } }
            if part.tag == "parameter", let old = part.value("value"), old.count > 4, let fresh = new[old] { part.set("value", fresh) }
        }
        copy.set("name", name)
        parent.insertChild(copy, at: object.index)
        return copy.value("id")!
    }

    // MARK: Publishing

    /// Sets a parameter by the name it has in Final Cut Pro.
    public func setPublished(_ name: String, to raw: Any) throws {
        guard let parameter = try published().first(where: { $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }),
              let target = root.first("scene")?.first("publishSettings")?.elements(forName: "target").first(where: { $0.value("name") == parameter.name }) else {
            throw BridgeError("Nothing is published as '\(name)'. Published: \(try published().map(\.name).joined(separator: ", ")).")
        }
        var element = try object(target.value("object") ?? "")
        for part in (target.value("channel") ?? "").split(separator: "/") where part != "." {
            guard let next = element.elements(forName: "parameter").first(where: { $0.value("id") == String(part) }) else {
                throw BridgeError("'\(name)' is at its default and not stored in the file, so it cannot be changed here. It can be set on the title or effect in Final Cut Pro.")
            }
            element = next
        }
        let values = try Effects.value(raw, for: parameter).split(separator: " ").map(String.init)
        if values.count == 1, Self.current(element) != nil { return fix(element, at: values[0]) }
        let parts = element.elements(forName: "parameter").filter { Self.current($0) != nil && $0.value("name") != "Color Space" }
        guard parts.count >= values.count else { throw BridgeError("'\(name)' is a colour or point that keeps its default in the file, so it cannot be changed here. If it is published, set it in the timeline with 'parameters' of the title in fcp_build_timeline or fcp_timeline_edit.") }
        for (part, value) in zip(parts, values) { fix(part, at: value) }
    }

    /// Offers a parameter in Final Cut Pro's inspector.
    public func publish(_ path: String, of id: String, as name: String) throws {
        var channel: [String] = [], next: XMLElement? = try parameter(path, of: id)
        while let element = next, element.tag == "parameter" { channel.insert(element.value("id") ?? "", at: 0); next = element.parent as? XMLElement }
        guard let settings = root.first("scene")?.first("publishSettings") else { throw BridgeError("This document has no place for published parameters. Start from a template or a current Motion project.") }
        guard !settings.elements(forName: "target").contains(where: { $0.value("name") == name }) else { throw BridgeError("'\(name)' is already published.") }
        settings.addChild(XMLElement("target", ["object": id, "channel": "./" + channel.joined(separator: "/"), "name": name]))
    }

    // MARK: Time and curves

    /// Old documents count frames; newer ones write value, scale, flags and epoch.
    private var countsFrames: Bool { (root.value("version").flatMap(Double.init) ?? 5) < 5 }

    private var fps: Double {
        let settings = root.first("scene")?.first("sceneSettings")
        let rate = settings?.first("frameRate")?.stringValue.flatMap(Double.init) ?? 30
        return settings?.first("NTSC")?.stringValue == "1" && rate == rate.rounded() ? rate * 1000 / 1001 : rate
    }

    private func seconds(_ text: String?) -> Double {
        let parts = (text ?? "0").split(separator: " ").compactMap { Double($0) }
        if parts.count > 1 { return parts[1] > 0 ? parts[0] / parts[1] : 0 }
        return (parts.first ?? 0) / fps
    }

    /// On a whole frame, in the document's own notation.
    private func written(_ seconds: Double) -> String {
        let frames = (seconds * fps).rounded()
        return countsFrames ? "\(Int(frames))" : "\(Int((frames / fps * 120_000).rounded())) 120000 1 0"
    }
    private func shown(_ seconds: Double) -> Double { (seconds * 1000).rounded() / 1000 }

    /// Keyframes count from the object's own zero.
    private func origin(of object: XMLElement) -> Double { seconds(object.first("timing")?.value("offset")) }

    static func current(_ parameter: XMLElement) -> String? { parameter.value("value") ?? parameter.first("curve")?.value("value") }

    private func keypoints(_ parameter: XMLElement) -> [(time: String, value: Double)] {
        (parameter.first("curve")?.elements(forName: "keypoint") ?? []).compactMap { point in
            guard let time = point.first("time")?.stringValue, let value = point.first("value")?.stringValue.flatMap(Double.init) else { return nil }
            return (time, value)
        }
    }

    /// Sets the Red, Green and Blue values inside a colour parameter such as "Face/Color".
    public func setColor(_ path: String, of id: String, to color: Color) throws {
        for (name, value) in zip(["Red", "Green", "Blue"], color.components) {
            try setParameter("\(path)/\(name)", of: id, to: String(format: "%.6g", value))
        }
    }

    private func object(_ id: String) throws -> XMLElement {
        var found: [XMLElement] = []
        func search(_ element: XMLElement) {
            for child in objects(in: element) {
                if child.value("id") == id { found.append(child) }
                search(child)
            }
        }
        root.elements(forName: "scene").forEach(search)
        guard let first = found.first else { throw BridgeError("No object with id \(id). Inspect the document to see its objects.") }
        guard found.count == 1 else { throw BridgeError("Several objects share id \(id), so it is not safe to edit.") }
        return first
    }

    private func parameter(_ path: String, of id: String, adding: Bool = true) throws -> XMLElement {
        var matches = [try object(id)]
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            matches = matches.flatMap { $0.elements(forName: "parameter") }.filter { $0.value("name") == String(part) }
        }
        if adding, matches.isEmpty, Self.standard[path] != nil, let object = try? object(id), canMove(object) { return addStandard(path, to: object) }
        guard let first = matches.first, first.name == "parameter" else { throw BridgeError("Object \(id) has no parameter '\(path)'.") }
        guard matches.count == 1 else { throw BridgeError("'\(path)' matches \(matches.count) parameters in object \(id), so it is not safe to edit.") }
        return first
    }

    /// Text sits directly in old text objects and inside the "Text" parameter in newer ones.
    private func textNode(of element: XMLElement) -> XMLElement? {
        if let direct = element.elements(forName: "text").first { return direct }
        func search(_ parent: XMLElement) -> XMLElement? {
            for parameter in parent.elements(forName: "parameter") {
                if let text = parameter.elements(forName: "text").first ?? search(parameter) { return text }
            }
            return nil
        }
        return search(element)
    }
}

public enum MotionTemplates {
    /// Saves a document where Final Cut Pro finds templates, always in a category of our own and with its media beside it.
    static func install(_ document: MotionDocument, name: String, from source: URL, in templates: URL = userFolder) throws -> (file: URL, uid: String) {
        let folders = ["moti": "Titles", "motn": "Generators", "moef": "Effects", "motr": "Transitions"]
        guard let kind = folders[source.pathExtension] else { throw BridgeError("Not a Motion document: \(source.path)") }
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains(where: { "/:".contains($0) }) else { throw BridgeError("'\(name)' cannot be a template name.") }
        let path = "\(kind).localized/\(Product.name)/\(name)", folder = templates.appendingPathComponent(path)
        guard !FileManager.default.fileExists(atPath: folder.path) else { throw BridgeError("A template called '\(name)' is already installed. Choose another name.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try document.collectMedia(from: source.deletingLastPathComponent(), into: folder)
            let file = folder.appendingPathComponent("\(name).\(source.pathExtension)")
            try document.write(to: file)
            return (file, "~/\(path)/\(file.lastPathComponent)")
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Where the user's own templates live.
    public static let userFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Motion Templates.localized")

    /// Templates in Motion, Final Cut Pro and the user's Movies folder.
    public static func find(matching query: String?, limit: Int) -> [JSON] {
        let finalCut = CreatorApp.finalCut.url?.appendingPathComponent("Contents/PlugIns/MediaProviders/MotionEffect.fxp/Contents/Resources")
        let roots = [
            userFolder,
            CreatorApp.motion.url?.appendingPathComponent("Contents/Resources/Templates.localized"),
            finalCut?.appendingPathComponent("METemplates.localized"), finalCut?.appendingPathComponent("PETemplates.localized"),
        ].compactMap { $0 }
        let words = (query ?? "").lowercased().split(separator: " ")
        var out: [JSON] = []
        for root in roots {
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            while let url = files?.nextObject() as? URL {
                guard MotionDocument.extensions.contains(url.pathExtension) else { continue }
                let shown = url.path.dropFirst(root.path.count + 1).replacingOccurrences(of: ".localized", with: "")
                guard words.allSatisfy(shown.lowercased().contains) else { continue }
                out.append(["name": shown, "path": url.path])
                if out.count >= limit { return out }
            }
        }
        return out
    }
}
