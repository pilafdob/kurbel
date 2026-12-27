extension AppGuides {
    static let workflows = AppGuide(
        id: "workflows",
        uri: "kurbel://guides/workflows",
        app: nil,
        title: "Creator Studio Workflows & Control",
        aliases: ["workflow", "creator-studio", "creator studio", "screen-control", "screen control", "overview"],
        summary: "Cross-app Apple Creator Studio ecosystem, Kurbel's 3-layer execution model, multi-app pipelines, and screen control rules.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Apple Creator Studio (2026) bundles Apple's video, motion graphics, encoding, image, music, and visual productivity apps. Kurbel covers 8 Apple apps on macOS, plus guides for two companion creative apps inspected on this Mac:
                - Video & motion: Final Cut Pro (v13), Motion (v7), Compressor (v6)
                - Creative imaging: Pixelmator Pro
                - Music & audio: Logic Pro
                - Visual productivity: Keynote, Pages, Numbers
                - Companion apps (live Kurbel tools included): **Blender (5.3.1)** and **Affinity (3.3.1)** — see `app_guide("blender")` and `app_guide("affinity")`.
                - Developer IDE guide: **Xcode (27.3)** — see `app_guide("xcode")` (uses `xcodebuild`, `simctl`, SwiftPM, and `xcrun mcpbridge`).

                Note: Apple Creator Studio also includes MainStage (live performance) and Freeform (collaborative canvas), which Kurbel does not currently wrap.

                Shared 2026 Creator Studio themes across these apps:
                - Content Hub curated media, templates, and stock video (watermark removal tied to an active subscription).
                - Round-tripping between Final Cut Pro, Motion, Compressor, and Pixelmator Pro.
                - Built-in Model Context Protocol (MCP) servers in Keynote, Pages, and Numbers on macOS 27+ for editing open documents.
                - Apple Intelligence features on supported Apple silicon Macs (Visual Search, Transcript Search, Montage Maker, Beat Detection in Final Cut Pro; Generate Fill / Generate Image in Pixelmator Pro; Synth Player and Chord ID in Logic Pro; context-aware assistants in Keynote, Pages, Numbers).
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Always choose the lowest layer that can do the job:

                1. Layer 1 — Kurbel background tools (default, exact, no screen control permission needed):
                   - Shared: `status`, `app_guide`, `media_probe`, `preview_frames`, `iwork_servers`
                   - Final Cut Pro: `fcp_build_timeline`, `fcp_validate`, `fcp_import`, `fcp_library_inspect`, `fcp_library_export`
                   - Motion: `motion_templates`, `motion_inspect`, `motion_edit`
                   - Compressor: `render`, `render_status`
                   - Pixelmator Pro: `pixelmator_open`, `pixelmator_inspect`, `pixelmator_edit`, `pixelmator_reference`, `pixelmator_preview`, `pixelmator_export`, `pixelmator_close`
                   - Logic Pro: `logic_write_midi`, `logic_render_midi`, `logic_inspect`, `logic_open`, `logic_mixer`
                   - Blender: `blender_status`, `blender_inspect`, `blender_reference`, `blender_edit`, `blender_export`, `blender_render`, `blender_preview`
                   - Affinity: `affinity_servers`, `affinity_open_copy`
                   - iWork exports: `keynote_export`, `pages_export`, `numbers_export`

                2. Layer 2 — Vendor built-in MCP servers:
                   - **Keynote, Pages, Numbers (macOS 27+)**: call `iwork_servers` to check whether they are running and listening at `http://127.0.0.1:<port>/mcp`. Use Apple's built-in MCP servers to read and edit open `.key`, `.pages`, and `.numbers` documents; use Kurbel's `*_export` tools to convert files on disk.
                   - **Affinity (3.1+ / 3.3.1)**: call `affinity_servers` to check whether Affinity's built-in MCP server (`liblibmcp.dylib`, default `http://127.0.0.1:6767/sse`) is listening after enabling **Affinity > Settings > Model Context Protocol** + restart. Use `affinity_open_copy` before editing so originals stay untouched.
                   - **Xcode (27.x)**: connect `xcrun mcpbridge` when working inside an open Xcode workspace (see `app_guide("xcode")`).

                3. Layer 3 — App windows (only when Layer 1 and Layer 2 cannot do the job):
                   - **Your own computer use first**, if you have one: call `turn_take`, act, then `turn_release`. This needs nothing extra from the user in Kurbel.
                   - **Kurbel's own screen control** works through menus, buttons, lists and text fields, tested in Final Cut Pro. Simulated clicks, keys and drags are ignored there. Check every effect.
                   - If you use it, request access with `screen_control_start(apps, reason)` for only the specific app(s) needed (none are enabled by default).
                   - Tools once approved: `screen_apps`, `screen_look`, `screen_find`, `screen_wait`, `screen_menus`, `screen_click`, `screen_drag`, `screen_scroll`, `screen_type`, `screen_key`, `screen_menu`, `screen_arrange`, `screen_batch`, and `screen_control_stop`.
                   - Multi-agent turn coordination (always available, no permission required): `turn_take`, `turn_extend`, `turn_release`, `turn_list`. Call `turn_take` before acting in an app window with your own computer use or long sequences, and `turn_release` as soon as you finish.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Graphic / Lower-Third Video Pipeline (Pixelmator Pro -> Motion -> Compressor -> Final Cut Pro)
                1. Design layered artwork in Pixelmator Pro: `pixelmator_open` -> `pixelmator_edit` -> `pixelmator_preview` (verify layout visually) -> `pixelmator_export` to `.motn` (preserves layers for Motion) or `.png` (flat overlay with alpha). Call `pixelmator_close` when done.
                2. If starting from or adjusting a Motion template/project: `motion_templates` -> `motion_inspect` -> `motion_edit` to a new `.motn` file.
                3. Render a short draft first: `render` with `from: 0, to: 3` to `~/Movies/...`, then call `preview_frames` to inspect. Fix issues and render the full clip to a new filename. Use `preset: "prores4444"` when you need transparency over video.
                4. Probe all assets with `media_probe`, then assemble the timeline with `fcp_build_timeline` into a new `.fcpxml` and `.fcpbundle` library for the user to open and share.

                ### Animated Slide Overlay Pipeline (Keynote -> Final Cut Pro)
                1. Confirm Keynote slide backgrounds are set to **No Fill** (including the slide layout) for transparency.
                2. Use Magic Move or Build In/Out animations in Keynote (via Apple's Keynote MCP server or the user).
                3. For a transparent movie the user exports ProRes 4444 with **File > Export To > Movie** in Keynote; `keynote_export` writes H.264 without transparency. Or export `format: "png"` with `all_stages: true` into an extensionless new folder.
                4. Check frames with `preview_frames`, then place into a Final Cut Pro timeline via `fcp_build_timeline`.

                ### Music & Video Assembly Pipeline (Logic Pro -> Final Cut Pro)
                1. Compose backing music or cues with `logic_write_midi` (remember: middle C is `C3` / MIDI 60 in Logic Pro).
                2. For a fast scratch track without opening Logic Pro, run `logic_render_midi` to `.wav` or `.aiff`.
                3. For studio-quality instruments, Session Players, Stem Splitter, or Mastering Assistant, pass `open: true` or call `logic_open`, and optionally adjust faders/transport with `logic_mixer` if the user set up Mackie Control (`Kurbel Control`).
                4. Place the audio file into `fcp_build_timeline` under `audio` (music under speech is commonly around `volume_db: -18`).

                ### 3D / Vector -> Video Pipeline (Blender / Affinity -> Creator Studio)
                1. Render 3D assets with alpha from Blender (`CYCLES` + `METAL`, `film_transparent = True`, PNG/OpenEXR/movie) or export crisp vector/layout slices from Affinity (PNG/SVG/PSD/PDF/OpenEXR via Export Persona or `JSLib`).
                2. Visually check renders with `preview_frames` (or bring stills into Pixelmator Pro for `detect_face` framing, `detect_qr_code` verification, or `.motn` export).
                3. Assemble into Final Cut Pro via `fcp_build_timeline`, or bring `.usdz` / `.motn` layers into Motion.

                ### Visual Verification Loop
                - After every `render`: call `preview_frames`.
                - After every `pixelmator_edit`: call `pixelmator_preview`.
                - After any `screen_*` change: inspect with `screen_look` (or check the returned change report). Never assume an edit looks right without looking at it.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Screen Control discipline (when Layer 3 is approved):
                - Start with `screen_apps` to get window IDs, then `screen_look(window)` before any click, drag, or type.
                - Prefer element `ref`s (e.g. `e12`) from `screen_look` or `screen_find` over raw `[x, y]` pixel coordinates. Coordinates are pixels in the latest image from `screen_look` and go stale if the window resizes or changes.
                - Use `screen_menus` and `screen_menu(app, path)` for menu bar commands (e.g. `["Edit", "Undo"]`) instead of clicking through menus.
                - Use `screen_batch` to run up to 20 steps atomically so no other agent interferes mid-sequence.
                - On macOS 27.3+, macOS offers per-app "Choose Apps" permissions with **Ask First** (default) or **Always**. For apps set to Ask First, synthetic input can be dropped silently until the user responds — always verify the visible effect rather than trusting a returned call.
                - Call `screen_control_stop` as soon as you no longer need window control.
                - Call `turn_take` before using external computer-use tools in any app window so multiple agents do not collide.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Existing files are never overwritten**: choose a new versioned filename (e.g. `intro-v2.motn`, `cut-v2.fcpxml`) for every iteration.
                - **Check `status` first** whenever an app or tool fails; it reports installed versions, running state, log location (`~/Library/Logs/Kurbel/bridge.log`), and feature availability.
                - **Protect user work**: confirm with the user before calling `fcp_import` with `existing_library`, before setting `user_document: true` in `pixelmator_edit` / `pixelmator_close`, or before calling `logic_mixer` actions (especially `record`).
                - **Stop All**: if the user pressed Stop All in Kurbel, all tools refuse calls until the user resumes. Do not retry; ask the user.
                - **Screen Control restrictions**: `screen_key` and `screen_menu` refuse to quit apps; `screen_type` refuses password fields; Kurbel never requests macOS's "System & App Protection Override".
                - **App-specific blockers**: Compressor CLI fails while Compressor.app is open and writes only to `~/Movies` or `~/Desktop`; Final Cut Pro timelines cannot be rendered by Compressor CLI; `fcp_import` into an existing library fails while Final Cut Pro is open.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Apple Creator Studio newsroom (Oct 2026): https://www.apple.com/newsroom/2026/10/apple-creator-studio-adds-powerful-new-ai-features-and-even-more-creative-tools/
                - Apple Support Hub (User Guides): https://support.apple.com/
                - macOS 27.3 release notes (per-app permissions): https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes
                - Blender Manual: https://docs.blender.org/manual/en/latest/
                - Affinity Help Center: https://www.affinity.studio/
                - Local repo references: `docs/research.md` (tested Apple app behavior & traps), `docs/permissions.md` (3-layer permission rules), `docs/ai-features-report.md` (Pixelmator ML/detection steps), and `docs/blender-affinity-research.md` (Blender & Affinity integration study).
                """#
            ),
        ]
    )
}
