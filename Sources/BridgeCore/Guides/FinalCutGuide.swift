extension AppGuides {
    static let finalCut = AppGuide(
        id: "final_cut",
        uri: "kurbel://guides/final-cut-pro",
        app: .finalCut,
        title: "Final Cut Pro",
        aliases: ["fcp", "finalcut", "final-cut", "final-cut-pro", "final cut", "fcpx", "fcpxml"],
        summary: "Magnetic Timeline editing, Roles, FCPXML 1.13-1.15, 2026 Beat Detection/Transcript/Visual Search, and Kurbel's fcptool-backed workflow.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Final Cut Pro (v13, Creator Studio) uses a trackless **Magnetic Timeline**:
                - **Primary Storyline (lane 0)**: main video/audio clips sit sequentially in a `<spine>`. Inserting, trimming, or moving clips ripples neighbors automatically to avoid gaps and collisions.
                - **Connected Clips (non-zero lanes)**: B-roll, titles (positive lanes), sound effects, and music (negative lanes) anchor to a specific clip in the primary storyline so they stay synced when that clip moves.
                - **Position Tool (`P`)**: temporarily overrides magnetic behavior to leave gap clips or place clips freely.
                - **Roles & Subroles**: media is organized by roles (`Video`, `Dialogue`, `Music`, `Effects`) and subroles (e.g. `dialogue.dialogue-1`, `dialogue.dialogue-2`). The Timeline Index displays them as separate **audio lanes**.
                - **Compound Clips**: nested containers combining video and audio clips; in the Audio Inspector, compound clips can generate role components from either subroles or parent roles.
                - **Libraries, Events, Projects**: a `.fcpbundle` library holds events; events hold media clips and project timelines.
                - **FCPXML (1.13–1.15)**: single `.fcpxml` file or `.fcpxmld` bundle (required for newer metadata such as object tracking and Cinematic mode). Kurbel writes FCPXML 1.13 for broad compatibility.

                2026 Creator Studio features:
                - **Beat Detection**: analyzes music clips to build a visual beat grid; with snapping on (`N`), edits, markers, and transitions snap to bars and beats.
                - **Transcript Search**: finds spoken dialogue across clips using keywords or natural language.
                - **Visual Search**: finds objects, actions, and visual moments using natural language in the browser (note: compound clips are not analyzed for Visual Search).
                - **Montage Maker**: automatically cuts selected media highlights to the beat of a chosen music track.
                - **MotionVFX & Content Hub**: built-in titles, transitions, effects, and stock media.
                - **Pixelmator Pro round-tripping**: open timeline still images directly in Pixelmator Pro and see updates back in Final Cut Pro.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Kurbel wraps Final Cut Pro's built-in `fcptool` (`Contents/MacOS/fcptool`) and reads libraries through APFS clones so originals stay untouched.

                - `media_probe(path)` — **call first** on every movie, sound, or image file. Returns `duration`, `is_still`, `width`, `height`, `fps`, `start_timecode_seconds`, `audio_channels`, `audio_rate`.
                - `fcp_build_timeline(name, clips, output, event?, width?, height?, fps?, titles?, audio?, library?)` — writes an FCPXML 1.13 file, validates it with Final Cut Pro, and optionally creates a new `.fcpbundle` library and reads back its events.
                  - Supported `fps`: `23.976`, `24`, `25`, `29.97`, `30` (default), `50`, `59.94`, `60`.
                  - Default size: `1920` × `1080`. Vertical video: `width: 1080, height: 1920`.
                  - `clips`: ordered array of `{path, in?, duration?, volume_db?}` plus the look fields: `fit`, `scale`, `position`, `speed`, `keyframes`, `effects`, fades and more. Still images require `duration`.
                  - `titles`: array of `{text, at, duration, font?, face?, size?, color?, template_uid?}` (`at` and `duration` in timeline seconds; `color` as `#RRGGBB`; default font `Helvetica Neue`, size `96`, color `#FFFFFF`).
                  - `audio`: array of `{path, at?, in?, duration?, volume_db?}` (music under speech is often around `-18` dB; defaults to timeline end).
                  - All times are in seconds and snap to whole frames.
                  - Also takes connected clips, captions, transitions, markers, effects, speed and keyframes; its schema lists the fields.
                - `fcp_timeline_read` — one line per clip with ids, from a library or FCPXML. Read before editing.
                - `fcp_timeline_edit` — trim, move, insert, delete, retime and more, saved as a new project. Use it instead of dragging clips.
                - `preview_frames` on a `.fcpxml` or `.fcpbundle` — draws a draft without the app and lists what the draft leaves out, such as effects and title designs.
                - `fcp_effects` — finds installed effects, transitions, titles and generators, and their parameters.
                - `fcp_validate(path)` — checks a `.fcpxml` or `.fcpxmld` file using Final Cut Pro's own validator.
                - `fcp_import(path, new_library? | existing_library?, conflict?)` — imports FCPXML into a new `.fcpbundle` or (only when Final Cut Pro is closed AND the user confirmed) into an existing `.fcpbundle`. `conflict`: `cancel` (default), `keep-both`, or `replace`. With `open_in_app: true`, Final Cut Pro itself opens the result; use that when the user has it open.
                - Effect parameters use the range that `fcp_effects` shows for a uid. It differs from effect to effect: some sliders go from 0 to 1 there although Final Cut Pro shows 0 to 100, others such as Color Adjustments from -100 to 100.
                - With your own computer use on a background Final Cut Pro window: selecting clips, moving the playhead and opening projects work. **Dragging clips does not**, so use `fcp_timeline_edit`. To export, use `fcp_share`.
                - `fcp_library_inspect(path)` — lists events in a `.fcpbundle` via a temporary APFS clone.
                - `fcp_library_export(path, output)` — exports an entire `.fcpbundle` to a new `.fcpxml` via a temporary APFS clone so you can inspect timelines in detail.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Build a New Timeline From Media Files
                1. Call `media_probe` on every video, still image, and audio file to confirm durations, dimensions, fps, audio presence, and `start_timecode_seconds`.
                2. Call `fcp_build_timeline` with a new `.fcpxml` path AND a new `.fcpbundle` `library` path. Choose matching `width`, `height`, and `fps` (e.g. `1080` × `1920` for vertical Reels/Shorts).
                3. Check the returned timeline summary (and `validation` warnings, if any).
                4. Export with `screen_control_start` (Final Cut Pro) and `fcp_share`, look at the movie with `preview_frames`, and tell the user both paths.

                ### Inspect an Existing User Library
                1. Call `fcp_library_inspect(path)` to list events (safe even if Final Cut Pro is open because it reads an APFS clone).
                2. If you need clip-level detail, call `fcp_library_export(path, output)` to a new `.fcpxml` and read the XML.

                ### Import Prepared FCPXML Into a Library
                1. Always run `fcp_validate(path)` first (or let `fcp_import` validate automatically).
                2. Prefer `new_library`. Only use `existing_library` after confirming with the user AND confirming Final Cut Pro is closed.

                ### Vertical video from landscape clips
                1. Set `width: 1080, height: 1920` and `fit: "fill"` on every clip. A 16:9 clip is then enlarged 3.16 times, so HD footage gets softer; 4K stays sharp.
                2. Choose what is visible with `position: [x, 0]`. Both numbers are percent of the frame **height**. For 16:9 footage x can go from -60 to 60 before a black edge shows; more `scale` gives more room.
                3. Title sizes grow with the frame height: 40 to 70 fits, 96 is too wide for most lines. Titles don't wrap, so break lines yourself.
                4. Read `look_at` in the answer: it names clips that leave black areas and titles that are too wide.

                ### Cutting speech
                1. `media_probe` with `silences: true` lists the pauses. It doesn't know words, so ask the user which sentence to remove if the pauses don't settle it.
                2. Cut inside a pause and leave 0.3 to 0.8 s of it. Give both sides of the cut a `sound_fade_out` and `sound_fade_in` of about 0.1 s.
                3. A mono voice comes out about 3 dB quieter in a stereo project. Compare voice and music with `media_probe`, `loudness`, `from` and `to`; music usually sits 15 to 20 dB below the voice.
                4. If the recording ends on the last word, there is nothing to fade over. Add a quiet stretch from elsewhere in the recording at a lower `speed`, without sound.

                ### Work in drafts
                Change the `.fcpxml` with `fcp_timeline_edit` and look at it with `preview_frames` until it is right. Only then make a library and export: each master takes about 15 MB per second of 1080p. Kurbel deletes nothing, so tell the user which earlier versions can go.

                ### Export the finished movie with `fcp_share`
                1. `screen_control_start` with Final Cut Pro. The user allows it once, and has to have chosen Final Cut Pro in Kurbel's Settings > Apps.
                2. `fcp_share` with `library`, `project` and a new `.mov`. Final Cut Pro comes to the front for a few seconds and writes ProRes 422 with everything in the timeline.
                3. Longer films: follow with `render_status` and the same output. Then `preview_frames`, and `render` with preset `h264` for a small file.
                It adds one entry, "Kurbel Movie", to File > Share. A user can choose it too; those movies go to `~/Movies/Kurbel Exports`.

                ### Share / Export the Finished Movie (in Final Cut Pro UI)
                1. Switch the Viewer pop-up menu from **Proxy** to **Optimized/Original** so exports use full-resolution media.
                2. Choose **File > Share** (or the toolbar Share button) and pick a destination (Master File, Apple Devices, social presets, or role-based stem export).
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Final Cut Pro keyboard shortcuts:
                - `E` — Append clip to end of primary storyline
                - `W` — Insert clip at playhead
                - `D` — Overwrite clip at playhead
                - `Q` — Connect clip above primary storyline
                - `Cmd+B` — Blade (split) clip at playhead
                - `A` — Select tool
                - `B` — Blade tool
                - `T` — Trim tool
                - `R` — Range Selection tool
                - `P` — Position tool (override magnetic snapping)
                - `N` — Toggle Snapping (snaps to clips, markers, and beat grid)
                - `Shift+Z` — Zoom timeline to fit window
                - `Cmd+T` — Add default transition
                - `Cmd+6` — Open Color Inspector (**Window > Go to > Color Inspector**)
                - `Shift+Cmd+2` — Open Timeline Index (**Roles** tab -> **Show Audio Lanes**)
                - `Ctrl+Cmd+4` — Toggle Inspector height
                - `Option+K` — Command Editor (view/customize all shortcuts)
                - `Cmd+Z` / `Shift+Cmd+Z` — Undo / Redo

                Key menu commands:
                - **File > Export XML…** — export selected library, event, or project as `.fcpxml` / `.fcpxmld`.
                - **File > Share** — export master movie, device preset, or separate role stems.
                - **Window > Go to > Color Inspector** — Color Board, Color Wheels, Color Curves, Hue/Saturation Curves, Color Adjustments.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Cannot render timelines via Compressor CLI**: Compressor rejects `.fcpxml`, `.fcpxmld`, and `.fcpbundle`. Use `fcp_share`.
                - **`fcptool` is undocumented by Apple**: macOS/Final Cut Pro updates may change its behavior. It takes ~6–14 seconds per call, requires absolute paths, and fails with "Library permissions error" if two calls touch one library simultaneously (Kurbel serializes calls per library).
                - **Timecode offset**: FCPXML clip `start` values count from the media file's own `startTimecode`, NOT `0s` (for example, camera footage starting at `01:00:00:00` uses `3600s` + offset). `fcp_build_timeline` handles this automatically using `media_probe`.
                - **Strict FCPXML DTD element order**: when generating or modifying raw FCPXML, child elements inside clips (e.g. `param`, `text`, `adjust-transform`, `adjust-volume`, connected clips, markers, filters, metadata) must follow DTD order. Always check with `fcp_validate`.
                - **Proxy trap on export**: exporting while the Viewer is set to Proxy media outputs lower-resolution files. Always switch to **Optimized/Original** before sharing.
                - **AppleScript is read-only**: Final Cut Pro has no write AppleScript API.
                - **Safety**: never call `fcp_import` with `existing_library` while Final Cut Pro is open or without explicit user confirmation.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Final Cut Pro User Guide for Mac: https://support.apple.com/guide/final-cut-pro/
                - FCPXML Reference (Apple Developer): https://developer.apple.com/documentation/professional_video_applications/fcpxml_reference
                - Custom Share Destinations (Apple Developer): https://developer.apple.com/documentation/professional-video-applications/receiving-media-and-data-through-a-custom-share-destination.md
                """#
            ),
        ]
    )
}
