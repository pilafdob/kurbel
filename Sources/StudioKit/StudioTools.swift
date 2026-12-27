import BridgeCore
import Foundation

/// Background tools for the Creator Studio apps other than video.
public enum StudioTools {
    public static let all: [Tool] = [
        pixelmatorOpen, pixelmatorInspect, pixelmatorEdit, pixelmatorReference, pixelmatorPreview, pixelmatorExport, pixelmatorClose,
        logicWriteMIDI, logicRenderMIDI, logicInspect, logicOpen, logicMixer,
        iworkServers, keynoteExport, pagesExport, numbersExport,
    ] + BlenderTools.all + AffinityTools.all

    private static func text(_ value: Any) -> [JSON] { textContent(value) }
    private static func field(_ type: String, _ about: String) -> JSON { Schema.field(type, about) }
    private static func object(_ properties: JSON, required: [String] = []) -> JSON { Schema.object(properties, required: required) }
    private static func array(_ item: JSON, _ about: String) -> JSON { Schema.array(item, about) }
    private static let documentField = field("string", "Document id from pixelmator_open or pixelmator_inspect")
    private static let userDocument = field("boolean", "Set true only after the user agreed to change a document they opened themselves")

    // MARK: Pixelmator Pro

    static let pixelmatorOpen = Tool(name: "pixelmator_open", description: "Open an image or design in Pixelmator Pro, or start an empty one. Works in the background on a copy, so the original file never changes. Returns the document id and layers.",
        schema: object([
            "path": field("string", "File to open: pxd, psd, svg, png, jpg, heic, tiff and others"),
            "width": field("number", "For a new document, in pixels"), "height": field("number", "For a new document, in pixels"), "resolution": field("number", "Pixels per inch, for a new document"),
        ]), readOnly: false) { args in
        if let path = args.optionalString("path") { return text(try Pixelmator.open(path)) }
        return text(try Pixelmator.create(width: try args.double("width"), height: try args.double("height"), resolution: args.optionalDouble("resolution")))
    }

    static let pixelmatorInspect = Tool(name: "pixelmator_inspect", description: "List open Pixelmator Pro documents; with a document, its layers from front to back; with a layer too, all its settings, text style, colour adjustments, styles and effects.",
        schema: object(["document": documentField, "layer": field("string", "Layer id, or a name only one layer has")]), readOnly: true) { args in
        guard let id = args.optionalString("document") else { return text(["documents": try Pixelmator.app.session { try Pixelmator.documents() }]) }
        guard let layer = args.optionalString("layer") else { return text(try Pixelmator.app.session { try Pixelmator.outline(id) }) }
        return text(try Pixelmator.details(id, layer: layer))
    }

    static let pixelmatorEdit = Tool(name: "pixelmator_edit", description: """
        Change a Pixelmator Pro document with a list of steps, run in order. Colours are #RRGGBB. Positions are pixels from the top left. New layers go to the front, outside all groups unless in names one. The answer lists only the layers that were changed. \
        do "add": type (text, image, rectangle, rounded_rectangle, ellipse, polygon, star, line, group, color_adjustments, effects), optionally in a group; image needs path; as gives the layer a name for later steps. \
        do "set": change a layer. Both take properties (name, position [x, y], width, height, opacity, rotation, blend_mode, visible, locked), text, text_style (font, size, color), \
        style (fill_color, stroke_width, stroke_color, shadow_blur, shadow_opacity), adjust (exposure, contrast, saturation, custom_lut) and effects ([{type: gaussian, radius: 20}]). \
        do "move": above or below another layer, in a group, or to front or back. do "group": layers. \
        Commands with options, for a layer or the whole document: remove_background, enhance, denoise, super_resolution, match_colors, detect_face and detect_qr_code (they return bounds, the QR one its text), crop, resize_image, resize_canvas, trim_canvas, \
        select_subject, fill, mask, replace_image, convert_into_pixels, duplicate, delete, undo and more. pixelmator_reference lists every name, option and range. Look at pixelmator_preview afterwards.
        """,
        schema: object([
            "document": documentField,
            "steps": array(object([
                "do": field("string", "add, set, move, group or a command"), "layer": field("string", "Layer id, unique name, or a name given with as"),
                "as": field("string", "Name for the new layer in later steps"), "type": field("string", "Layer type, for add"),
                "in": field("string", "Group to put the layer in"), "path": field("string", "Image file, for adding an image layer"),
                "text": field("string", "Text of a text layer"), "properties": field("object", "Layer settings"), "text_style": field("object", "For a text layer"),
                "style": field("object", "Fill, stroke, shadow and inner shadow"), "adjust": field("object", "Colour adjustments"),
                "effects": array(field("object", "type and its settings"), "Effects to add"),
                "layers": array(field("string", "Layer"), "For group"), "above": field("string", "Layer, for move"), "below": field("string", "Layer, for move"),
                "to": field("string", "front or back, for move"), "options": field("object", "Options of a command, such as {\"bounds\": [0, 0, 800, 600]} for crop"),
            ], required: ["do"]), "Steps"),
            "user_document": userDocument,
        ], required: ["document", "steps"]), readOnly: false) { args in
        text(try Pixelmator.edit(try args.string("document"), steps: args.list("steps"), userDocument: args.raw["user_document"] as? Bool ?? false))
    }

    static let pixelmatorReference = Tool(name: "pixelmator_reference", description: "Every name, value and range that pixelmator_edit understands, for one topic.",
        schema: object(["topic": field("string", "effects, adjust, style, text_style, layers or steps")], required: ["topic"]), readOnly: true) { args in
        text(try Pixelmator.reference(try args.string("topic")))
    }

    static let pixelmatorPreview = Tool(name: "pixelmator_preview", description: "Look at a Pixelmator Pro document as an image. Transparent areas show as a checkerboard.",
        schema: object(["document": documentField, "size": field("number", "Longest side in pixels, default 1024")], required: ["document"]), readOnly: true) { args in
        try Pixelmator.preview(try args.string("document"), longSide: Int(args.optionalDouble("size") ?? 1024))
    }

    static let pixelmatorExport = Tool(name: "pixelmator_export", description: "Write a Pixelmator Pro document to a new file. The extension picks the format: png, jpg, heic, tiff, webp, gif, svg, pdf, psd, exr, pxd to keep editing, motn for a Motion project with its layers, or mp4 and mov for documents with video.",
        schema: object([
            "document": documentField, "output": field("string", "New file"),
            "format": field("string", "Only to override the extension: Animated GIF, Animated PNG, HDR JPEG, HDR HEIC, HDR PNG"),
            "options": field("object", "compression_factor 1 to 100, bits_per_channel 8 or 16, color_profile, frame_rate"),
            "layers": array(field("string", "Layer id or unique name"), "Export only these layers or groups, at their place in the full canvas, with the rest transparent. Good for animating parts of a design in Final Cut Pro"),
            "user_document": userDocument,
        ], required: ["document", "output"]), readOnly: false) { args in
        text(try Pixelmator.export(try args.string("document"), to: try args.string("output"), format: args.optionalString("format"), options: args.raw["options"] as? JSON ?? [:], only: args.raw["layers"] as? [String] ?? [], userDocument: args.raw["user_document"] as? Bool ?? false))
    }

    static let pixelmatorClose = Tool(name: "pixelmator_close", description: "Close a Pixelmator Pro document without saving. Export first if the work should be kept.",
        schema: object(["document": documentField, "user_document": userDocument], required: ["document"]), readOnly: false) { args in
        try Pixelmator.close(try args.string("document"), discardUserChanges: args.raw["user_document"] as? Bool ?? false)
        return text("Closed.")
    }

    // MARK: Logic Pro

    static let logicWriteMIDI = Tool(name: "logic_write_midi", description: "Compose music as a new MIDI file with tracks, notes, tempo, time signature and markers, and optionally open it in Logic Pro, with its tempo and tracks. The user or a later step picks the instruments there; logic_render_midi makes audio without Logic Pro. Times and durations are in quarter notes from 0.",
        schema: object([
            "output": field("string", "New .mid file"), "tempo": field("number", "Beats per minute, default 120"), "time_signature": field("string", "Default 4/4"),
            "tempos": array(object(["at": field("number", "Time"), "bpm": field("number", "Tempo")], required: ["at", "bpm"]), "Instead of tempo, when it changes"),
            "time_signatures": array(object(["at": field("number", "Time"), "value": field("string", "Such as 6/8")], required: ["at", "value"]), "Instead of time_signature, when it changes"),
            "markers": array(object(["at": field("number", "Time"), "name": field("string", "Such as Chorus")], required: ["at", "name"]), "Song sections"),
            "tracks": array(object([
                "name": field("string", "Track name"), "channel": field("number", "1 to 16; 10 is drums. Chosen automatically"), "program": field("number", "General MIDI instrument, 1 to 128"),
                "notes": array(object([
                    "pitch": ["type": ["number", "string"], "description": "0 to 127, or a name as Logic shows it: C3 is middle C (60)"],
                    "at": field("number", "Start"), "duration": field("number", "Length"), "velocity": field("number", "1 to 127, default 80"),
                ], required: ["pitch", "at", "duration"]), "Notes"),
                "controls": array(object(["controller": field("number", "Such as 1 modulation, 7 volume, 10 pan, 11 expression, 64 sustain"), "at": field("number", "Time"), "value": field("number", "0 to 127")],
                                         required: ["controller", "at", "value"]), "Controller changes"),
            ]), "Tracks"),
            "open": field("boolean", "Also open it in Logic Pro"),
        ], required: ["output", "tracks"]), readOnly: false) { args in
        let output = try Paths.newFile(try args.string("output"), extensions: ["mid", "midi"])
        let data = try MIDIFile.build(args)
        try data.write(to: output, options: .withoutOverwriting)
        var report: JSON = ["output": output.path, "contents": try MIDIFile.inspect(data)]
        if args.raw["open"] as? Bool == true { report["logic"] = try Logic.open(output) }
        return text(report)
    }

    static let logicRenderMIDI = Tool(name: "logic_render_midi", description: "Turn a MIDI file into audio with the General MIDI instruments built into macOS, in seconds and without opening Logic Pro. Good for a quick listen or simple music under a video; Logic Pro has better sounds.",
        schema: object(["path": field("string", ".mid file"), "output": field("string", "New .wav or .aiff file")], required: ["path", "output"]), readOnly: false) { args in
        let source = try Paths.existing(try args.string("path"))
        _ = try MIDIFile.inspect(try Data(contentsOf: source))
        return text(try MIDIAudio.render(source, to: try Paths.newFile(try args.string("output"), extensions: ["wav", "aiff", "aif"])))
    }

    static let logicInspect = Tool(name: "logic_inspect", description: "Read a saved Logic Pro project (.logicx) without opening it: tempo, key, time signature, number of tracks, audio files. Also summarises MIDI files.",
        schema: object(["path": field("string", ".logicx or .mid")], required: ["path"]), readOnly: true) { args in
        let url = try Paths.existing(try args.string("path"))
        return text(["mid", "midi"].contains(url.pathExtension.lowercased()) ? try MIDIFile.inspect(try Data(contentsOf: url)) : try Logic.inspect(url))
    }

    static let logicOpen = Tool(name: "logic_open", description: "Open a project, MIDI file or audio file in Logic Pro, in the background.",
        schema: object(["path": field("string", ".logicx, .mid or an audio file")], required: ["path"]), readOnly: false) { args in
        text(try Logic.open(try Paths.existing(try args.string("path"))))
    }

    static let logicMixer = Tool(name: "logic_mixer", description: """
        See and operate the transport and mixer of the project open in Logic Pro through a virtual mixer. Shows eight channels at a time. Without an action it reports the state. \
        Needs a one-time setup by the user, which the error explains. This changes the open project, and record adds a recording, so do it only when the user asked for it.
        """,
        schema: object([
            "action": field("string", "play, stop, record, rewind, forward, cycle, metronome, undo, save, next_channels, previous_channels, fader, pan, mute, solo, arm or select"),
            "channel": field("number", "1 to 8, as reported; 9 is the master fader"), "position": field("number", "For fader: 0 (silent) to 1 (top)"),
            "steps": field("number", "For pan: positive turns right, negative left"), "on": field("boolean", "For mute, solo, arm, cycle and metronome: the wanted state, default true"),
        ]), readOnly: false) { args in
        text(try Mixer.run(args))
    }

    // MARK: Keynote, Pages, Numbers

    static let iworkServers = Tool(name: "iwork_servers", description: "Keynote, Pages and Numbers have their own MCP servers, made by Apple, for editing open documents. Shows whether they are on, their address, and how the user connects them.",
        schema: object([:]), readOnly: true) { _ in text(try IWork.servers()) }

    // One per app, so that switching an app off in Kurbel also switches off its exports.
    static let keynoteExport = export("keynote", "Keynote or PowerPoint presentation", "Slide images go into a new folder, one per slide. Good for turning slides into video material.",
        "movie_format (format720p, format1080p, format2160p), movie_framerate (FPS30, FPS60). Movies are H.264 without transparency, all_stages (one image per build), skipped_slides")
    static let pagesExport = export("pages", "Pages or Word document", "", "image_quality, title and author for epub, include_comments")
    static let numbersExport = export("numbers", "Numbers, Excel or CSV spreadsheet", "", "exclude_summary_worksheet, include_comments")

    private static func export(_ app: String, _ thing: String, _ note: String, _ options: String) -> Tool {
        let formats = IWork.kinds[app]!.formats.keys.sorted().joined(separator: ", ")
        return Tool(name: "\(app)_export", description: "Export a \(thing) to \(formats). Works on a copy, in the background. \(note) A long export keeps running after this returns; call again with only output to follow it.",
            schema: object([
                "path": field("string", IWork.kinds[app]!.reads.map { "." + $0 }.joined(separator: ", ")), "format": field("string", formats), "output": field("string", "New file or folder"),
                "options": field("object", options), "wait_seconds": field("number", "Default 45, at most 50"),
            ], required: ["output"]), readOnly: false) { args in
            let wait = args.optionalDouble("wait_seconds") ?? 45, output = try args.string("output")
            guard let path = args.optionalString("path") else { return text(try IWork.status(of: try Paths.expand(output), wait: wait)) }
            return text(try IWork.export(try Paths.existing(path), with: app, format: try args.string("format").lowercased(), output: output, options: args.raw["options"] as? JSON ?? [:], wait: wait))
        }
    }
}
