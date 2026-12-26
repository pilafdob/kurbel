extension AppGuides {
    static let motion = AppGuide(
        id: "motion",
        uri: "kurbel://guides/motion",
        app: .motion,
        title: "Motion",
        aliases: ["apple motion", "motn", "moti", "moef", "motr", "ozml"],
        summary: "Template-driven motion graphics (.motn/.moti/.moef/.motr), OZML editing rules, behaviors, rigs, 3D cameras, particles, and Compressor render loop.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Apple Motion (v7, Creator Studio) is a real-time motion graphics, VFX, and Final Cut Pro template authoring app. Documents are XML files in Apple's **OZML** format:
                - `.motn` — Motion project or Final Cut Pro Generator (the only Motion format Compressor can render directly).
                - `.moti` — Final Cut Pro Title template (must be saved as `.motn` to render with Compressor).
                - `.moef` — Final Cut Pro Effect template.
                - `.motr` — Final Cut Pro Transition template.

                Core concepts from Apple's Motion User Guide:
                - **Layers List & Groups**: objects stack top-to-bottom. **2D Groups** composite flat; **3D Groups** enable Z-axis positioning, rotation, and layer intersection.
                - **3D Cameras & Camera Behaviors**: adding a Camera turns the scene into 3D space (with Active Camera and orthogonal Top/Left/Right views). Procedural Camera Behaviors (*Dolly*, *Focus*, *Framing*, *Sweep*) animate perspective without manual keyframing.
                - **Behaviors vs Keyframes**: Behaviors drive procedural animation (parameter modulation, simulation, text sequences). Keyframes and the Keyframe Editor give explicit per-frame timing and interpolation curves.
                - **Replicators**: repeat a source layer across Line, Circle, Burst, Grid, or Box patterns; enabling **3D** lets simulation behaviors (*Attracted To*, *Vortex*) drive elements in depth.
                - **Particle Emitters**: combine an Emitter (birth rate, emission shape, speed, angle) with Emitter Cells (source graphics) and life behaviors (*Scale Over Life*, *Spin Over Life*).
                - **Rigs & Published Parameters**: Rigs bundle multiple parameters behind a single Slider, Pop-up Menu, or Checkbox widget; publishing parameters exposes them inside Final Cut Pro's Inspector.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Motion has NO scripting dictionary. Kurbel reads and edits existing OZML values safely without inventing structure:

                - `motion_templates(query?, limit?)` — searches shipped Motion templates, Final Cut Pro's `METemplates`, and the user's `~/Movies/Motion Templates.localized`. `limit` defaults to `40`. Example queries: `"lower third"`, `"titles"`, `"generator"`.
                - `motion_inspect(path, object?, filter?)` —
                  - Without `object`: returns `ozml_version`, `scene` (`width`, `height`, `duration`, `frameRate`), and a tree of `objects` with `id`, `name`, `kind`, `text` (when present), and `children`.
                  - With `object` (an object `id` from the outline): returns up to 300 parameters (`path`, `value`, and `animated: true` when keyframed). Use `filter` (e.g. `"Position"`, `"Color"`, `"Font"`, `"Scale"`) to narrow results.
                - `motion_edit(path, output, edits)` — applies an ordered list of edits and writes a **new** file (never modifies the source). Saving a `.moti`/`.moef`/`.motr` template as `.motn` makes it renderable by Compressor. Each edit requires `object` (id) plus one of:
                  - `text`: new string (automatically handles both older per-character `<object>` lists and newer `<parameter name="Text">` nodes, stretching the dominant `styleRun`).
                  - `parameter` + `value`: new number for a parameter path from `motion_inspect`. This ends any animation on it.
                  - `parameter` + `keyframes`: animates it, as a list of `{at, value}` in project seconds. Rotation is in radians.
                  - `start` / `end`: when the object appears and disappears. `duplicate` / `remove`: copy or delete the object.
                  - `media`: an image or movie for a drop zone. `published` and `publish`: set or offer parameters that Final Cut Pro shows.
                  - `install` instead of `output`: makes the template available in Final Cut Pro and returns its uid.
                  - `parameter` + `color`: hex color `#RRGGBB`. Pass the parent color parameter path **without** `/Red`, e.g. `"Face/Color"`.
                - Rendering loop: pair with `render`, `render_status`, and `preview_frames` (see the Compressor guide).
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Customize & Render a Shipped Template
                1. Find a starting point: `motion_templates(query: "lower third")`.
                2. Inspect structure: `motion_inspect(path: "<template>")` to get scene settings (`width`, `height`, `duration`, `frameRate`) and text/shape object IDs.
                3. Inspect tunable parameters on the target object: `motion_inspect(path: "<template>", object: "<id>", filter: "Color")` or `"Position"`.
                4. Save edits to a **new `.motn` file**: `motion_edit(path: "<template>", output: "/path/to/my-title-v1.motn", edits: [...])`.
                5. Render a short draft into `~/Movies` or `~/Desktop`: `render(path: "/path/to/my-title-v1.motn", output: "~/Movies/my-title-v1-draft.mov", from: 0, to: 3)`.
                6. Inspect visually with `preview_frames(path: "~/Movies/my-title-v1-draft.mov")`. Check clipping, contrast, alignment, and font sizing.
                7. If adjustments are needed, edit into a **new** filename (`my-title-v2.motn`), re-render, and preview again.
                8. Render the full duration when satisfied (use `preset: "prores4444"` if you need alpha transparency for Final Cut Pro).

                ### Pixelmator Pro -> Motion Pipeline
                1. Build layered vector/text/image artwork in Pixelmator Pro and export as `.motn` via `pixelmator_export`.
                2. Inspect/tweak values with `motion_inspect` / `motion_edit`, or let the user open the `.motn` in Motion to add Behaviors, 3D Cameras, Replicators, or Rigs and publish parameters to Final Cut Pro.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Motion keyboard shortcuts:
                - `Space` — Play or pause project
                - `A` — Toggle animation recording (keyframing)
                - `Home` / `End` — Jump to start / end of project
                - `Shift+Z` — Zoom canvas to fit
                - `Cmd+=` / `Cmd+-` — Zoom in / zoom out
                - `Cmd+;` — Show/hide guides
                - `Cmd+'` — Show/hide grid
                - `Cmd+N` / `Cmd+O` / `Cmd+S` — New / Open / Save project
                - `Cmd+I` — Import media file
                - `Cmd+E` — Export movie
                - `Cmd+D` — Duplicate selected object
                - `Cmd+Z` / `Shift+Cmd+Z` — Undo / Redo
                - `Cmd+A` / `Shift+Cmd+A` — Select All / Deselect All
                - Command Editor — customize all keyboard shortcuts inside Motion.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Cannot create projects or layers from scratch**: OZML is mostly undocumented beyond Apple's 2010 guide, so Kurbel only edits existing values and never invents XML structure. Always start from a template or a `.motn` exported by Pixelmator Pro.
                - **No AppleScript dictionary**: Motion cannot be automated via AppleScript.
                - **Templates do not render directly**: `.moti`, `.moef`, and `.motr` files are rejected by Compressor. Save them to a `.motn` extension via `motion_edit` first.
                - **Animated parameters**: `animated: true` in `motion_inspect` means it has keyframes. `value` replaces the animation with one number, so use `keyframes` to keep it moving. Curved interpolation can't be written yet.
                - **Ambiguous IDs/paths are refused**: if multiple objects share an id or a parameter path matches multiple nodes, `motion_edit` refuses the edit rather than guessing.
                - **Dual text storage**: old Motion documents store per-character `<object>` nodes with kerning alongside `<text>`, while newer ones keep `<text>` inside `<parameter name="Text">`. `motion_edit` handles both automatically.
                - **Font & clipping checks**: long replacement strings often overflow or wrap unexpectedly in template layouts — always render a short draft and inspect with `preview_frames`.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Motion User Guide for Mac: https://support.apple.com/guide/motion/
                - Intro to Final Cut Pro templates: https://support.apple.com/guide/motion/intro-to-final-cut-pro-templates-ver369cb801/mac
                - Create a title template: https://support.apple.com/guide/motion/create-a-title-template-ver23214742/mac
                - Intro to rigging: https://support.apple.com/guide/motion/intro-to-rigging-verb838936f/mac
                - Publish controls to Final Cut Pro: https://support.apple.com/guide/motion/publish-controls-to-final-cut-pro-ver42bfcf6b/mac
                - General keyboard shortcuts: https://support.apple.com/guide/motion/general-keyboard-shortcuts-ver101a083f/mac
                - Legacy Motion XML (OZML) Guide (2010): https://developer.apple.com/library/mac/documentation/AppleApplications/Conceptual/motion_XML_guide/Overview/Overview.html
                """#
            ),
        ]
    )
}
