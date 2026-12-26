extension AppGuides {
    static let blender = AppGuide(
        id: "blender",
        uri: "kurbel://guides/blender",
        app: .blender,
        title: "Blender",
        aliases: ["org.blenderfoundation.blender", "blender 5", "blend", "3d", "cycles", "eevee", "bpy"],
        summary: "Blender 5.x 3D/VFX/render model, headless CLI (--background --factory-startup --python-exit-code 1), bpy.data vs bpy.ops, Cycles Metal, glTF/USD export, shortcuts, and Kurbel dual-mode tools.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Features",
                body: #"""
                Inspected on this Mac: **Blender 5.3.1** (`/Applications/Blender.app`, bundle ID `org.blenderfoundation.blender`, bundled Python 3.13 at `Contents/Resources/5.3/python/bin/python3.13`).

                Core Blender architecture:
                - **Data-blocks (`bpy.data`)**: scenes, collections, objects, meshes, materials, node groups, cameras, lights, and worlds live in `bpy.data` and can be inspected/edited directly without UI context.
                - **UI Operators (`bpy.ops`)**: mirror UI actions and often require an active viewport or selection context (avoid in headless scripts unless wrapped with `bpy.context.temp_override`).
                - **Render Engines**: **Cycles** (path tracing; Apple silicon Metal GPU via `compute_device_type = 'METAL'`) and **EEVEE** (real-time rasterization).
                - **Subsystems**: Modifiers, Shader Nodes, Geometry Nodes, Grease Pencil, Compositor, and Video Sequencer (VSE).

                Blender 5.x official features:
                - **Color Management, AgX & ACES**: native **ACES 1.3 & ACES 2.0** view transforms and scene-referred spaces, upgraded **AgX** HDR handling, **Rec.2100 PQ/HLG** display output, **Display-P3** and **Rec.2020** export, and the Compositor *Convert to Display* node.
                - **Geometry Nodes**: **Bundles** (struct-like sockets) and **Closures** (function/node-injection sockets), Volume Grid & **SDF** nodes, Geometry-Nodes-based **Array** modifier, and faster instancing.
                - **Grease Pencil**: native stroke **Motion Blur** and improved sharp/flat corner and cyclic cap handling.
                - **Compositor & VSE**: apply Compositor effects directly as **VSE strip modifiers**, streamlined Compositor (no persistent "Use Nodes" checkbox, new Asset Shelf), updated VSE Properties panel, and HDR scopes.

                Interchange formats: `.blend`, **glTF 2.0** (`.glb`/`.gltf`), **USD/USDZ** (`.usd`/`.usdc`/`.usda`/`.usdz`), `.fbx`, `.obj`, `.stl`, `.abc`, OpenEXR, PNG, MP4.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Optional Live Add-on",
                body: #"""
                Blender is registered in `CreatorApp` and Kurbel ships 7 live `blender_*` tools (headless Mode A by default, optional live add-on Mode B over a private `0600` Unix domain socket at `~/Library/Caches/Kurbel/blender.sock`):

                - `blender_status()` — reports installed state, version, running state, `live_addon_connected`, and `socket_path`.
                - `blender_inspect(path?, object?)` — inspects a `.blend` file via a temporary APFS clone (`COPYFILE_CLONE`) or the live session when `path` is omitted; pass `object` to inspect one object in detail.
                - `blender_reference(topic)` — queries writable RNA properties and supported typed operations (`steps`, `objects`, `materials`, `lights`, `cameras`, `render`).
                - `blender_edit(steps, path?, output?, live?, user_document?)` — runs an ordered batch of typed steps (`add`, `set`, `delete`, `material`, `camera`, `light`). Headless mode requires a new `.blend` `output` (never overwrites). Set `live: true` to edit the connected live session (requires `user_document: true` for every live scene, including unsaved work. Omit path and output for live edits).
                - `blender_export(output, path?)` — exports a `.blend` file (via APFS clone) or live session to a new `.glb`, `.gltf`, `.usdz`, `.usd`, `.fbx`, `.obj`, or `.stl`.
                - `blender_render(path, output, engine?, samples?, width?, height?, frame?)` — renders a still frame headlessly to a new `.png` or `.jpg` through a single-render `flock` queue (`~/Library/Caches/Kurbel/active-blender-render`).
                - `blender_preview(path?, size?, samples?)` — renders a fast bounded JPEG preview (`size` default `768`, `samples` default `16`) so you can inspect the 3D scene visually.

                For tasks beyond the typed runner, Blender's headless CLI can also be invoked directly:
                `/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python-exit-code 1 [scene.blend] --python <script.py> -- <args>`
                (no `exec`/`eval` is ever exposed inside Kurbel's own runner).
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### 1. Headless Rendering & Metal GPU Setup (Apple Silicon)
                Because `--factory-startup` skips user preferences, configure Cycles + Metal explicitly inside your runner script before rendering:
                ```python
                import bpy

                scene = bpy.context.scene
                scene.render.engine = 'CYCLES'
                prefs = bpy.context.preferences.addons['cycles'].preferences
                prefs.compute_device_type = 'METAL'
                prefs.get_devices()
                for device in prefs.devices:
                    if device.type == 'METAL':
                        device.use = True

                scene.render.image_settings.file_format = 'PNG'
                scene.render.film_transparent = True  # alpha overlay for video/compositing
                scene.render.resolution_x = 1920
                scene.render.resolution_y = 1080
                scene.render.filepath = '/path/to/new-render-v1.png'
                bpy.ops.render.render(write_still=True)
                ```
                Or render existing scenes via CLI flags (put `.blend` and `--python` **before** `-f` / `-a`):
                `Blender --background --factory-startup --python-exit-code 1 scene.blend --python setup_metal.py -o //renders/frame_ -f 1`
                (use `-s <start> -e <end> -a` for animations).

                ### 2. Safe `bpy` Scene Authoring & glTF / USD Export
                - Create and link objects through `bpy.data` rather than `bpy.ops`:
                  ```python
                  mesh = bpy.data.meshes.new("WidgetMesh")
                  obj = bpy.data.objects.new("Widget", mesh)
                  bpy.context.scene.collection.objects.link(obj)
                  ```
                - When an operator is unavoidable, scope its context with `with bpy.context.temp_override(...):`.
                - Export `.glb` (glTF 2.0):
                  `bpy.ops.export_scene.gltf(filepath='/path/model-v1.glb', export_format='GLB', export_apply=True)`
                - Export `.usdc` / `.usdz` (USD):
                  `bpy.ops.wm.usd_export(filepath='/path/scene-v1.usdc', export_materials=True, use_instancing=True)`

                ### 3. 3D -> Apple Creator Studio / Affinity Pipeline
                1. Render transparent PNG/OpenEXR stills or movies from Blender (`film_transparent = True`).
                2. Visually inspect movies with `preview_frames` (or view rendered stills).
                3. Assemble into Final Cut Pro via `fcp_build_timeline`, bring into Motion or Pixelmator Pro (`.motn` / `.png`), or composite inside Affinity — or export `.usdz` for 3D motion graphics.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Official Blender macOS keymap (`Cmd` replaces `Ctrl`, `Option` replaces `Alt`):

                Transforms & editing:
                - `G` — Grab / Move (`X`, `Y`, `Z` locks global axis; `Shift+X/Y/Z` locks plane)
                - `R` — Rotate (same axis/plane modifiers)
                - `S` — Scale (same axis/plane modifiers)
                - `Tab` — Toggle Object Mode / Edit Mode
                - `Shift+A` — Add menu
                - `X` or `Fn+Delete` — Delete
                - `Cmd+Z` / `Shift+Cmd+Z` — Undo / Redo

                Interface & viewport navigation:
                - `N` — Toggle Sidebar; `T` — Toggle Toolbar
                - `Z` — Shading pie menu; `` ` `` (Backtick) — View pie menu
                - `Fn+F3` — Search menu
                - Middle Mouse Button (MMB) + drag — Orbit (`Option+Drag` with 3-button mouse emulation)
                - `Shift+MMB` (or `Shift+Option+Drag`) — Pan
                - Scroll wheel or `Cmd+Option+Drag` — Zoom
                - `Numpad 1` / `3` / `7` — Front / Right / Top (`Cmd` for Back / Left / Bottom)
                - `Numpad 5` — Toggle Perspective / Orthographic
                - `Numpad 0` — Active Camera view; `Numpad .` — Frame Selected

                Rendering & files:
                - `F12` — Render active still image
                - `Cmd+F12` (or `Ctrl+F12`) — Render animation
                - `F11` — Show/toggle Render window
                - `Cmd+S` — Save; `Cmd+,` — Preferences
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **No AppleScript (`.sdef`) dictionary**: Blender cannot be automated via Apple Events.
                - **`bpy.ops` context failures in `--background`**: UI operators often fail with `poll() failed` when no viewport exists. Use `bpy.data.*` directly or wrap operators in `bpy.context.temp_override(...)`.
                - **Always pass `--python-exit-code 1`**: without it, Blender returns exit status `0` even when Python raises an unhandled exception.
                - **CLI argument order matters**: flags execute left-to-right. Place `.blend` and `--python` before `-f` / `-a`, and pass custom script arguments **after** `--`.
                - **`--factory-startup` skips GPU settings**: explicitly enable Cycles `METAL` devices in Python after startup.
                - **Community TCP bridge security & safety risks**: stock `ahujasid/mcp-for-blender` listens on unauthenticated TCP `127.0.0.1:9876` and exposes arbitrary `execute_blender_code` without document-ownership or non-overwrite guards. Never overwrite existing `.blend` or export files; work on copies and save versioned outputs.
                - **Single heavy render at a time**: avoid running concurrent Cycles GPU renders on the same Mac.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Blender Documentation References",
                body: #"""
                - Blender Manual: https://docs.blender.org/manual/en/latest/
                - Command Line Arguments: https://docs.blender.org/manual/en/latest/advanced/command_line/arguments.html
                - Command Line Rendering: https://docs.blender.org/manual/en/latest/advanced/command_line/render.html
                - Blender Python API Reference: https://docs.blender.org/api/current/
                - Local repo study (Blender 5.3.1 inspection & dual-mode design): `docs/blender-affinity-research.md`
                """#
            ),
        ]
    )
}
