import Foundation

/// MCP tools for Blender (headless-first, with optional live add-on support).
public enum BlenderTools {
    private static func text(_ value: Any) -> [JSON] { textContent(value) }
    private static func field(_ type: String, _ about: String) -> JSON { Schema.field(type, about) }
    private static func object(_ properties: JSON, required: [String] = []) -> JSON { Schema.object(properties, required: required) }
    private static func array(_ item: JSON, _ about: String) -> JSON { Schema.array(item, about) }

    public static let all: [Tool] = [
        blenderStatus, blenderInspect, blenderReference, blenderEdit, blenderExport, blenderRender, blenderPreview,
    ]

    static let blenderStatus = Tool(
        name: "blender_status",
        description: "Check whether Blender is installed, its version, whether it is running, and whether the optional live add-on socket is connected.",
        schema: object([:]),
        readOnly: true
    ) { _ in
        text(Blender.status())
    }

    static let blenderInspect = Tool(
        name: "blender_inspect",
        description: "Inspect a .blend file (via a temporary APFS copy) or the live Blender session: objects, transforms, cameras, lights, materials, and render settings. Pass object to inspect one object in detail.",
        schema: object([
            "path": field("string", "Path to a .blend file; omit to inspect the live Blender session"),
            "object": field("string", "Optional object name to inspect in detail"),
        ]),
        readOnly: true
    ) { args in
        let objectName = args.optionalString("object")
        let cmd = objectName == nil ? "inspect_scene" : "inspect_object"
        let payload: JSON = objectName.map { ["object": $0] } ?? [:]
        if let path = args.optionalString("path") {
            let source = try Paths.existing(path)
            return text(try Blender.withCopy(of: source) { copy in
                try Blender.runHeadless(command: cmd, blend: copy, args: payload)
            })
        }
        return text(try BlenderSocket.call(command: cmd, args: payload))
    }

    static let blenderReference = Tool(
        name: "blender_reference",
        description: "List supported typed operations, property names, enums, and ranges queried dynamically from Blender's RNA schema.",
        schema: object(["topic": field("string", "steps, objects, materials, lights, cameras, or render")], required: ["topic"]),
        readOnly: true
    ) { args in
        let payload: JSON = ["topic": try args.string("topic")]
        if (try? BlenderSocket.ping()) == true {
            return text(try BlenderSocket.call(command: "rna_reference", args: payload))
        }
        return text(try Blender.runHeadless(command: "rna_reference", blend: nil, args: payload))
    }

    static let blenderEdit = Tool(
        name: "blender_edit",
        description: "Apply an ordered list of typed scene edits (add, set, delete, material, camera, light) to a .blend file and save to a new output file, or apply to the live Blender session (requires permission even for unsaved scenes).",
        schema: object([
            "path": field("string", "Source .blend file. Without it a new scene starts with only a Camera and a Light"),
            "output": field("string", "New .blend output path (required for headless mode; existing files are never overwritten)"),
            "live": field("boolean", "Set true to apply to the connected live Blender session instead of headless mode"),
            "user_document": field("boolean", "Set true only after user approval for this live scene, including unsaved work"),
            "steps": array(object([
                "do": field("string", "add, set, delete, material, camera, or light"),
                "object": field("string", "Target object name"),
                "type": field("string", "For add: cube, sphere, cylinder, plane, cone, torus, camera, point, sun, spot or area"),
                "name": field("string", "Name for a new object or material"),
                "properties": field("object", "Typed properties: location [x,y,z], rotation [x,y,z], scale [x,y,z], color [r,g,b,a], metallic, roughness, energy"),
            ], required: ["do"]), "Ordered edit steps"),
        ], required: ["steps"]),
        readOnly: false
    ) { args in
        let steps = args.list("steps").map(\.raw)
        guard !steps.isEmpty else { throw BridgeError("Give at least one step.") }

        if args.raw["live"] as? Bool == true {
            guard args.raw["path"] == nil, args.raw["output"] == nil else {
                throw BridgeError("Live edits affect the connected scene directly. Omit path and output, or use headless mode.")
            }
            guard args.raw["user_document"] as? Bool == true else {
                throw BridgeError("Ask before editing the live scene, including unsaved work. Then set user_document to true.")
            }
            return text(try BlenderSocket.call(command: "apply_steps", args: [
                "steps": steps,
                "user_document": args.raw["user_document"] as? Bool ?? false,
            ]))
        }
        let output = try Paths.newFile(try args.string("output"), extensions: ["blend"])
        let payload: JSON = ["steps": steps, "output": output.path]
        if let path = args.optionalString("path") {
            let source = try Paths.existing(path)
            return text(try Blender.withCopy(of: source) { copy in
                try Blender.runHeadless(command: "apply_steps", blend: copy, args: payload)
            })
        }
        return text(try Blender.runHeadless(command: "apply_steps", blend: nil, args: payload))
    }

    static let blenderExport = Tool(
        name: "blender_export",
        description: "Export a .blend file (or live scene) to a new glb, gltf, usdz, usd, fbx, obj, or stl file. Existing files are never overwritten.",
        schema: object([
            "path": field("string", "Source .blend file; omit to export the live Blender session"),
            "output": field("string", "New output file path (.glb, .gltf, .usdz, .usd, .fbx, .obj, .stl)"),
        ], required: ["output"]),
        readOnly: false
    ) { args in
        let output = try Paths.newFile(try args.string("output"), extensions: ["glb", "gltf", "usdz", "usd", "fbx", "obj", "stl"])
        let payload: JSON = ["output": output.path]
        if let path = args.optionalString("path") {
            let source = try Paths.existing(path)
            return text(try Blender.withCopy(of: source) { copy in
                try Blender.runHeadless(command: "export_file", blend: copy, args: payload)
            })
        }
        return text(try BlenderSocket.call(command: "export_file", args: payload))
    }

    static let blenderRender = Tool(
        name: "blender_render",
        description: "Render a still frame of a .blend file headlessly in the background (one render at a time) to a new PNG or JPEG.",
        schema: object([
            "path": field("string", "Source .blend file"),
            "output": field("string", "New .png or .jpg output file"),
            "engine": field("string", "CYCLES or BLENDER_EEVEE (BLENDER_EEVEE_NEXT is automatically mapped on Blender 5.x)"),
            "samples": field("integer", "Render samples (default 32)"),
            "width": field("integer", "Width in pixels"),
            "height": field("integer", "Height in pixels"),
            "frame": field("integer", "Frame number to render"),
        ], required: ["path", "output"]),
        readOnly: false
    ) { args in
        let source = try Paths.existing(try args.string("path"))
        let output = try Paths.newFile(try args.string("output"), extensions: ["png", "jpg", "jpeg"])
        return text(try Blender.renderStill(
            blend: source,
            output: output,
            engine: args.optionalString("engine"),
            samples: args.optionalDouble("samples").map(Int.init),
            width: args.optionalDouble("width").map(Int.init),
            height: args.optionalDouble("height").map(Int.init),
            frame: args.optionalDouble("frame").map(Int.init)
        ))
    }

    static let blenderPreview = Tool(
        name: "blender_preview",
        description: "Render a fast, bounded JPEG preview of a .blend file (or live scene) so you can inspect the 3D result.",
        schema: object([
            "path": field("string", "Source .blend file; omit for the live Blender session"),
            "size": field("integer", "Longest side in pixels, default 768"),
            "samples": field("integer", "Preview samples, default 16"),
        ]),
        readOnly: true
    ) { args in
        let temp = try TemporaryDirectory()
        let file = temp.url.appendingPathComponent("preview.jpg")
        let size = min(max(Int(args.optionalDouble("size") ?? 768), 128), 1600)
        let samples = min(max(Int(args.optionalDouble("samples") ?? 16), 4), 64)
        let payload: JSON = ["output": file.path, "size": size, "samples": samples]
        if let path = args.optionalString("path") {
            let source = try Paths.existing(path)
            _ = try Blender.withCopy(of: source) { copy in
                try Blender.runHeadless(command: "render_preview", blend: copy, args: payload, timeout: 120)
            }
        } else {
            _ = try BlenderSocket.call(command: "render_preview", args: payload, timeout: 120)
        }
        return [imageContent(jpeg: try Data(contentsOf: file))]
    }
}
