import Foundation

/// Tools for video: Final Cut Pro, Motion and Compressor.
public enum VideoTools {
    private static func text(_ value: Any) -> [JSON] { textContent(value) }
    private static func field(_ type: String, _ about: String) -> JSON { Schema.field(type, about) }
    private static func object(_ properties: JSON, required: [String] = []) -> JSON { Schema.object(properties, required: required) }
    private static func array(_ item: JSON, _ about: String) -> JSON { Schema.array(item, about) }

    public static let all: [Tool] = [
        status, AppGuides.tool, CraftLibrary.tool, mediaProbe, fcpBuildTimeline, fcpTimelineRead, fcpTimelineEdit, fcpEffects, fcpValidate, fcpImport, fcpLibraryInspect, fcpLibraryExport, motionTemplates, motionInspect, motionEdit, render, renderStatus, previewFrames,
    ]

    static let status: Tool = Tool(name: "status", description: "Which Creator Studio apps are installed, their versions, whether they are running, and which features work. Start here when something fails.",
         schema: object([:]), readOnly: true) { _ in
        let apps = CreatorApp.allCases.map { app -> JSON in
            ["app": "\(app)", "version": app.version ?? "not installed", "running": app.isRunning]
        }
        return text(["apps": apps, "log": Log.url.path, "features": [
            "final_cut_library_tools": (try? FinalCut.toolPath()) != nil,
            "motion_editing": true,
            "rendering": (try? RenderSetting.make("h264", bytesPerSecond: 1)) != nil,
            "final_cut_timeline_rendering": "fcp_share, after screen_control_start for Final Cut Pro",
        ]])
    }

    static let mediaProbe: Tool = Tool(name: "media_probe", description: "Duration, size, frame rate and audio of a movie, sound or image file. With loudness, also how loud it is; online platforms usually aim at about -14 LUFS with peaks below -1 dB. With silences, where the sound is quiet: the places to cut speech.",
         schema: object(["path": field("string", "Absolute path"), "loudness": field("boolean", "Also measure integrated loudness and peak"), "silences": field("boolean", "Also list quiet stretches of 0.3 s and more, as [from, to] in seconds"),
                         "from": field("number", "Listen only from this second"), "to": field("number", "Listen only up to this second")], required: ["path"]), readOnly: true) { args in
        let url = try Paths.existing(try args.string("path"))
        var report = try MediaInfo.probe(url).json
        let loudness = args.raw["loudness"] as? Bool == true, silences = args.raw["silences"] as? Bool == true
        if loudness || silences {
            let measured = try Loudness.measure(url, from: args.optionalDouble("from") ?? 0, to: args.optionalDouble("to"))
            func short(_ value: Double, _ digits: Int = 1) -> Any { NSDecimalNumber(string: String(format: "%.\(digits)f", value)) }
            if loudness {
                report["loudness_lufs"] = measured.integrated.map { short($0) } ?? "silent or shorter than 0.4 s"
                report["peak_db"] = short(measured.peak)
            }
            if silences { report["silences"] = measured.quiet.map { [short($0.from, 2), short($0.to, 2)] }; report["silence_below_db"] = short(measured.limit) }
        }
        return text(report)
    }

    private static let place: JSON = [
        "path": field("string", "Movie, image or sound"), "in": field("number", "Where to start inside the file, default 0"),
        "duration": field("number", "Seconds of the file to use, before any speed change. Defaults to the rest; required for images and titles"),
    ]
    private static let words: JSON = [
        "font": field("string", "Font family"), "face": field("string", "Such as Bold"), "size": field("number", "Points in a frame of 1080 lines, where 96 is large. They grow with the frame height: in 1080 x 1920 use 40 to 70"), "color": field("string", "Such as #FFFFFF"),
        "template_uid": field("string", "Title template from fcp_effects instead of Basic Title"),
    ]
    private static let framing: JSON = ["fit", "scale", "position"].reduce(into: [:]) { $0[$1] = Look.schema[$1] }
    private static func with(_ parts: JSON...) -> JSON { parts.reduce(into: [:]) { $0.merge($1) { $1 } } }

    /// A shorter schema than the editor's: it names the usual fields and points to fcp_timeline_edit for the rest.
    private static func clip(_ properties: JSON, required: [String]) -> JSON {
        ["type": "object", "required": required, "properties": with(properties, ["fade_in": field("number", "Seconds"), "fade_out": field("number", "Seconds")])]
    }

    static let fcpBuildTimeline = Tool(name: "fcp_build_timeline", description: """
        Build a new Final Cut Pro project: clips one after another, with titles, connected clips, audio, captions, transitions and markers. Writes FCPXML, checks it with Final Cut Pro, and optionally creates a new library the user can open. \
        Times are in seconds and snap to frames. Clips, titles and connected items also take the look fields of fcp_timeline_edit, such as opacity, scale, speed, effects and keyframes.
        """,
         schema: object([
            "name": field("string", "Project name"), "event": field("string", "Event name, defaults to the project name"),
            "width": field("number", "Default 1920"), "height": field("number", "Default 1080. Use 1080 x 1920 for vertical video"), "fps": field("number", "Default 30"),
            "clips": array(clip(with(place, ["volume_db": field("number", "0 leaves the volume unchanged")], framing), required: []), "Main story, in order. Also speed, crop, effects, keyframes and the other look fields of fcp_timeline_edit"),
            "titles": array(clip(with(["text": field("string", "Title text, or a list for templates with several lines"), "at": field("number", "Timeline time"), "duration": field("number", "Length")], words), required: ["text", "at", "duration"]), "Titles over the video"),
            "connected": array(clip(with(place, ["at": field("number", "Timeline time"), "muted": field("boolean", "Picture only")], framing), required: ["path", "at"]), "B-roll and overlays above the main story"),
            "audio": array(clip(with(place, ["at": field("number", "Timeline time, default 0"), "volume_db": field("number", "Music under speech is often around -18")]), required: ["path"]), "Music and sound effects, by default until the end of the timeline"),
            "captions": array(object(["text": field("string", ""), "at": field("number", ""), "duration": field("number", ""), "language": field("string", "Default en")], required: ["text", "at", "duration"]), "Closed captions"),
            "transitions": array(object(["after_clip": field("integer", "Clip number, from 0"), "effect": field("string", "Default Cross Dissolve"), "duration": field("number", "Default 1"), "parameters": field("object", "")], required: ["after_clip"]), "Each needs unused footage on both sides of its cut, half its length"),
            "markers": array(object(["at": field("number", ""), "text": field("string", ""), "kind": field("string", "marker, chapter or to-do")], required: ["at", "text"]), ""),
            "output": field("string", "New .fcpxml file"), "library": field("string", "Optional new .fcpbundle library to create"),
         ], required: ["name", "clips", "output"]), readOnly: false) { args in
        let output = try Paths.newFile(try args.string("output"), extensions: ["fcpxml"])
        let library = try args.optionalString("library").map { try Paths.newFile($0, extensions: ["fcpbundle"]) }
        let (xml, summary) = try TimelineBuilder.build(args)
        return text(try save(Data(xml.utf8), to: output, library: library, warnings: try TimelineCheck.warnings(xml))) + text(summary)
    }

    /// Writes FCPXML and has Final Cut Pro check it, by importing it if a library is wanted.
    private static func save(_ xml: Data, to output: URL, library: URL?, warnings: [String]) throws -> JSON {
        try xml.write(to: output, options: .withoutOverwriting)
        var report: JSON = ["fcpxml": output.path]
        if !warnings.isEmpty { report["look_at"] = warnings }
        do {
            if let library {
                report["import"] = try FinalCut.importNew(output, library: library)
                report["library"] = library.path
            } else {
                try FinalCut.requireValid(output)
                report["valid"] = true
            }
        } catch {
            // The file name must be free for the next attempt.
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return report
    }

    static let fcpTimelineEdit = Tool(name: "fcp_timeline_edit", description: """
        Edit a Final Cut Pro timeline and save the result as a new project; the original stays as it is. Use this instead of dragging clips. Read the timeline first for the clip ids. \
        Edits run in order. Everything not mentioned is preserved. The main story closes up like in Final Cut Pro, and connected clips move with the clip they hang on. Each edit has do, and:
        trim: clip, in (source seconds) and/or duration (timeline seconds, after any speed change); a compound takes only duration. move: clip, after/before (a clip id) for the story, or at (seconds) to connect it there. \
        delete: clip or clips; leave_gap; keep_connected. split: at, clip; new_id names the second half. insert: after/before/at, plus path, text or generator. connect: at, plus path, text, caption or generator. \
        replace: clip, path, in; keeps length and look. change: clip or clips, with text or look fields. transition: after/before a clip, effect, duration, parameters; delete its id to remove it. \
        marker: at, text, kind. compound: neighbouring clips of the main story, name; connected clips come along. New clips can get a new_id for later edits. Insert, connect and replace also take look fields.
        """,
         schema: object([
            "path": field("string", ".fcpbundle, .fcpxml or .fcpxmld"), "project": field("string", "Needed if there are several"),
            "edits": array(object(editFields, required: ["do"]), "Changes, in order"),
            "output": field("string", "New .fcpxml file with the edited project"), "library": field("string", "Optional new .fcpbundle library to create from it"),
            "name": field("string", "Name for the edited project, default: the old name and 'edited'"),
         ], required: ["path", "edits", "output"]), readOnly: false) { args in
        let output = try Paths.newFile(try args.string("output"), extensions: ["fcpxml"])
        let library = try args.optionalString("library").map { try Paths.newFile($0, extensions: ["fcpbundle"]) }
        let timeline = try TimelineDocument(try TimelineSource.open(try args.string("path")), project: args.optionalString("project"))
        let edits = args.list("edits")
        guard !edits.isEmpty else { throw BridgeError("Give at least one edit.") }
        for (index, edit) in edits.enumerated() {
            let unknown = Set(edit.raw.keys).subtracting(editFields.keys)
            guard unknown.isEmpty else { throw BridgeError("edits[\(index)] has unknown fields: \(unknown.sorted().joined(separator: ", ")). It takes \(editFields.keys.sorted().joined(separator: ", ")).") }
        }
        let editor = TimelineEditor(timeline)
        try editor.apply(edits)
        let xml = FCPXML.data(editor.result(name: args.optionalString("name")), tidy: false)
        var report = try save(xml, to: output, library: library, warnings: TimelineCheck.warnings(try TimelineDocument(try XMLDocument(data: xml))))
        if !editor.notes.isEmpty { report["notes"] = editor.notes }
        return text(report) + text(try TimelineDocument(try FCPXML.load(output)).summary())
    }

    private static let editFields: JSON = with(Look.schema, words, place, [
        "do": ["type": "string", "enum": TimelineEditor.verbs], "clip": field("string", "Clip id"), "clips": array(["type": "string"], "Several clip ids"),
        "after": field("string", "Clip id"), "before": field("string", "Clip id"), "at": field("number", "Timeline seconds, after the edits before this one"),
        "text": ["description": "Title or marker text; a list for titles with several lines"], "caption": field("string", "Closed caption text"), "language": field("string", "Caption language, default en"),
        "generator": field("string", "Generator name or uid"), "gap": field("boolean", "Insert an empty gap"), "effect": field("string", "Transition name or uid"),
        "muted": field("boolean", "Connect the picture only"), "sound_only": field("boolean", "Connect the sound only"),
        "leave_gap": field("boolean", ""), "keep_connected": field("boolean", ""), "kind": field("string", "marker, chapter or to-do"), "new_id": field("string", "Id for the new clip"),
    ])

    static let fcpEffects = Tool(name: "fcp_effects", description: "Find installed Final Cut Pro effects, transitions, titles, generators and audio effects, including the user's own Motion templates. With a uid, lists the parameters that can be set.",
         schema: object([
            "query": field("string", "Words from the name or category, such as blur"), "kind": ["type": "string", "enum": Effect.Kind.allCases.map(\.rawValue)],
            "uid": field("string", "Show the parameters of this one"), "limit": field("number", "Default 40"),
         ]), readOnly: true) { args in
        if let uid = args.optionalString("uid") {
            let effect = try Effects.find(uid, kinds: Effect.Kind.allCases)
            return text(effect.json.merging(["parameters": try effect.parameters().map(\.json)]) { $1 })
        }
        let kind = args.optionalString("kind").flatMap(Effect.Kind.init), query = args.optionalString("query")
        // Those for 360° video are useless in an ordinary project.
        let found = Effects.search(query, kind: kind).filter { !$0.category.contains("360") || query?.contains("360") == true }
        guard !found.isEmpty else { throw BridgeError("Nothing installed matches. Try one word, or leave out the kind.") }
        let shown = found.prefix(Int(args.optionalDouble("limit") ?? 40))
        // One line each: the list is long and mostly names.
        return text((shown.map { "\($0.kind.rawValue) | \($0.category) | \($0.name) | \($0.uid)" } + (found.count > shown.count ? ["\(found.count - shown.count) more. Narrow the query."] : [])).joined(separator: "\n"))
    }

    static let fcpTimelineRead = Tool(name: "fcp_timeline_read", description: """
        Read a Final Cut Pro timeline as one line per clip: id, place, source position, title text, effects, markers. Connected clips are indented under the clip they hang on. \
        Takes a library (read from a copy, safe while Final Cut Pro is open) or FCPXML. If there are several projects, it lists them. Use the ids with fcp_timeline_edit.
        """,
         schema: object([
            "path": field("string", ".fcpbundle, .fcpxml or .fcpxmld"), "project": field("string", "Project name, or Event/Project"),
            "from": field("number", "Only clips after this second"), "to": field("number", "Only clips before this second"),
         ], required: ["path"]), readOnly: true) { args in
        let document = try TimelineSource.open(try args.string("path")), projects = TimelineDocument.projects(in: document)
        guard projects.count == 1 || args.optionalString("project") != nil else {
            return text(["projects": projects.map { ["event": $0.event ?? "", "project": $0.name, "duration": $0.element.first("sequence")?.time("duration")?.shown ?? 0] as JSON },
                         "note": projects.isEmpty ? "This has no projects." : "Call again with one of these as project."])
        }
        return text(try TimelineDocument(document, project: args.optionalString("project")).summary(from: args.optionalDouble("from"), to: args.optionalDouble("to")))
    }

    static let fcpValidate: Tool = Tool(name: "fcp_validate", description: "Check an FCPXML file with Final Cut Pro's own validator.",
         schema: object(["path": field("string", ".fcpxml or .fcpxmld")], required: ["path"]), readOnly: true) { args in
        text(try FinalCut.validate(try Paths.existing(try args.string("path"))))
    }

    static let fcpImport: Tool = Tool(name: "fcp_import", description: """
        Import FCPXML into a new library, or into an existing one. Changing an existing library changes the user's work, so only do that when they asked for it. \
        By default Final Cut Pro must be closed for an existing library. With open_in_app, Final Cut Pro itself opens the file and shows the result; use it when the user has Final Cut Pro open.
        """,
         schema: object([
            "path": field("string", ".fcpxml or .fcpxmld"), "new_library": field("string", "New .fcpbundle to create"),
            "existing_library": field("string", "Existing .fcpbundle to add to"), "conflict": field("string", "cancel (default), keep-both or replace. With open_in_app, Final Cut Pro asks the user instead"),
            "open_in_app": field("boolean", "Hand it to the Final Cut Pro app, starting it if needed"),
            "user_asked": field("boolean", "true if the user asked to add this to a library they have open"),
         ], required: ["path"]), readOnly: false) { args in
        let xml = try Paths.existing(try args.string("path")), inApp = args.raw["open_in_app"] as? Bool == true
        switch (args.optionalString("new_library"), args.optionalString("existing_library")) {
        case (let new?, nil):
            let library = try Paths.newFile(new, extensions: ["fcpbundle"])
            guard inApp else { return text(try FinalCut.importNew(xml, library: library)) }
            return text(try FinalCut.handOver(xml, library: library))
        case (nil, let old?):
            let library = try Paths.existing(old)
            guard library.pathExtension == "fcpbundle" else { throw BridgeError("Not a Final Cut Pro library: \(library.path)") }
            guard inApp else { return text(try FinalCut.importInto(xml, library: library, conflict: args.optionalString("conflict") ?? "cancel")) }
            if args.raw["user_asked"] as? Bool != true, try FinalCut.openLibraries().contains(library.resolvingSymlinksInPath().path) {
                throw BridgeError("The user has this library open. Only add to it if they asked for that, and then pass user_asked. Otherwise use new_library.")
            }
            return text(try FinalCut.handOver(xml, library: library))
        default:
            throw BridgeError("Give either new_library or existing_library.")
        }
    }

    static let fcpLibraryInspect: Tool = Tool(name: "fcp_library_inspect", description: "List the events in a Final Cut Pro library. Reads a temporary copy, so the library is untouched.",
         schema: object(["path": field("string", ".fcpbundle")], required: ["path"]), readOnly: true) { args in
        text(try FinalCut.inspect(try Paths.existing(try args.string("path"))))
    }

    static let fcpLibraryExport: Tool = Tool(name: "fcp_library_export", description: "Export a whole library to a new FCPXML file, to read timelines in detail. Reads a temporary copy.",
         schema: object(["path": field("string", ".fcpbundle"), "output": field("string", "New .fcpxml file")], required: ["path", "output"]), readOnly: false) { args in
        let output = try Paths.newFile(try args.string("output"), extensions: ["fcpxml"])
        try FinalCut.export(try Paths.existing(try args.string("path")), to: output)
        return text(["fcpxml": output.path])
    }

    static let motionTemplates: Tool = Tool(name: "motion_templates", description: "Find Motion projects, titles, generators, effects and transitions to start from: those that ship with Motion and Final Cut Pro, and the user's own.",
         schema: object(["query": field("string", "Words to match, such as 'lower third' or 'titles'"), "limit": field("number", "Default 40")]), readOnly: true) { args in
        text(MotionTemplates.find(matching: args.optionalString("query"), limit: Int(args.optionalDouble("limit") ?? 40)))
    }

    static let motionInspect: Tool = Tool(name: "motion_inspect", description: "Show a Motion document's objects with their ids and text. Give an object id to list its parameters instead.",
         schema: object([
            "path": field("string", "Motion document"), "object": field("string", "Object id"), "filter": field("string", "Only parameters whose path contains this, such as Position or Color"),
         ], required: ["path"]), readOnly: true) { args in
        let document = try MotionDocument(url: try Paths.existing(try args.string("path")))
        guard let id = args.optionalString("object") else { return text(try document.outline()) }
        let found = try document.parameters(of: id, matching: args.optionalString("filter"))
        var report: JSON = ["parameters": Array(found.prefix(300))]
        if found.count > 300 { report["note"] = "Showing 300 of \(found.count). Use filter." }
        return text(report)
    }

    static let motionEdit: Tool = Tool(name: "motion_edit", description: "Change a Motion document and save the result as a new file. The source is never changed. Render it and look at frames to check the result.",
         schema: object([
            "path": field("string", "Source document or template"), "output": field("string", "New file. A template saved as .motn can be rendered"),
            "install": field("string", "Instead of output: install it for Final Cut Pro under this name, in the category \(Product.name). Returns the uid for the fcp_ tools"),
            "edits": array(object([
                "object": field("string", "Object id from motion_inspect"), "text": field("string", "New text"),
                "parameter": field("string", "Parameter path from motion_inspect; needs value, color, keyframes or publish. Rotation is in radians"), "value": field("number", "New number; ends any animation"),
                "color": field("string", "Such as #FF8800; parameter is then the path of the colour, without /Red"),
                "keyframes": array(object(["at": field("number", "Project seconds"), "value": field("number", "")], required: ["at", "value"]), "Animate the parameter"),
                "start": field("number", "Move the object to this project second"), "end": field("number", "Let it end here"),
                "media": field("string", "Image or movie to show in this drop zone or image"),
                "duplicate": field("string", "Copy the object under this name; the result gives its id"), "remove": field("boolean", ""),
                "published": field("string", "Published parameter to set, with value, color or choice; no object needed"), "choice": field("string", "One of its choices"),
                "publish": field("string", "Offer the parameter in Final Cut Pro under this name"),
            ]), "Changes, applied in order"),
         ], required: ["path"]), readOnly: false) { args in
        let source = try MotionDocument.file(try Paths.existing(try args.string("path")))
        let document = try MotionDocument(url: source)
        let name = args.optionalString("install")
        guard (name == nil) != (args.optionalString("output") == nil) else { throw BridgeError("Give either output or install.") }
        let output = try name == nil ? Paths.newFile(try args.string("output"), extensions: MotionDocument.extensions) : nil
        if let output, output.deletingLastPathComponent() != source.deletingLastPathComponent() { document.anchorMedia(in: source.deletingLastPathComponent()) }
        var copies: [JSON] = []
        for (index, edit) in args.list("edits").enumerated() {
            do { if let copy = try motionEdit(edit, on: document) { copies.append(copy) } } catch { throw BridgeError("edits[\(index)]: \(error)") }
        }
        var report: JSON = ["edits": args.list("edits").count]
        if let output {
            try document.write(to: output)
            report["output"] = output.path
        } else if let name {
            let installed = try MotionTemplates.install(document, name: name, from: source)
            report["output"] = installed.file.path; report["uid"] = installed.uid
            report["note"] = "Timelines that use it need this file. Tell the user to take it along when the library moves to another Mac."
        }
        if !copies.isEmpty { report["copies"] = copies }
        return text(report)
    }

    private static func motionEdit(_ edit: Arguments, on document: MotionDocument) throws -> JSON? {
        if let name = edit.optionalString("published") {
            guard let value = edit.raw["value"] ?? edit.raw["color"] ?? edit.raw["choice"] else { throw BridgeError("published needs value, color or choice.") }
            try document.setPublished(name, to: value)
            return nil
        }
        let id = try edit.string("object")
        if let name = edit.optionalString("duplicate") { return ["name": name, "id": try document.duplicate(id, name: name)] }
        if edit.raw["remove"] as? Bool == true { try document.remove(id); return nil }
        if let new = edit.raw["text"] as? String { try document.setText(new, of: id) }
        if let media = edit.optionalString("media") {
            let url = try Paths.existing(media)
            try document.setMedia(url, of: id, info: try MediaInfo.probe(url))
        }
        if edit.raw["start"] != nil || edit.raw["end"] != nil { try document.setTiming(of: id, start: edit.optionalDouble("start"), end: edit.optionalDouble("end")) }
        guard let parameter = edit.optionalString("parameter") else {
            guard ["text", "media", "start", "end"].contains(where: { edit.raw[$0] != nil }) else { throw BridgeError("Say what to change: text, parameter, start, end, media, duplicate or remove.") }
            return nil
        }
        if let color = edit.optionalString("color") { try document.setColor(parameter, of: id, to: try Color(hex: color)) }
        else if edit.raw["keyframes"] != nil { try document.setKeyframes(parameter, of: id, try edit.list("keyframes").map { (try $0.double("at"), try $0.double("value")) }) }
        else if edit.raw["value"] != nil { try document.setParameter(parameter, of: id, to: "\(try edit.double("value"))") }
        else if edit.raw["publish"] == nil { throw BridgeError("'\(parameter)' needs value, color, keyframes or publish.") }
        if let name = edit.optionalString("publish") { try document.publish(parameter, of: id, as: name) }
        return nil
    }

    static let render: Tool = Tool(name: "render", description: "Render a Motion project (.motn) or convert a movie with Compressor, in the background. One render at a time. Returns when done or after wait_seconds; use render_status to keep following it. Use from and to for quick drafts. Fails while the Compressor app is open. Final Cut Pro timelines cannot be rendered this way.",
         schema: object([
            "path": field("string", ".motn or movie"), "output": field("string", "New .mov in ~/Movies or ~/Desktop. Your own setting may need another ending, such as .mp4"),
            "preset": field("string", "h264 (default), prores422, prores422hq, prores4444, proresproxy, all in the size of the source, or the path of a Compressor setting file"),
            "from": field("integer", "Render only from this whole second"), "to": field("integer", "Render only up to this whole second"),
            "wait_seconds": field("number", "Default 45, at most 50"),
         ], required: ["path", "output"]), readOnly: false) { args in
        let source = try Paths.existing(try args.string("path"))
        let wanted = try Paths.expand(try args.string("output"))
        try Compressor.checkOutput(wanted)
        let output = try Paths.newFile(wanted.path, extensions: ["mov", "mp4", "m4v"])
        try Compressor.submit(source: source, preset: args.optionalString("preset") ?? "h264", output: output,
                              from: args.optionalDouble("from").map { Int($0) }, to: args.optionalDouble("to").map { Int($0) })
        return text(Compressor.wait(output, seconds: args.optionalDouble("wait_seconds") ?? 45))
    }

    static let renderStatus: Tool = Tool(name: "render_status", description: "Progress of a render.",
         schema: object(["output": field("string", "The output path given to render"), "wait_seconds": field("number", "Wait this long for it to finish, default 0, at most 50")], required: ["output"]), readOnly: true) { args in
        text(Compressor.wait(try Paths.expand(try args.string("output")), seconds: args.optionalDouble("wait_seconds") ?? 0))
    }

    static let previewFrames: Tool = Tool(name: "preview_frames", description: "Look at frames as images. For a movie, use it after every render. For a Final Cut Pro timeline (.fcpxml or .fcpbundle) it draws a draft without the app: footage, cuts, speed, position, crop, opacity and fades are there; effects, title designs and other things it lists are not.",
         schema: object([
            "path": field("string", "Movie, .fcpxml or .fcpbundle"), "times": array(["type": "number"], "Seconds, up to 8. Defaults to four spread over the length"),
            "project": field("string", "For a library with several projects"),
         ], required: ["path"]), readOnly: true) { args in
        let url = try Paths.existing(try args.string("path"))
        func times(_ duration: Double) -> [Double] {
            Array(((args.raw["times"] as? [NSNumber])?.map(\.doubleValue) ?? [0.1, 0.35, 0.6, 0.85].map { $0 * duration }).prefix(8))
        }
        func show(_ time: Double, _ jpeg: Data) -> [JSON] {
            [["type": "text", "text": String(format: "%.2f s", time)], ["type": "image", "mimeType": "image/jpeg", "data": jpeg.base64EncodedString()]]
        }
        guard ["fcpxml", "fcpxmld", "fcpbundle"].contains(url.pathExtension) else {
            return try Frames.capture(url, at: times(try MediaInfo.probe(url).duration)).flatMap { show($0.time, $0.jpeg) }
        }
        let timeline = try TimelineDocument(try TimelineSource.open(url.path), project: args.optionalString("project")), preview = TimelinePreview(timeline)
        let length = timeline.sequence.time("duration")?.seconds ?? 0
        let frames = try times(length).flatMap { time in
            guard (0..<length).contains(time) else { throw BridgeError("\(time) s is outside the timeline, which is \(length) s long.") }
            return show(time, try preview.jpeg(at: time))
        }
        return frames + text("Draft, not drawn by Final Cut Pro. " + (preview.omitted.isEmpty ? "Colours may differ slightly." : "Missing: \(preview.omitted.sorted().joined(separator: "; ")).")) 
    }
}
