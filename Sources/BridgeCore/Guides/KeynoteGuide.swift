extension AppGuides {
    static let keynote = AppGuide(
        id: "keynote",
        uri: "kurbel://guides/keynote",
        app: .keynote,
        title: "Keynote",
        aliases: ["key", "slides", "presentation", "pptx"],
        summary: "Themes, Magic Move, builds, transparent ProRes 4444 video export (No Fill), .keyx format, Apple's built-in MCP server, and keynote_export.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Apple Keynote (Creator Studio) is a presentation and slide-animation app that also doubles as a fast motion-graphics tool for video:
                - **Themes & Slide Layouts**: consistent typography, placeholders, and backgrounds defined by master slide layouts.
                - **Objects**: text boxes, shapes, images, galleries, charts, tables, and live video.
                - **Magic Move**: automatically animates position, scale, rotation, and opacity of matching objects between consecutive slides.
                - **Builds & Transitions**: **Build In**, **Action**, and **Build Out** animate individual objects; **Slide Transitions** animate between whole slides.
                - **Transparent Video Overlays**: setting a slide background to **No Fill** (on the slide and its layout) and exporting as **Apple ProRes 4444** produces a movie with an alpha channel that drops straight onto Final Cut Pro.
                - **2026 Creator Studio features**:
                  - **Keynote Interchange Format (`.keyx`)**: open JSON-based bundle format introduced for external developer/agent workflows.
                  - **Content Hub & Intelligent Assistant (beta)**: curated templates, motion backgrounds, outline/slide drafting, and presenter notes on supported Apple silicon Macs running macOS 27+.
                  - **Built-in MCP server (macOS 27+)**: lets external AI assistants read and edit open Keynote documents directly after user approval.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Use Apple's built-in MCP server for editing open decks, and Kurbel's `keynote_export` for converting files on disk:

                - `iwork_servers()` — reports whether Keynote is installed, running, and listening for MCP (`http://127.0.0.1:<port>/mcp`), and returns the exact `claude mcp add --transport http keynote <URL>` command.
                - `keynote_export(path?, format?, output, options?, wait_seconds?)` — exports a temporary copy of a `.key`, `.pptx`, or `.ppt` file in the background (never modifies or upgrades the original).
                  - `format`: `png`, `jpg`, `tiff` (writes one image per slide into a **new folder** — `output` must have NO extension!), `mov`, `m4v`, `pdf`, `pptx`.
                  - `options`:
                    - `movie_format`: `format1080p` or `format2160p`.
                    - `movie_codec`: `h264`, `HEVC`, `AppleProRes422`, or `AppleProRes4444` (to preserve transparency).
                    - `movie_framerate`: `FPS30` or `FPS60`.
                    - `all_stages`: `true` to export one image per build stage.
                    - `skipped_slides`: include skipped slides.
                  - Long exports keep running after `wait_seconds` (default `45`, max `50`); call `keynote_export(output: ...)` again with only `output` to poll status.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Edit an Open Presentation (via Apple's Built-in MCP)
                1. Call `iwork_servers()` to check whether Keynote's MCP server is already running.
                2. If not enabled, ask the user to open Keynote with a document, enable **Keynote > Settings > General > Allow external assistants to connect**, click **Copy URL**, and add it to their agent (e.g. `claude mcp add --transport http keynote <URL>`). Approve with Touch ID/password on first connection.
                3. Use Apple's Keynote MCP tools to edit slides, text, shapes, and speaker notes directly.

                ### Export Slide Stills for Video or Web
                - Call `keynote_export(path: "/path/deck.key", format: "png", output: "/path/deck-slides-v1", options: {"all_stages": true})`. Note that `output` must be a new folder path with NO file extension.

                ### Create a Transparent Animated Overlay for Final Cut Pro
                1. Ensure the slide background (and layout) is set to **No Fill** in the **Format** sidebar.
                2. Add **Magic Move** or **Build In/Out** animations.
                3. Export via `keynote_export(path: "/path/overlay.key", format: "mov", output: "/path/overlay-v1.mov", options: {"movie_format": "format1080p", "movie_codec": "AppleProRes4444", "movie_framerate": "FPS30"})` — or in the UI: **File > Export To > Movie…** -> Resolution: **Custom…** -> Compression Type: **Apple ProRes 4444** -> check **Export with transparent background**.
                4. Verify frames with `preview_frames`, then place into Final Cut Pro via `fcp_build_timeline`.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Keynote keyboard shortcuts:
                - `Option+Cmd+A` — Open/toggle Animate sidebar (Build In/Action/Build Out/Transition)
                - `Option+Return` — Play slideshow from current slide
                - `Option+Cmd+I` — Show/Hide Format inspector
                - `Option+Cmd+G` — Group selected objects
                - `Option+Shift+Cmd+G` — Ungroup objects
                - `Option+Shift+Cmd+B` — Send object backward
                - `Option+Shift+Cmd+F` — Bring object forward
                - `Cmd+D` — Duplicate selected object

                Key UI paths:
                - **Format > Background > No Fill** — clear slide background for transparency.
                - **Animate > Add an Effect > Magic Move** — interpolate objects across consecutive slides.
                - **File > Export To > Movie…** — choose **Custom…** -> **Apple ProRes 4444** -> **Export with transparent background**.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Slide image exports require an extensionless folder**: `output` for `png`, `jpg`, and `tiff` must be a new folder path without `.png`/`.jpg`/`.tiff`.
                - **Transparency requires `No Fill`**: exporting `AppleProRes4444` still produces an opaque background unless the slide background (and master layout) is set to **No Fill**.
                - **Password-protected or dialog-blocked files**: `keynote_export` opens a working copy in the background and will time out if Keynote prompts for a password or dialog.
                - **Apple's MCP server requirements**: Keynote must remain open with a document open, requires macOS 27+ and an active Creator Studio subscription, and prompts with Touch ID/password on first connection.
                - **Never overwrite**: always pass a new file or folder path to `keynote_export`.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Keynote User Guide for Mac: https://support.apple.com/guide/keynote/
                - Apple Creator Studio newsroom (Oct 2026): https://www.apple.com/newsroom/2026/10/apple-creator-studio-adds-powerful-new-ai-features-and-even-more-creative-tools/
                """#
            ),
        ]
    )
}
