extension AppGuides {
    static let compressor = AppGuide(
        id: "compressor",
        uri: "kurbel://guides/compressor",
        app: .compressor,
        title: "Compressor",
        aliases: ["apple compressor", "render", "transcode", "prores", "encode"],
        summary: "Background rendering of .motn projects and movie transcoding (H.264 / ProRes family), official preset/watch-folder concepts, and CLI traps.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Apple Compressor (v6, Creator Studio) handles professional encoding, batch transcoding, and delivery packaging:
                - **Jobs & Batches**: each source file in the Current view's Batch pane is a *job*; a session of one or more jobs is a *batch*.
                - **Presets vs Destinations vs Locations**:
                  - *Presets* define codec, frame size, rate, color space, and audio encoding.
                  - *Destinations* bundle a preset with a post-transcode job action (copy/move, run Automator workflow, notify).
                  - *Locations* specify where output files are written.
                - **Apple ProRes Family**:
                  - `ProRes 422 Proxy` — lowest bitrate, offline/draft editing.
                  - `ProRes 422 LT` — lightweight editing format.
                  - `ProRes 422` — standard high-quality editing intermediate.
                  - `ProRes 422 HQ` — high-bitrate mastering intermediate.
                  - `ProRes 4444` — preserves **alpha channel (transparency)** and 4:4:4 chroma; use for Motion overlays and Keynote transparent exports.
                  - `ProRes 4444 XQ` — highest-bitrate HDR mastering.
                - **HDR & Dolby Vision 8.4**: built-in presets such as Apple Devices 4K (HEVC 10-bit, HLG, Dolby Vision 8.4), Dolby Vision metadata options, and IMF / iTunes Store packages.
                - **Spatial & Immersive Formats**: Apple Immersive Video packages for Vision Pro and **APAC** spatial audio encoding (uncompressed WAV/BWF to compressed MP4).
                - **Closed Captions**: embed or overlay `CEA-608`, `iTT`, and `SRT` captions.
                - **Watch Folders & Droplets**: Watch Folders automatically transcode media placed into a designated folder in the background. Droplets bundle a preset or destination into a standalone drag-and-drop mini-app.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                - `render(path, output, preset?, from?, to?, wait_seconds?)` — renders a Motion project (`.motn`) or converts a movie in the background through Compressor's CLI.
                  - `output`: new `.mov` or `.mp4` path **inside `~/Movies` or `~/Desktop`**.
                  - `preset`: `h264` (default), `prores422`, `prores422hq`, `prores4444` (alpha/transparency), `proresproxy`, all in the size, frame rate and sound of the source, or an absolute path to a custom `.setting` / `.compressorsetting` file.
                  - `from` / `to`: optional whole-second in/out points for fast draft renders.
                  - `wait_seconds`: default `45`, max `50`. Returns immediately when finished or reports current state if still running.
                - `render_status(output, wait_seconds?)` — checks progress of a render (`Not found`, `Queued`, `Rendering`, `Successful`, `Stalled`) and `bytes_written`. `wait_seconds` default `0`, max `50`.
                - `preview_frames(path, times?)` — captures up to 8 JPEG frames (defaults to 4 spread across the movie) so you can inspect the rendered result directly.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Draft-Then-Final Render of a Motion Project
                1. Confirm Compressor.app is closed (`status` reports `running: false` for `compressor`).
                2. Run a short draft first: `render(path: "/path/title.motn", output: "~/Movies/title-draft.mov", preset: "h264", from: 0, to: 3)`.
                3. If still `Rendering` or `Queued`, poll with `render_status(output: "~/Movies/title-draft.mov", wait_seconds: 30)`.
                4. Inspect the draft with `preview_frames(path: "~/Movies/title-draft.mov")`.
                5. Render the full output to a **new** filename (use `preset: "prores4444"` when compositing over video in Final Cut Pro).

                ### Transcode a Movie to ProRes or H.264
                1. Call `media_probe(path)` to check source resolution, fps, and duration.
                2. Call `render(path: source, output: "~/Movies/converted-v1.mov", preset: "prores422")`.
                3. Verify output with `media_probe` and `preview_frames`.

                ### Advanced Encodes (HDR/Dolby Vision, Captions, Watch Folders)
                When you need custom codecs, Dolby Vision 8.4 metadata, APAC spatial audio, SRT/iTT/CEA-608 captions, or Watch Folders beyond the 5 built-in presets, either pass a custom `.setting` file path to `render(preset:)` or guide the user in Compressor's UI.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Compressor keyboard shortcuts:
                - `Cmd+I` — Add file to current batch
                - `Cmd+B` — Start transcoding the batch
                - `Cmd+1` — Show Current view (Batch pane)
                - `Cmd+2` — Show Active view (progress)
                - `Cmd+3` — Show Completed view
                - `Cmd+4` — Show/Hide Inspector
                - `Cmd+5` — Show/Hide Presets and Locations pane
                - `Space` — Play/Pause media preview
                - `Cmd+Q` — Quit Compressor

                Official CLI binary (wrapped internally by Kurbel):
                `/Applications/Compressor.app/Contents/MacOS/Compressor` with `-jobpath`, `-settingpath`, `-locationpath`, `-batchname`, `-in`, `-out`, `-outputformat json`, `-help`. Do not invoke it directly without Kurbel's holder process (see Pitfalls).
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Output directory sandbox**: Compressor's CLI only writes inside `~/Movies` or `~/Desktop`. Paths under `/tmp` or project folders are refused.
                - **Compressor.app must be closed**: Compressor refuses CLI jobs while the GUI app is open (`"Application and Command line at the same time"`). Ask the user to quit Compressor first.
                - **One render at a time**: submitting a second render while another is `Rendering` or `Queued` makes Compressor fail. Wait via `render_status` first.
                - **No Final Cut Pro timelines**: `.fcpxml`, `.fcpxmld`, and `.fcpbundle` are rejected. Use `fcp_share` instead, which appears after `screen_control_start` for Final Cut Pro.
                - **No raw Motion templates**: `.moti`, `.moef`, and `.motr` must be saved as `.motn` via `motion_edit` first.
                - **No `?`, `#`, or `%` in source paths**: Compressor expects an unencoded `file://` URL and parses `?` as options. Copy the source to a plain path first if needed.
                - **Why Kurbel uses a holder & file-based polling**: Compressor 6.0's background helper quits if no process with Compressor's bundle ID stays alive, and calling Apple's `-monitor` provokes restarts (`"2x job controller down"`). Kurbel keeps a paused anchor process alive and reads progress from `<output>.sb-*` working files.
                - **Stalled renders**: if `render_status` reports `Stalled` (no bytes written for 3 minutes), ask the user to inspect Compressor's Active tab (`Cmd+2`).
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Compressor User Guide for Mac: https://support.apple.com/guide/compressor/welcome/mac
                - Compressor Guide Hub: https://support.apple.com/guide/compressor/
                """#
            ),
        ]
    )
}
