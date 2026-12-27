# SPDX-License-Identifier: GPL-3.0-only
# Follows the design of https://github.com/ahujasid/mcp-for-blender (GPL-3.0). See README.md in this folder.
bl_info = {
    "name": "Kurbel Bridge (Hardened)",
    "author": "Kurbel (adapted from ahujasid/mcp-for-blender)",
    "version": (0, 1, 0),
    "blender": (4, 0, 0),
    "location": "View3D > Sidebar > Kurbel",
    "description": "Typed, local-only Unix socket bridge for Kurbel (no arbitrary code execution).",
    "category": "System",
}

import json
import os
import queue
import stat
import time
import socket
import threading
import bpy

SOCKET_PATH = os.environ.get("KURBEL_BLENDER_SOCKET") or os.path.expanduser("~/Library/Caches/Kurbel/blender.sock")
MUTATING_COMMANDS = {"apply_steps"}

_server_socket = None
_server_thread = None
_running = False
_work_queue = queue.Queue()
_socket_identity = None


def _vec3(v):
    return [round(float(x), 4) for x in v]


def _cmd_inspect_scene(_args):
    scene = bpy.context.scene
    return {
        "blender_version": bpy.app.version_string,
        "scene": scene.name,
        "engine": scene.render.engine,
        "resolution": [scene.render.resolution_x, scene.render.resolution_y],
        "frame_range": [scene.frame_start, scene.frame_end],
        "camera": scene.camera.name if scene.camera else None,
        "objects": [
            {
                "name": o.name,
                "type": o.type,
                "location": _vec3(o.location),
                "rotation": _vec3(o.rotation_euler),
                "scale": _vec3(o.scale),
                "visible": not o.hide_viewport,
            }
            for o in scene.objects
        ],
        "materials": [m.name for m in bpy.data.materials],
    }


def _cmd_inspect_object(args):
    name = args.get("object")
    obj = bpy.data.objects.get(name)
    if obj is None:
        raise ValueError(f"No object named '{name}'.")
    return {
        "name": obj.name,
        "type": obj.type,
        "location": _vec3(obj.location),
        "rotation": _vec3(obj.rotation_euler),
        "scale": _vec3(obj.scale),
        "dimensions": _vec3(obj.dimensions),
        "modifiers": [{"name": m.name, "type": m.type} for m in obj.modifiers],
    }


def _cmd_rna_reference(args):
    topic = args.get("topic", "steps")
    if topic == "steps":
        return {
            "add": "Create cube, sphere, cylinder, plane, cone, torus, camera, or light.",
            "set": "Set location, rotation, scale, or visible on an object.",
            "delete": "Remove an object.",
            "material": "Create/assign Principled BSDF material (color, metallic, roughness).",
            "camera": "Configure active camera.",
            "light": "Configure light energy/color.",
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
        raise ValueError(f"Unknown topic '{topic}'.")
    return {
        "topic": topic,
        "writable_properties": {
            p.identifier: p.type for p in cls.bl_rna.properties if p.identifier != "rna_type" and not p.is_readonly
        },
    }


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


def _cmd_apply_steps(args):
    steps = args.get("steps", [])
    applied = []
    ops = {
        "cube": bpy.ops.mesh.primitive_cube_add,
        "sphere": bpy.ops.mesh.primitive_uv_sphere_add,
        "cylinder": bpy.ops.mesh.primitive_cylinder_add,
        "plane": bpy.ops.mesh.primitive_plane_add,
        "cone": bpy.ops.mesh.primitive_cone_add,
        "torus": bpy.ops.mesh.primitive_torus_add,
    }
    for idx, step in enumerate(steps):
        action = step.get("do")
        props = step.get("properties") or {}
        if action == "add":
            kind = str(step.get("type", "")).lower()
            name = step.get("name")
            if kind in ops:
                ops[kind]()
                obj = bpy.context.active_object
            elif kind in ("point", "sun", "spot", "area"):
                data = bpy.data.lights.new(name=name or f"{kind}_light", type=kind.upper())
                obj = bpy.data.objects.new(name=name or f"{kind}_light", object_data=data)
                bpy.context.scene.collection.objects.link(obj)
            elif kind == "camera":
                data = bpy.data.cameras.new(name=name or "Camera")
                obj = bpy.data.objects.new(name=name or "Camera", object_data=data)
                bpy.context.scene.collection.objects.link(obj)
            else:
                raise ValueError(f"Step {idx + 1}: unsupported type '{kind}'.")
            if name:
                obj.name = name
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
            if not hasattr(obj.data, "materials"):
                raise ValueError(f"Step {idx + 1}: {obj.name} cannot accept materials.")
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
            raise ValueError(f"Step {idx + 1}: unsupported action '{action}'.")
    return {"applied": applied, "scene": _cmd_inspect_scene({})}


def _cmd_export_file(args):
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


def _cmd_render_preview(args):
    output = args["output"]
    if os.path.exists(output):
        raise ValueError(f"{output} already exists; existing files are never overwritten.")
    scene = bpy.context.scene
    size = max(128, min(1600, int(args.get("size", 768))))
    percentage = scene.render.resolution_percentage
    samples = scene.cycles.samples if scene.render.engine == "CYCLES" else None
    color_mode = scene.render.image_settings.color_mode
    prev = (scene.render.resolution_x, scene.render.resolution_y, scene.render.filepath, scene.render.image_settings.file_format)
    try:
        scene.render.resolution_percentage = 100
        if samples is not None:
            scene.cycles.samples = max(4, min(64, int(args.get("samples", 16))))
        aspect = prev[0] / max(1, prev[1])
        scene.render.resolution_x = size if aspect >= 1 else max(64, int(round(size * aspect)))
        scene.render.resolution_y = max(64, int(round(size / aspect))) if aspect >= 1 else size
        scene.render.image_settings.file_format = "JPEG"
        scene.render.filepath = output
        bpy.ops.render.render(write_still=True)
    finally:
        scene.render.resolution_x, scene.render.resolution_y, scene.render.filepath, scene.render.image_settings.file_format = prev
        scene.render.image_settings.color_mode = color_mode
        scene.render.resolution_percentage = percentage
        if samples is not None:
            scene.cycles.samples = samples
    return {"output": output, "bytes": os.path.getsize(output)}


HANDLERS = {
    "inspect_scene": _cmd_inspect_scene,
    "inspect_object": _cmd_inspect_object,
    "rna_reference": _cmd_rna_reference,
    "apply_steps": _cmd_apply_steps,
    "export_file": _cmd_export_file,
    "render_preview": _cmd_render_preview,
}


def _dispatch_on_main_thread(cmd, args):
    if cmd == "ping":
        return {"pong": True, "version": bpy.app.version_string}

    current = bpy.data.filepath
    if cmd in MUTATING_COMMANDS and args.get("user_document") is not True:
        name = os.path.basename(current) or "Unsaved live scene"
        raise ValueError(f"{name}: ask the user first, then repeat with user_document: true.")

    if cmd not in HANDLERS:
        raise ValueError(f"Unsupported live command '{cmd}'.")

    try:
        return HANDLERS[cmd](args)
    finally:
        # A later step can fail after earlier steps changed the scene.
        if cmd in MUTATING_COMMANDS and bpy.ops.ed.undo_push.poll():
            bpy.ops.ed.undo_push(message=f"Kurbel: {cmd}")


def _timer_pump():
    # Run at most one request per tick so the UI can service events between clients.
    try:
        cmd, args, deadline, done, box = _work_queue.get_nowait()
    except queue.Empty:
        return 0.05 if _running else None
    try:
        if time.monotonic() >= deadline:
            raise TimeoutError("Expired before execution.")
        box["response"] = {"ok": True, "result": _dispatch_on_main_thread(cmd, args)}
    except Exception as exc:
        box["response"] = {"ok": False, "error": str(exc)}
    finally:
        done.set()
    return 0.01 if _running else None


def _handle_client(conn, work):
    with conn:
        conn.settimeout(5)
        request_id = None
        try:
            with conn.makefile("rb") as reader:
                line = reader.readline(4 * 1024 * 1024 + 1)
            if not line:
                return
            if not line.endswith(b"\n"):
                raise ValueError("Incomplete or oversized Blender request.")
            req = json.loads(line)
            request_id = req.get("id")
            cmd, args = req.get("cmd"), req.get("args", {})
            if not isinstance(args, dict) or not isinstance(cmd, str):
                raise ValueError("Expected a command and an arguments object.")
            timeout = 2 if cmd == "ping" else 115 if cmd == "render_preview" else 40
            done, box = threading.Event(), {}
            work.put_nowait((cmd, args, time.monotonic() + timeout, done, box))
            if not done.wait(timeout):
                raise TimeoutError("Blender busy. Inspect the scene before retrying edits.")
            reply = box["response"]
        except Exception as exc:
            reply = {"ok": False, "error": str(exc) or "Blender queue full."}
        try:
            conn.sendall((json.dumps({"id": request_id, **reply}) + "\n").encode())
        except OSError:
            pass


def _serve(listener, work):
    while True:
        try:
            conn, _ = listener.accept()
        except socket.timeout:
            continue
        except OSError:
            return
        threading.Thread(target=_handle_client, args=(conn, work), daemon=True).start()


def start_bridge():
    global _running, _server_socket, _server_thread, _socket_identity, _work_queue
    if _running:
        return
    os.makedirs(os.path.dirname(SOCKET_PATH), mode=0o700, exist_ok=True)
    # A second Blender instance must not detach an existing session or remove a regular file.
    if os.path.lexists(SOCKET_PATH):
        previous = os.lstat(SOCKET_PATH)
        if not stat.S_ISSOCK(previous.st_mode) or previous.st_uid != os.getuid():
            raise RuntimeError("Blender socket path already occupied.")
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as probe:
            probe.settimeout(1)
            try:
                probe.connect(SOCKET_PATH)
            except ConnectionRefusedError:
                if os.path.samestat(previous, os.lstat(SOCKET_PATH)):
                    os.unlink(SOCKET_PATH)
            else:
                raise RuntimeError("Another Kurbel Blender session is already connected.")
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        listener.bind(SOCKET_PATH)
        _socket_identity = os.lstat(SOCKET_PATH)
        os.chmod(SOCKET_PATH, 0o600)
        listener.listen(8)
        listener.settimeout(0.5)
    except Exception:
        listener.close()
        raise
    _server_socket = listener
    _work_queue = queue.Queue(maxsize=32)
    _running = True
    _server_thread = threading.Thread(target=_serve, args=(listener, _work_queue), daemon=True)
    _server_thread.start()
    bpy.app.timers.register(_timer_pump, persistent=True)


def stop_bridge():
    global _running, _server_socket, _socket_identity
    _running = False
    if bpy.app.timers.is_registered(_timer_pump):
        bpy.app.timers.unregister(_timer_pump)
    if _server_socket:
        _server_socket.close()
        _server_socket = None
    if _socket_identity is not None:
        try:
            if os.path.samestat(_socket_identity, os.lstat(SOCKET_PATH)):
                os.unlink(SOCKET_PATH)
        except FileNotFoundError:
            pass
        _socket_identity = None


def register():
    start_bridge()


def unregister():
    stop_bridge()
