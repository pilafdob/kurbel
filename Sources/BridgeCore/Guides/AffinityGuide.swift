extension AppGuides {
    static let affinity = AppGuide(
        id: "affinity",
        uri: "kurbel://guides/affinity",
        app: .affinity,
        title: "Affinity",
        aliases: ["com.canva.affinity", "affinity 3", "affinity studio", "affinity designer", "affinity photo", "affinity publisher", "af", "afdesign", "canva affinity"],
        summary: "Unified Affinity 3.x (Vector, Pixel, Layout studios), native built-in MCP server (localhost:6767/sse), JSLib JavaScript scripting SDK, Export Persona, and shortcuts.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Features",
                body: #"""
                Inspected on this Mac: **Affinity 3.3.1** (`/Applications/Affinity.app`, bundle ID `com.canva.affinity`, unified Affinity by Canva).

                Unified app & Studios (consolidates legacy V2 Designer, Photo, and Publisher into one app and one `.af` document format):
                - **Vector Studio**: precision curves, Node editing, vector brushes, Shape Builder, and artboards.
                - **Pixel Studio**: non-destructive raster retouching, marquee/selection tools, **Live Filters** (non-destructive blur, distortion, lighting on layers or groups), Adjustment layers, and raster/vector masks.
                - **Layout Studio**: multi-page documents, Master Pages, flowing text frames, Picture Frames, grids, and desktop publishing.
                - **Export Persona**: slice-based batch export across multiple scales, formats, and resolutions.
                - **Canva AI Studio**: integrated generative features (Generative Fill, Expand, background removal) where enabled.

                Native extensibility confirmed inside `/Applications/Affinity.app` 3.3.1:
                - **Built-in local MCP server**: `Contents/Frameworks/liblibmcp.dylib` (default endpoint `http://localhost:6767/sse`).
                - **Built-in JavaScript scripting engine**: `liblibscriptingjs.dylib` + BSD-3-licensed `Contents/Resources/JSLib/` wrapping `affinity:application`, `affinity:ui`, `document.js`, `commands.js`, `nodes.js`, `story.js`, `colours.js`, `fills.js`, `layereffects.js`, `exportconfig.js`, `exportableinterface.js`, `pixelaccessor.js`, `fs.js`, `os.js`, `network.js`, plus the in-app JS script editor (`11 Scripting.afstudio`).

                Document types (`Info.plist`): `.af`, `.affinity`, `.afdesign`, `.aftemplate`, `.afpackage`, `.afmacros`, `.afbrushes`, `.afluts`.
                """#
            ),
            .init(
                id: "tools",
                title: "Built-in MCP Server & Kurbel Discovery Tools",
                body: #"""
                Affinity matches Apple's Keynote, Pages, and Numbers model: **use the vendor's built-in MCP server rather than reimplementing edits through UI clicks**.

                **Primary route — Affinity's built-in MCP server (Affinity 3.1+):**
                - Default endpoint: `http://127.0.0.1:6767/sse` (or `http://localhost:6767/sse` / `[::1]:6767/sse`).
                - One-time user setup:
                  1. Open Affinity (`3.1+`).
                  2. Go to **Affinity > Settings > Model Context Protocol** and enable **Enable MCP server** (configure file, network, and saved-script permission boundaries).
                  3. **Restart Affinity** so the server starts listening.
                  4. Connect your MCP client to the reported URL (e.g. `claude mcp add --transport sse affinity http://127.0.0.1:6767/sse`).

                **Live Kurbel tools (Affinity is registered in `CreatorApp`):**
                - `affinity_servers()` — reports installed state, version, running state, listening port discovered via `lsof` (prefers `6767`), `add_to_claude_code` command, and setup instructions.
                - `affinity_open_copy(path)` — copies `.af`, `.affinity`, `.afdesign`, `.afphoto`, `.afpub`, `.aftemplate`, `.afpackage`, `.svg`, `.pdf`, `.psd`, `.png`, `.jpg`, `.tiff`, `.webp`, or `.exr` into a temporary working folder and opens it in Affinity in the background so the original stays untouched.
                - `ControlKit` (`screen_*`) is strictly an opt-in fallback for UI-only tasks not exposed by Affinity's MCP server.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### 1. Live Editing via Affinity's Built-in MCP Server
                1. Confirm Affinity 3.1+ is open with **Enable MCP server** turned on and restarted.
                2. Connect to `http://localhost:6767/sse`.
                3. Copy source `.af` / `.afdesign` files before editing so the user's originals remain untouched.
                4. Keep edits non-destructive using **Live Filters**, Adjustment layers, Vector Masks, and Master Pages.

                ### 2. Repeatable Automation With `JSLib`
                - Use Affinity's official JavaScript SDK (`affin.co/affinity-sdk`, bundled `Contents/Resources/JSLib/` modules such as `document.js`, `nodes.js`, `commands.js`, `story.js`, `exportconfig.js`) for batch layout generation, JSON-to-table builds, adding guides, and scripted exports.
                - Configure script permissions explicitly in **Affinity > Settings > Scripting**.

                ### 3. Affinity -> Apple Creator Studio / Blender Pipeline
                1. Author crisp vector logos, lower-third cards, textures, or multi-page layouts across Vector, Pixel, and Layout studios.
                2. Export via **Export Persona** (slices) or `exportconfig.js` to PNG (with alpha), SVG, PSD, PDF, or OpenEXR.
                3. Bring outputs into Final Cut Pro (`fcp_build_timeline`), Motion, Pixelmator Pro (`pixelmator_open` -> `.motn`), or Blender shader materials.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Official Affinity macOS shortcuts:
                - `Cmd+/` — Open in-app quick keyboard shortcut modal

                By Studio:
                - **Vector Studio**: `V` Move, `A` Node tool, `P` Pen tool, `S` Shape Builder
                - **Pixel Studio**: `B` Paint Brush, `S` Clone Brush, `M` Marquee Selection
                - **Layout Studio**: `K` Picture Frame tools, `Shift+Cmd+PageDown` Add Page

                Global editing & workspace:
                - Function keys / Studio switcher — jump between Vector, Pixel, and Layout studios within one `.af` file
                - Hold `Space` + drag — Pan canvas
                - `Cmd+G` / `Shift+Cmd+G` — Group / Ungroup layers
                - `Cmd+Z` / `Shift+Cmd+Z` — Undo / Redo
                - `Option+Shift+Cmd+S` — Export dialog

                Key Settings paths:
                - **Affinity > Settings > Model Context Protocol** — enable MCP server & choose permission toggles
                - **Affinity > Settings > Scripting** — file access, network calls, and `eval` safety toggles for JS scripts
                - **Affinity > Settings > Machine Learning Models** — local ML / Canva AI configuration
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **No AppleScript (`.sdef`) dictionary**: Affinity cannot be driven via Apple Events.
                - **No headless CLI export**: `.af` files cannot be exported without launching `Affinity.app`.
                - **Proprietary `.af` binary format**: never patch `.af` bytes directly. Use Affinity's MCP server, `JSLib`, or standard interchange formats (`.svg`, `.pdf`, `.psd`, `.png`, `.exr`).
                - **Restart required after enabling MCP**: toggling **Enable MCP server** takes effect only after restarting Affinity.
                - **Respect user permission toggles**: never auto-enable or bypass Affinity's MCP or Scripting security settings.
                - **Confirm live transport**: verify via `lsof` whether the installed Affinity build binds to `127.0.0.1:6767` / `[::1]:6767` with SSE (`/sse`) or also offers Streamable HTTP (`/mcp`).
                """#
            ),
            .init(
                id: "sources",
                title: "Official Affinity Documentation References",
                body: #"""
                - Affinity Help Center & Studio Guides: https://www.affinity.studio/
                - Affinity Scripting SDK & API Reference: https://affin.co/affinity-sdk
                - Local repo study (Affinity 3.3.1 inspection & MCP discovery design): `docs/blender-affinity-research.md`
                """#
            ),
        ]
    )
}
