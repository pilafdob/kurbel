import AppKit
import BridgeCore
import Foundation

/// Image work in Pixelmator Pro. Files are opened as working copies, so the user's originals never change.
enum Pixelmator {
    static let app = ScriptedApp.pixelmator
    private static let lock = NSLock()
    /// Documents this process opened, with the folder of their working copy.
    private static var opened: [String: URL?] = [:]

    // MARK: Documents

    static func open(_ path: String) throws -> JSON {
        let source = try Paths.existing(path)
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("creator-bridge/documents/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let copy = folder.appendingPathComponent(source.lastPathComponent)
            try WorkingCopy.create(from: source, to: copy)
            return try app.session {
                let before = Set(try documents().compactMap { $0["id"] as? String })
                try app.call("open", on: app.fileReference(copy))
                // Opening answers before the document is ready.
                for _ in 0..<60 {
                    if let id = try documents().compactMap({ $0["id"] as? String }).first(where: { !before.contains($0) }) {
                        remember(id, folder)
                        return try outline(id)
                    }
                    usleep(250_000)
                }
                throw BridgeError("Pixelmator Pro did not open \(source.lastPathComponent). It may be showing a dialog, or the format is not supported.")
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func create(width: Double, height: Double, resolution: Double?) throws -> JSON {
        guard (1...20000).contains(width), (1...20000).contains(height) else { throw BridgeError("Width and height must be 1 to 20000 pixels.") }
        return try app.session {
            var properties: JSON = ["width": width, "height": height]
            properties["resolution"] = resolution
            let before = Set(try documents().compactMap { $0["id"] as? String })
            _ = try app.make("document", in: app.root, properties: properties)
            guard let id = try documents().compactMap({ $0["id"] as? String }).first(where: { !before.contains($0) }) else {
                throw BridgeError("Pixelmator Pro did not create a document.")
            }
            remember(id, nil)
            return try outline(id)
        }
    }

    static func close(_ id: String, discardUserChanges: Bool) throws {
        try app.session {
            try checkOwner(id, allowed: discardUserChanges)
            try app.call("close", on: try document(id), ["saving": "no"])
        }
        lock.lock(); defer { lock.unlock() }
        if let folder = opened.removeValue(forKey: id) ?? nil { try? FileManager.default.removeItem(at: folder) }
    }

    private static func remember(_ id: String, _ folder: URL?) { lock.lock(); opened[id] = .some(folder); lock.unlock() }
    private static func isOurs(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return opened[id] != nil }

    /// Documents the user opened are only changed when they agreed.
    private static func checkOwner(_ id: String, allowed: Bool) throws {
        guard isOurs(id) || allowed else {
            throw BridgeError("Document \(id) was not opened by these tools, so it is probably the user's own work. Ask them first, then repeat with user_document true. Or open its file with pixelmator_open to work on a copy.")
        }
    }

    // MARK: Reading

    static func document(_ id: String) throws -> ScriptedApp.Reference { try app.element("document", .id(id), of: app.root) }

    static func documents() throws -> [JSON] {
        let all = try app.properties(of: try app.element("document", .all, of: app.root))
        return (all as? [JSON] ?? []).map { item in
            var short = item.filter { ["id", "name", "width", "height", "resolution", "bits_per_channel", "color_profile"].contains($0.key) }
            short["opened_by_bridge"] = isOurs(item["id"] as? String ?? "")
            return short
        }
    }

    static func outline(_ id: String) throws -> JSON {
        var report = try documents().first { $0["id"] as? String == id } ?? ["id": id]
        report["layers"] = try layers(of: try document(id)).map(\.short)
        return report
    }

    struct Layer {
        let id: String, name: String, kind: String, reference: ScriptedApp.Reference
        let properties: JSON
        var children: [Layer] = []

        var withInner: [Layer] { [self] + children.flatMap(\.withInner) }

        /// What an outline shows: the essentials, and only settings that differ from the usual.
        var short: JSON {
            var result: JSON = ["id": id, "name": name, "type": kind, "bounds": properties["bounds"] ?? NSNull()]
            if let opacity = properties["opacity"] as? Int, opacity != 100 { result["opacity"] = opacity }
            if properties["visible"] as? Bool == false { result["visible"] = false }
            if properties["locked"] as? Bool == true { result["locked"] = true }
            if let mode = properties["blend_mode"] as? String, !["normal", "pass through"].contains(mode) { result["blend_mode"] = mode }
            if let text = properties["text_content"] as? String { result["text"] = text }
            if !children.isEmpty { result["layers"] = children.map(\.short) }
            return result
        }
    }

    static func layers(of owner: ScriptedApp.Reference) throws -> [Layer] {
        let all = try app.properties(of: try app.element("layer", .all, of: owner)) as? [JSON] ?? []
        return try all.compactMap { properties in
            guard let id = properties["id"] as? String else { return nil }
            let kind = properties["class"] as? String ?? "layer"
            let reference = ScriptedApp.Reference(descriptor: try app.element("layer", .id(id), of: owner).descriptor, kind: kind)
            var layer = Layer(id: id, name: properties["name"] as? String ?? "", kind: kind, reference: reference, properties: properties)
            if kind == "group layer" { layer.children = try layers(of: reference) }
            return layer
        }
    }

    /// Finds a layer by id, or by name when only one has it.
    static func layer(_ wanted: String, in document: ScriptedApp.Reference) throws -> Layer {
        func flat(_ layers: [Layer]) -> [Layer] { layers.flatMap { [$0] + flat($0.children) } }
        let all = flat(try layers(of: document))
        if let match = all.first(where: { $0.id == wanted }) { return match }
        let named = all.filter { $0.name == wanted }
        if named.count == 1 { return named[0] }
        throw BridgeError(named.isEmpty ? "No layer '\(wanted)'. Layers: \(all.map { "\($0.name) (\($0.id))" }.joined(separator: ", "))."
                                        : "\(named.count) layers are called '\(wanted)'. Use an id: \(named.map(\.id).joined(separator: ", ")).")
    }

    static func details(_ id: String, layer wanted: String) throws -> JSON {
        try app.session {
            let layer = try layer(wanted, in: try document(id))
            var report = layer.properties
            for part in ["color_adjustments", "styles"] {
                report[part] = try readAll(try app.property(part, of: layer.reference))
            }
            if layer.kind == "text layer" { report["text_style"] = try readAll(try app.property("text content", of: layer.reference)) }
            report["effects"] = try app.properties(of: try app.element("effect", .all, of: layer.reference))
            if !layer.children.isEmpty { report["layers"] = layer.children.map(\.short) }
            return report
        }
    }

    /// Reads an object that offers no combined "properties" record one property at a time.
    private static func readAll(_ reference: ScriptedApp.Reference) throws -> JSON {
        var result: JSON = [:]
        for (name, _) in try app.dictionary().properties(of: reference.kind) {
            guard let value = try? app.get(try app.property(name, of: reference)), !(value is NSNull) else { continue }
            result[ScriptingDictionary.underscored(name)] = value
        }
        return result
    }

    // MARK: Editing

    /// Steps that map directly to one command: its name in the dictionary, and whether it works on a layer or on the
    /// whole document. A document command that is given a layer applies to that layer, by selecting it first.
    static let commands: [String: (name: String, onLayer: Bool)] = [
        "detect_face": ("detect face", false), "detect_qr_code": ("detect QR code", false),
        "auto_levels_contrast": ("auto levels contrast", false), "auto_levels_color": ("auto levels color", false),
        "auto_curves_contrast": ("auto curves contrast", false), "auto_curves_color": ("auto curves color", false),
        "remove_background": ("remove background", false), "enhance": ("enhance", false), "denoise": ("denoise", false), "deband": ("deband", false),
        "super_resolution": ("super resolution", false), "match_colors": ("match colors", false), "auto_white_balance": ("auto white balance", false),
        "auto_light": ("auto light", false), "auto_color_balance": ("auto color balance", false), "auto_hue_and_saturation": ("auto hue and saturation", false),
        "crop": ("crop", false), "resize_image": ("resize image", false), "resize_canvas": ("resize canvas", false), "trim_canvas": ("trim canvas", false),
        "reveal_canvas": ("reveal canvas", false), "rotate_left": ("rotate left", false), "rotate_right": ("rotate right", false), "rotate_180": ("rotate 180", false),
        "flip_horizontally": ("flip horizontally", false), "flip_vertically": ("flip vertically", false),
        "change_color_profile": ("change color profile", false), "change_color_depth": ("change color depth", false), "replace_text": ("replace", false),
        "select_subject": ("select subject", false), "select_color_range": ("select color range", false), "draw_selection": ("draw selection", false),
        "draw_elliptical_selection": ("draw elliptical selection", false), "invert_selection": ("invert selection", false), "refine_selection": ("refine selection", false),
        "smart_refine_selection": ("smart refine selection", false), "deselect": ("deselect", false), "fill": ("fill", false), "clear": ("clear", false),
        "merge_all": ("merge all", false), "merge_visible": ("merge visible", false), "ungroup": ("ungroup", false), "undo": ("undo", false),
        "load_selection": ("load selection", true), "mask": ("mask", true), "unmask": ("unmask", true), "replace_image": ("replace image", true),
        "convert_into_shape": ("convert into shape", true), "convert_into_pixels": ("convert into pixels", true), "decontaminate_colors": ("decontaminate colors", true),
        "apply_color_adjustments_preset": ("apply color adjustments preset", true), "apply_effects_preset": ("apply effects preset", true),
        "duplicate": ("duplicate", true), "delete": ("delete", true),
    ]
    static let otherSteps = ["add", "set", "move", "group"]

    static func edit(_ id: String, steps: [Arguments], userDocument: Bool) throws -> JSON {
        guard !steps.isEmpty else { throw BridgeError("Give at least one step.") }
        return try app.session {
            try checkOwner(id, allowed: userDocument)
            let document = try document(id)
            var aliases: [String: String] = [:]
            var results: [JSON] = []
            for (index, step) in steps.enumerated() {
                do {
                    var result = try run(step, in: document, aliases: &aliases)
                    result["do"] = step.raw["do"]
                    results.append(result)
                } catch {
                    throw BridgeError("Step \(index + 1) of \(steps.count) failed: \(error)\(index > 0 ? " The \(index) steps before it were applied." : " Nothing was changed.")")
                }
            }
            // The whole outline can be hundreds of lines, and an agent makes dozens of edits. pixelmator_inspect shows it on request.
            let touched = Set(results.compactMap { $0["layer"] as? String }), all = try layers(of: document).flatMap(\.withInner)
            let changed = all.filter { touched.contains($0.id) }.map { layer -> JSON in var one = layer.short; one["layers"] = layer.children.isEmpty ? nil : "\(layer.children.count) inside"; return one }
            return ["steps": results, "changed": changed, "layers_in_document": all.count]
        }
    }

    static func layerCreation(_ type: String, in owner: ScriptedApp.Reference) throws -> (kind: String, container: ScriptedApp.Reference) {
        var kind = ScriptingDictionary.spaced(type)
        if !kind.hasSuffix(" layer") { kind += ["rectangle", "rounded rectangle", "ellipse", "polygon", "star", "line"].contains(kind) ? " shape layer" : " layer" }
        guard try app.dictionary().isKind(kind, of: "layer"), kind != "layer" else {
            throw BridgeError("Cannot add '\(kind)'. Types: \(try app.dictionary().subclasses(of: "layer").map(ScriptingDictionary.underscored).joined(separator: ", ")).")
        }
        // Pixelmator requires “beginning of layers” for shapes. The bare owner can reject subclasses with -10024.
        if try app.dictionary().isKind(kind, of: "shape layer") {
            return (kind, try app.element("layer", .all, of: owner))
        }
        return (kind, owner)
    }

    private static func run(_ step: Arguments, in document: ScriptedApp.Reference, aliases: inout [String: String]) throws -> JSON {
        let action = try step.string("do")
        func find(_ name: String) throws -> Layer { try layer(aliases[name] ?? name, in: document) }
        let target = try step.optionalString("layer").map(find)

        switch action {
        case "add":
            var properties = step.raw["properties"] as? JSON ?? [:]
            if let text = step.optionalString("text") { properties["text_content"] = text }
            if let path = step.optionalString("path") { properties["file"] = path }
            let owner = try step.optionalString("in").map { try find($0).reference } ?? document
            let (kind, container) = try layerCreation(step.string("type"), in: owner)
            let made = try app.make(kind, in: container, atFront: true, properties: properties)
            guard let id = try app.get(try app.property("id", of: made)) as? String else { throw BridgeError("Pixelmator Pro did not say which layer it added.") }
            if let alias = step.optionalString("as") { aliases[alias] = id }
            // Pixelmator Pro puts a new layer into the group that was used last. Without 'in', the top level is meant.
            if step.optionalString("in") == nil { try app.move(try layer(id, in: document).reference, to: try app.location(in: document, atFront: true)) }
            try apply(step, to: try layer(id, in: document))
            return ["layer": id]

        case "set":
            guard let target else { throw BridgeError("'set' needs a layer.") }
            for (name, value) in step.raw["properties"] as? JSON ?? [:] { try app.set(name, of: target.reference, to: value) }
            if let text = step.optionalString("text") { try app.set("text content", of: target.reference, to: text) }
            try apply(step, to: target)
            return ["layer": target.id]

        case "move":
            guard let target else { throw BridgeError("'move' needs a layer.") }
            let place: NSAppleEventDescriptor
            if let above = step.optionalString("above") { place = try app.location("befo", try find(above).reference) }
            else if let below = step.optionalString("below") { place = try app.location("afte", try find(below).reference) }
            else { place = try app.location(in: try step.optionalString("in").map { try find($0).reference } ?? document, atFront: step.optionalString("to") != "back") }
            try app.move(target.reference, to: place)
            return ["layer": target.id]

        case "group":
            let members = try (step.raw["layers"] as? [String] ?? []).map { try find($0).reference }
            guard !members.isEmpty else { throw BridgeError("'group' needs layers.") }
            try app.call("make group", on: document, ["from": NSAppleEventDescriptor.list(members.map(\.descriptor))])
            let id = try app.get(try app.property("id", of: try app.property("current layer", of: document))) as? String
            if let id, let alias = step.optionalString("as") { aliases[alias] = id }
            return ["layer": id ?? NSNull()]

        default:
            guard let command = commands[action] else {
                throw BridgeError("Unknown step '\(action)'. Steps: \((otherSteps + commands.keys).sorted().joined(separator: ", ")).")
            }
            let options = step.raw["options"] as? JSON ?? [:]
            if command.onLayer {
                guard let target else { throw BridgeError("'\(action)' needs a layer.") }
                let answer = try app.call(command.name, on: target.reference, options)
                if let id = answer as? String, let alias = step.optionalString("as") { aliases[alias] = id }
                return ["layer": answer as? String ?? target.id]
            }
            if let target { try app.set("current layer", of: document, to: target.reference) }
            let answer = try app.call(command.name, on: document, options)
            return documentResult(action, answer: answer)
        }
    }

    static func documentResult(_ action: String, answer: Any) -> JSON {
        // Detection commands answer with where something was found; the others answer with nothing.
        guard action.hasPrefix("detect_") else { return [:] }
        // The app answers with record keys as four-letter codes. Position is derivable from bounds, and arrives undecoded.
        let names = ["pbnd": "bounds", "ptsz": "size", "mesS": "message"]
        guard let record = answer as? JSON else { return ["found": answer] }
        return ["found": Dictionary(uniqueKeysWithValues: record.compactMap { key, value in names[key].map { ($0, value) } })]
    }

    /// The parts of a layer that "add" and "set" share.
    private static func apply(_ step: Arguments, to layer: Layer) throws {
        for (argument, part) in ["text_style": "text content", "style": "styles", "adjust": "color adjustments"] {
            guard let values = step.raw[argument] as? JSON, !values.isEmpty else { continue }
            let reference = try app.property(part, of: layer.reference)
            for (name, value) in values { try app.set(name, of: reference, to: value) }
        }
        for effect in step.raw["effects"] as? [JSON] ?? [] {
            var settings = effect
            guard let type = settings.removeValue(forKey: "type") as? String else { throw BridgeError("Each effect needs a type, such as gaussian.") }
            let kind = ScriptingDictionary.spaced(type) + (type.hasSuffix("effect") ? "" : " effect")
            guard try app.dictionary().isKind(kind, of: "effect"), kind != "effect" else {
                throw BridgeError("No effect '\(type)'. Effects: \(try effectNames().joined(separator: ", ")).")
            }
            // Pixelmator requires “end of effects” for effect subclasses; the bare layer rejects them with -10024.
            _ = try app.make(kind, in: try app.element("effect", .all, of: layer.reference), atFront: false, properties: settings)
        }
    }

    // MARK: Reference

    static func effectNames() throws -> [String] {
        try app.dictionary().subclasses(of: "effect").map { ScriptingDictionary.underscored(String($0.dropLast(" effect".count))) }
    }

    /// Names, types and ranges from the dictionary, for one topic. Does not open the app.
    static func reference(_ topic: String) throws -> Any {
        let dictionary = try app.dictionary()
        func describe(_ terms: [String: ScriptingDictionary.Term], except: Set<String> = []) -> JSON {
            var result: JSON = [:]
            for term in terms.values where !["class", "properties", "id", "index"].contains(term.name) && !except.contains(term.name) {
                let options = term.types.compactMap { dictionary.values[$0]?.keys.sorted().joined(separator: ", ") }.first
                result[ScriptingDictionary.underscored(term.name)] = [term.types.joined(separator: " or "), options.map { "(\($0))" }, term.about].compactMap { $0 }.joined(separator: " ")
            }
            return result
        }
        switch topic {
        case "effects":
            let shared = Set(dictionary.properties(of: "effect").keys)
            return Dictionary(uniqueKeysWithValues: try effectNames().map { ($0, describe(dictionary.properties(of: ScriptingDictionary.spaced($0) + " effect"), except: shared)) })
        case "adjust": return describe(dictionary.properties(of: "color adjustments"))
        case "style": return describe(dictionary.properties(of: "styles"))
        case "text_style": return describe(dictionary.properties(of: "rich text"))
        case "layers":
            let shared = dictionary.properties(of: "layer")
            var result: JSON = ["every_layer": describe(shared)]
            for kind in dictionary.subclasses(of: "layer") { result[ScriptingDictionary.underscored(kind)] = describe(dictionary.properties(of: kind), except: Set(shared.keys)) }
            return result
        case "steps":
            return Dictionary(uniqueKeysWithValues: commands.map { step, command in
                (step, ["needs_layer": command.onLayer, "options": describe(dictionary.commands[command.name]?.parameters ?? [:])] as JSON)
            })
        default: throw BridgeError("Unknown topic '\(topic)'. Topics: effects, adjust, style, text_style, layers, steps.")
        }
    }

    // MARK: Output

    static let formats: [String: String] = [
        "png": "PNG", "tiff": "TIFF", "tif": "TIFF", "jpg": "JPEG", "jpeg": "JPEG", "heic": "HEIC", "gif": "GIF", "jp2": "JPEG2000", "bmp": "BMP", "webp": "WebP",
        "svg": "SVG", "pdf": "PDF", "psd": "PSD", "pxd": "Pixelmator Pro", "motn": "Motion", "mp4": "MP4", "mov": "QuickTime Movie", "exr": "OpenEXR", "avif": "HDR AVIF",
    ]

    static func export(_ id: String, to path: String, format: String?, options: JSON, only names: [String] = [], userDocument: Bool = false) throws -> JSON {
        let output = try Paths.newFile(path, extensions: formats.keys.sorted())
        let kind = format ?? formats[output.pathExtension.lowercased()]!
        var arguments: JSON = ["to": output, "as": kind]
        if !options.isEmpty { arguments["with_properties"] = options }
        try app.session {
            let document = try document(id)
            guard !names.isEmpty else { _ = try app.call("export", on: document, arguments); return }
            // Everything else is hidden for the moment of the export.
            try checkOwner(id, allowed: userDocument)
            let chosen = Set(try names.map { try layer($0, in: document).id })
            var hidden: [Layer] = []
            func hide(_ layers: [Layer]) throws {
                for layer in layers where !chosen.contains(layer.id) {
                    if layer.children.contains(where: { $0.withInner.contains { chosen.contains($0.id) } }) { try hide(layer.children); continue }
                    guard layer.properties["visible"] as? Bool != false else { continue }
                    try app.set("visible", of: layer.reference, to: false)
                    hidden.append(layer)
                }
            }
            defer { for layer in hidden { try? app.set("visible", of: layer.reference, to: true) } }
            try hide(try layers(of: document))
            _ = try app.call("export", on: document, arguments)
        }
        guard let size = Self.size(of: output) else { throw BridgeError("Pixelmator Pro reported success but wrote no file at \(output.path).") }
        return ["output": output.path, "format": kind, "bytes": size]
    }

    /// Size of a file, or of everything in a package such as .pxd.
    private static func size(of url: URL) -> Int? {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return nil }
        guard isFolder.boolValue else { return (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { $0 as? URL } ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    static func preview(_ id: String, longSide: Int) throws -> [JSON] {
        let temp = try TemporaryDirectory(), file = temp.url.appendingPathComponent("preview.png")
        try app.session { _ = try app.call("export", on: try document(id), ["to": file, "as": "PNG"]) }
        return [imageContent(jpeg: try Preview.jpeg(file, longSide: longSide))]
    }
}

enum Preview {
    /// A small JPEG of an image file. Transparent areas show as a grey checkerboard.
    static func jpeg(_ file: URL, longSide: Int) throws -> Data {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: min(max(longSide, 64), 2048),
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw BridgeError("Could not read the image \(file.lastPathComponent).")
        }
        let square = 12
        for row in 0...(image.height / square) {
            for column in 0...(image.width / square) {
                context.setFillColor(gray: (row + column).isMultiple(of: 2) ? 0.8 : 0.65, alpha: 1)
                context.fill(CGRect(x: column * square, y: row * square, width: square, height: square))
            }
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let flat = context.makeImage(), let data = NSBitmapImageRep(cgImage: flat).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            throw BridgeError("Could not prepare the preview.")
        }
        return data
    }
}
