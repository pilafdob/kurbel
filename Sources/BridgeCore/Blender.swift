import Foundation

/// Controls Blender headlessly (Mode A) via `--background`, or live (Mode B) via the optional Kurbel add-on
/// over a private Unix domain socket. Never executes arbitrary Python code from agents.
public enum Blender {
    private static var locks: [String: NSLock] = [:]
    private static let locksGuard = NSLock()

    public static var socketPath: String {
        if let path = ProcessInfo.processInfo.environment["KURBEL_BLENDER_SOCKET"], path.hasPrefix("/") { return path }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/Kurbel/blender.sock").path
    }

    public static func binaryPath() throws -> String {
        let path = try CreatorApp.blender.require().appendingPathComponent("Contents/MacOS/Blender").path
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw BridgeError("Blender executable not found at \(path).")
        }
        return path
    }

    /// Serializes operations targeting the same .blend file.
    private static func exclusively<T>(_ file: URL, _ body: () throws -> T) rethrows -> T {
        let key = file.resolvingSymlinksInPath().path
        locksGuard.lock()
        let lock = locks[key] ?? NSLock()
        locks[key] = lock
        locksGuard.unlock()
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    /// APFS copy-on-read clone so inspecting or exporting never touches the user's .blend file.
    public static func withCopy<T>(of blend: URL, _ body: (URL) throws -> T) throws -> T {
        guard blend.pathExtension.lowercased() == "blend" else {
            throw BridgeError("Not a Blender file: \(blend.path)")
        }
        let temp = try TemporaryDirectory()
        let copy = temp.url.appendingPathComponent(blend.lastPathComponent)
        try exclusively(blend) {
            guard copyfile(blend.path, copy.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE)) == 0 else {
                throw BridgeError("Could not clone \(blend.path) for reading: \(String(cString: strerror(errno))).")
            }
        }
        return try body(copy)
    }

    // MARK: Status

    public static func status() -> JSON {
        let installed = CreatorApp.blender.url != nil
        let live = (try? BlenderSocket.ping()) == true
        return [
            "installed": installed,
            "version": CreatorApp.blender.version ?? "not installed",
            "running": CreatorApp.blender.isRunning,
            "live_addon_connected": live,
            "socket_path": socketPath,
        ]
    }

    // MARK: Mode A — Headless CLI

    /// Runs a fixed, typed command in Blender's headless runner. Request and response travel as JSON files
    /// so Blender's noisy stdout/stderr never corrupts structured output.
    public static func runHeadless(
        command: String,
        blend: URL?,
        args: JSON = [:],
        timeout: TimeInterval = 180
    ) throws -> JSON {
        let temp = try TemporaryDirectory()
        let runnerURL = temp.url.appendingPathComponent("blender_runner.py")
        let reqURL = temp.url.appendingPathComponent("request.json")
        let resURL = temp.url.appendingPathComponent("response.json")

        try Data(runnerScript.utf8).write(to: runnerURL, options: .atomic)
        let payload: JSON = ["cmd": command, "args": args]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        try data.write(to: reqURL, options: .atomic)

        var cli = ["--background", "--factory-startup", "--python-exit-code", "1"]
        if let blend { cli.append(blend.path) }
        cli += ["--python", runnerURL.path, "--", reqURL.path, resURL.path]

        let result = try Command.run(try binaryPath(), cli, timeout: timeout)
        guard !result.timedOut else {
            throw BridgeError("Blender did not finish '\(command)' within \(Int(timeout)) s.")
        }
        if let raw = try? Data(contentsOf: resURL),
           let parsed = try? JSONSerialization.jsonObject(with: raw) as? JSON {
            if parsed["ok"] as? Bool == true {
                return parsed["result"] as? JSON ?? [:]
            }
            let message = parsed["error"] as? String ?? "Blender command '\(command)' failed."
            throw BridgeError(message)
        }
        guard result.status == 0 else {
            let tail = (result.usefulStderr.isEmpty ? result.stdout : result.usefulStderr)
                .split(separator: "\n").suffix(8).joined(separator: "\n")
            throw BridgeError("Blender failed '\(command)' (exit \(result.status)): \(tail)")
        }
        throw BridgeError("Blender exited without writing a response for '\(command)'.")
    }

    // MARK: Mode A — Background Render Queue

    /// Single-render queue mirrored from Compressor.withActiveRender to avoid GPU/Metal contention.
    private static func withActiveRender(_ body: (URL?) throws -> URL) throws {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/Kurbel")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("active-blender-render").path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw BridgeError("Could not open Blender render queue file.") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard flock(fd, LOCK_EX) == 0 else { throw BridgeError("Could not lock Blender render queue file.") }
        let known = String(decoding: try file.readToEnd() ?? Data(), as: UTF8.self)
        let next = try body(known.isEmpty ? nil : URL(fileURLWithPath: known))
        try file.truncate(atOffset: 0)
        try file.write(contentsOf: Data(next.path.utf8))
    }

    public static func renderStill(
        blend: URL,
        output: URL,
        engine: String?,
        samples: Int?,
        width: Int?,
        height: Int?,
        frame: Int?
    ) throws -> JSON {
        var out: JSON = [:]
        try withActiveRender { _ in
            out = try withCopy(of: blend) { copy in
                var args: JSON = ["output": output.path]
                if let engine { args["engine"] = engine }
                if let samples { args["samples"] = samples }
                if let width { args["width"] = width }
                if let height { args["height"] = height }
                if let frame { args["frame"] = frame }
                return try runHeadless(command: "render_still", blend: copy, args: args, timeout: 600)
            }
            return output
        }
        return out
    }

    // MARK: Embedded Typed Runner (Zero exec/eval)

    static let runnerScript = #"""
import json
import os
import sys
import bpy


def _vec3(v):
    return [round(float(x), 4) for x in v]


def _enable_metal_if_available():
    scene = bpy.context.scene
    if scene.render.engine != "CYCLES":
        return
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        used = False
        for d in prefs.devices:
            if d.type == "METAL":
                d.use = True
                used = True
        if used:
            scene.cycles.device = "GPU"
    except Exception:
        pass


def cmd_inspect_scene(_args):
    scene = bpy.context.scene
    objects = []
    for obj in scene.objects:
        objects.append({
            "name": obj.name,
            "type": obj.type,
            "location": _vec3(obj.location),
            "rotation": _vec3(obj.rotation_euler),
            "scale": _vec3(obj.scale),
            "visible": not obj.hide_viewport,
            "materials": [m.name for m in obj.data.materials if m] if hasattr(obj.data, "materials") else [],
        })
    return {
        "blender_version": bpy.app.version_string,
        "scene": scene.name,
        "engine": scene.render.engine,
        "resolution": [scene.render.resolution_x, scene.render.resolution_y],
        "frame_range": [scene.frame_start, scene.frame_end],
        "camera": scene.camera.name if scene.camera else None,
        "objects": objects,
        "materials": [m.name for m in bpy.data.materials],
    }


def cmd_inspect_object(args):
    name = args.get("object")
    obj = bpy.data.objects.get(name)
    if obj is None:
        raise ValueError(f"No object named '{name}'.")
    info = {
        "name": obj.name,
        "type": obj.type,
        "location": _vec3(obj.location),
        "rotation": _vec3(obj.rotation_euler),
        "scale": _vec3(obj.scale),
        "dimensions": _vec3(obj.dimensions),
        "modifiers": [{"name": m.name, "type": m.type} for m in obj.modifiers],
    }
    if obj.type == "MESH":
        info["vertices"] = len(obj.data.vertices)
        info["polygons"] = len(obj.data.polygons)
    elif obj.type == "LIGHT":
        info["light_type"] = obj.data.type
        info["energy"] = round(float(obj.data.energy), 3)
        info["color"] = _vec3(obj.data.color)
    elif obj.type == "CAMERA":
        info["lens_mm"] = round(float(obj.data.lens), 2)
    return info


def cmd_rna_reference(args):
    topic = args.get("topic", "steps")
    if topic == "steps":
        return {
            "add": "Create a primitive mesh (cube, sphere, cylinder, plane, cone, torus), camera, or light.",
            "set": "Set location, rotation, scale, visible, or name on an existing object.",
            "delete": "Remove an object from the scene.",
            "material": "Create or assign a Principled BSDF material (color [r,g,b,a], metallic, roughness).",
            "camera": "Set active camera, lens_mm, location, or rotation.",
            "light": "Set energy, color [r,g,b], or light_type (POINT, SUN, SPOT, AREA).",
        }
    type_map = {
        "objects": bpy.types.Object,
        "materials": bpy.types.Material,
        "lights": bpy.types.Light,
        "cameras": bpy.types.Camera,
        "render": bpy.types.RenderSettings,
    }
    cls = type_map.get(topic)
    if cls is None:
        raise ValueError(f"Unknown topic '{topic}'. Use steps, objects, materials, lights, cameras, or render.")
    props = {}
    for p in cls.bl_rna.properties:
        if p.identifier == "rna_type" or p.is_readonly:
            continue
        props[p.identifier] = p.type
    return {"topic": topic, "writable_properties": props}


def _create_primitive(kind, name):
    ops = {
        "cube": bpy.ops.mesh.primitive_cube_add,
        "sphere": bpy.ops.mesh.primitive_uv_sphere_add,
        "cylinder": bpy.ops.mesh.primitive_cylinder_add,
        "plane": bpy.ops.mesh.primitive_plane_add,
        "cone": bpy.ops.mesh.primitive_cone_add,
        "torus": bpy.ops.mesh.primitive_torus_add,
    }
    if kind in ops:
        ops[kind]()
        obj = bpy.context.active_object
    elif kind in ("point", "sun", "spot", "area"):
        light_data = bpy.data.lights.new(name=name or f"{kind}_light", type=kind.upper())
        obj = bpy.data.objects.new(name=name or f"{kind}_light", object_data=light_data)
        bpy.context.scene.collection.objects.link(obj)
    elif kind == "camera":
        cam_data = bpy.data.cameras.new(name=name or "Camera")
        obj = bpy.data.objects.new(name=name or "Camera", object_data=cam_data)
        bpy.context.scene.collection.objects.link(obj)
    else:
        raise ValueError(f"Unsupported add type '{kind}'.")
    if name:
        obj.name = name
    return obj


def _apply_properties(obj, props):
    if "location" in props:
        obj.location = tuple(float(v) for v in props["location"])
    if "rotation" in props:
        obj.rotation_euler = tuple(float(v) for v in props["rotation"])
    if "scale" in props:
        obj.scale = tuple(float(v) for v in props["scale"])
    if "visible" in props:
        obj.hide_viewport = not bool(props["visible"])
        obj.hide_render = not bool(props["visible"])
    if obj.type == "LIGHT":
        if "energy" in props:
            obj.data.energy = float(props["energy"])
        if "color" in props:
            obj.data.color = tuple(float(v) for v in props["color"][:3])
    if obj.type == "CAMERA":
        if "lens_mm" in props:
            obj.data.lens = float(props["lens_mm"])
        # Without a camera nothing can be rendered, so the first one is used.
        if bpy.context.scene.camera is None:
            bpy.context.scene.camera = obj


def _target(step, idx, kind=None):
    """The object a step names, or an error that says what there is."""
    wanted = {"CAMERA": "camera", "LIGHT": "light"}.get(kind, "object")
    names = [o.name for o in bpy.data.objects if kind is None or o.type == kind]
    there = ", ".join(names[:20]) or "none"
    if not isinstance(step.get("object"), str):
        raise ValueError(f"Step {idx + 1} ({step.get('do')}): say which {wanted} with 'object'. New ones are made with do add. There: {there}.")
    obj = bpy.data.objects.get(step["object"])
    if obj is None or (kind and obj.type != kind):
        raise ValueError(f"Step {idx + 1}: no {wanted} '{step['object']}'. There: {there}.")
    return obj


def cmd_apply_steps(args):
    steps = args.get("steps", [])
    applied = []
    for idx, step in enumerate(steps):
        action = step.get("do")
        props = step.get("properties") or {}
        if action == "add":
            obj = _create_primitive(str(step.get("type", "")).lower(), step.get("name"))
            _apply_properties(obj, props)
            applied.append({"do": "add", "object": obj.name})
        elif action == "set":
            obj = _target(step, idx)
            _apply_properties(obj, props)
            applied.append({"do": "set", "object": obj.name})
        elif action == "delete":
            obj = _target(step, idx)
            bpy.data.objects.remove(obj, do_unlink=True)
            applied.append({"do": "delete", "object": step.get("object")})
        elif action == "material":
            obj = _target(step, idx)
            mat_name = step.get("name") or f"{obj.name}_Material"
            mat = bpy.data.materials.get(mat_name) or bpy.data.materials.new(name=mat_name)
            mat.use_nodes = True
            bsdf = mat.node_tree.nodes.get("Principled BSDF")
            if bsdf:
                if "color" in props:
                    c = [float(v) for v in props["color"]]
                    bsdf.inputs["Base Color"].default_value = tuple(c if len(c) == 4 else c + [1.0])
                if "metallic" in props:
                    bsdf.inputs["Metallic"].default_value = float(props["metallic"])
                if "roughness" in props:
                    bsdf.inputs["Roughness"].default_value = float(props["roughness"])
            if obj.data.materials:
                obj.data.materials[0] = mat
            else:
                obj.data.materials.append(mat)
            applied.append({"do": "material", "object": obj.name, "material": mat.name})
        elif action == "camera":
            obj = _target(step if step.get("object") else dict(step, object=getattr(bpy.context.scene.camera, "name", None)), idx, "CAMERA")
            _apply_properties(obj, props)
            bpy.context.scene.camera = obj
            applied.append({"do": "camera", "object": obj.name})
        elif action == "light":
            obj = _target(step, idx, "LIGHT")
            _apply_properties(obj, props)
            applied.append({"do": "light", "object": obj.name})
        else:
            raise ValueError(f"Step {idx + 1}: unknown action '{action}'.")

    output = args.get("output")
    if output:
        if os.path.exists(output):
            raise ValueError(f"{output} already exists; existing files are never overwritten.")
        bpy.ops.wm.save_as_mainfile(filepath=output)
    return {"applied": applied, "scene": cmd_inspect_scene({})}


def cmd_export_file(args):
    output = args["output"]
    if os.path.exists(output):
        raise ValueError(f"{output} already exists; existing files are never overwritten.")
    ext = os.path.splitext(output)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.export_scene.gltf(filepath=output, export_format="GLB" if ext == ".glb" else "GLTF_SEPARATE")
    elif ext in (".usd", ".usdz"):
        bpy.ops.wm.usd_export(filepath=output)
    elif ext == ".fbx":
        bpy.ops.export_scene.fbx(filepath=output)
    elif ext == ".obj":
        bpy.ops.wm.obj_export(filepath=output)
    elif ext == ".stl":
        bpy.ops.wm.stl_export(filepath=output)
    else:
        raise ValueError(f"Unsupported export extension '{ext}'.")
    return {"output": output, "bytes": os.path.getsize(output)}


def cmd_render_still(args):
    output = args["output"]
    if os.path.exists(output):
        raise ValueError(f"{output} already exists; existing files are never overwritten.")
    scene = bpy.context.scene
    if "engine" in args:
        engine = args["engine"]
        available = [i.identifier for i in scene.render.bl_rna.properties["engine"].enum_items]
        if engine == "BLENDER_EEVEE_NEXT" and "BLENDER_EEVEE_NEXT" not in available and "BLENDER_EEVEE" in available:
            engine = "BLENDER_EEVEE"
        elif engine == "BLENDER_EEVEE" and "BLENDER_EEVEE" not in available and "BLENDER_EEVEE_NEXT" in available:
            engine = "BLENDER_EEVEE_NEXT"
        scene.render.engine = engine
    _enable_metal_if_available()
    if "samples" in args and scene.render.engine == "CYCLES":
        scene.cycles.samples = int(args["samples"])
    if "width" in args:
        scene.render.resolution_x = int(args["width"])
    if "height" in args:
        scene.render.resolution_y = int(args["height"])
    if "frame" in args:
        scene.frame_set(int(args["frame"]))
    ext = os.path.splitext(output)[1].lower()
    scene.render.image_settings.file_format = "JPEG" if ext in (".jpg", ".jpeg") else "PNG"
    scene.render.filepath = output
    bpy.ops.render.render(write_still=True)
    return {"output": output, "bytes": os.path.getsize(output), "engine": scene.render.engine}


def cmd_render_preview(args):
    scene = bpy.context.scene
    size = int(args.get("size", 768))
    aspect = scene.render.resolution_x / max(1, scene.render.resolution_y)
    if aspect >= 1.0:
        w, h = size, max(64, int(round(size / aspect)))
    else:
        w, h = max(64, int(round(size * aspect))), size
    return cmd_render_still({
        "output": args["output"],
        "samples": int(args.get("samples", 16)),
        "width": w,
        "height": h,
    })


HANDLERS = {
    "inspect_scene": cmd_inspect_scene,
    "inspect_object": cmd_inspect_object,
    "rna_reference": cmd_rna_reference,
    "apply_steps": cmd_apply_steps,
    "export_file": cmd_export_file,
    "render_still": cmd_render_still,
    "render_preview": cmd_render_preview,
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if len(argv) != 2:
        raise SystemExit("Usage: blender_runner.py -- <request.json> <response.json>")
    req_path, res_path = argv
    try:
        with open(req_path, "r", encoding="utf-8") as f:
            req = json.load(f)
        cmd = req.get("cmd")
        if cmd not in HANDLERS:
            raise ValueError(f"Unknown command '{cmd}'.")
        # A new scene starts with a camera and a light, but without Blender's cube, which nobody asked for.
        if not bpy.data.filepath and "Cube" in bpy.data.objects:
            bpy.data.objects.remove(bpy.data.objects["Cube"], do_unlink=True)
        result = HANDLERS[cmd](req.get("args") or {})
        response = {"ok": True, "result": result}
    except Exception as exc:
        response = {"ok": False, "error": str(exc)}
    with open(res_path, "w", encoding="utf-8") as f:
        json.dump(response, f)


if __name__ == "__main__":
    main()
"""#
}

/// Mode B client: speaks newline-delimited JSON to the optional `kurbel_blender_addon.py`
/// over a user-private (`0600`) Unix domain socket.
public enum BlenderSocket {
    private static func connect(to path: String) throws -> FileHandle {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw BridgeError("Could not create Unix socket.") }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd); throw BridgeError("Blender socket path is too long.")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            close(fd)
            throw BridgeError("Blender live add-on is not connected. Enable the Kurbel Blender add-on, or omit live mode to run headlessly.")
        }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    public static func ping() throws -> Bool {
        let reply = try call(command: "ping", args: [:], timeout: 3)
        return reply["pong"] as? Bool == true
    }

    public static func call(command: String, args: JSON = [:], timeout: TimeInterval = 45) throws -> JSON {
        let handle = try connect(to: Blender.socketPath)
        defer { try? handle.close() }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(handle.fileDescriptor, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let id = UUID().uuidString
        let req = try JSONSerialization.data(withJSONObject: ["id": id, "cmd": command, "args": args])
        try handle.write(contentsOf: req + Data([0x0A]))

        var buffer = Data()
        var replyData: Data?
        while true {
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = Darwin.recv(handle.fileDescriptor, &chunk, chunk.count, 0)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                throw BridgeError("Blender reply interrupted or timed out. Inspect the scene before retrying edits.")
            }
            buffer.append(contentsOf: chunk.prefix(count))
            guard buffer.count <= 32 * 1024 * 1024 else { throw BridgeError("Blender response exceeds 32 MiB.") }
            if let end = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<end]
                if !line.isEmpty {
                    replyData = Data(line)
                    break
                }
                buffer = Data(buffer[(end + 1)...])
            }
        }
        guard let replyData,
              let parsed = try? JSONSerialization.jsonObject(with: replyData) as? JSON else {
            throw BridgeError("Blender live add-on closed the connection without replying.")
        }
        guard parsed["id"] as? String == id else {
            throw BridgeError("Blender returned an unexpected reply ID.")
        }
        guard parsed["ok"] as? Bool == true else {
            throw BridgeError(parsed["error"] as? String ?? "Blender live command '\(command)' failed.")
        }
        return parsed["result"] as? JSON ?? [:]
    }
}
