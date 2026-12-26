extension AppGuides {
    static let pixelmator = AppGuide(
        id: "pixelmator",
        uri: "kurbel://guides/pixelmator-pro",
        app: .pixelmator,
        title: "Pixelmator Pro",
        aliases: ["pixelmator-pro", "pixelmator pro", "pxd", "image", "graphics"],
        summary: "Layer-based image/vector/text editing, ML Remove Background/Super Resolution/Denoise, live scripting dictionary via pixelmator_reference, and .motn export.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Pixelmator Pro (Creator Studio) is a non-destructive, layer-based image, vector shape, typography, and motion graphic editor:
                - **Layers Stack**: ordered front-to-back in the Layers sidebar (image, text, vector shape — rectangle, rounded rectangle, ellipse, polygon, star, line — group, color adjustments, and effects layers).
                - **Masks**: non-destructive visibility via **Bitmap Masks** (grayscale pixel painting) and **Vector Masks** (shapes/paths).
                - **Color Adjustments**: RAW processing, exposure, contrast, saturation, curves, LUTs (`custom_lut`), and global **Color Adjustments layers** (`Insert > Color Adjustments`) that affect all layers beneath them.
                - **Layer Styles & Effects**: non-destructive fill, stroke, drop shadow, inner shadow, and GPU-accelerated effects (Gaussian blur, etc.).
                - **ML / AI Enhancements**:
                  - **Remove Background**: automatically isolates the subject (hold `Option` while clicking in the UI to add a mask instead of deleting pixels).
                  - **Super Resolution**: ML upscaling (**Image > Super Resolution**) preserving sharpness and edges.
                  - **Denoise**: removes sensor grain and JPEG artifacts (**Format > Denoise**).
                  - **Match Colors**: matches lighting, tone, and color palette to a reference image.
                  - **Deband**, **ML Enhance**, **Auto White Balance / Light / Color Balance / Hue & Saturation**.
                - **Generative AI (Apple silicon + macOS 26+)**: **Generate Fill** (prompt-driven edits inside a selection) and **Generate Image** (create new graphics from text prompts). These are UI features, not AppleScript commands.
                - **Warp tool**: deform layers with freeform grids, presets, or perspective tweaks.
                - **Rich Export**: `.pxd`, `.psd`, **`.motn` (layered Motion project)**, `.png`, `.jpg`, `.heic`, `.webp`, `.avif`, `.tiff`, `.svg`, `.pdf`, `.exr`, `.gif`, `.mp4`, `.mov`.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Kurbel drives Pixelmator Pro's 3,197-line native AppleScript dictionary in the background. Files opened with `pixelmator_open(path)` are copied to a temporary working copy so the original file never changes.

                - `pixelmator_open(path? | width, height, resolution?)` — open an existing file (`pxd`, `psd`, `svg`, `png`, `jpg`, `heic`, `tiff`, etc.) as a copy, OR create a blank document (`1` to `20000` px, optional PPI `resolution`). Returns `id` and layer outline.
                - `pixelmator_inspect(document?, layer?)` — no args lists open documents (including `opened_by_bridge`); with `document` lists layers front-to-back; with `layer` (id or unique name) returns full properties, `color_adjustments`, `styles`, `text_style`, and `effects`.
                - `pixelmator_reference(topic)` — **call this before guessing property, effect, or command names!** Reads the installed scripting dictionary without launching the app. Topics: `effects`, `adjust`, `style`, `text_style`, `layers`, `steps`.
                - `pixelmator_edit(document, steps, user_document?)` — runs an ordered list of steps in one session. Colors are `#RRGGBB` (or `#RRGGBBAA`); coordinates are pixels from the top-left; new layers go to the front. Use `"as": "alias"` on `add` or `group` to reference that layer in later steps.
                  - Core steps: `add` (`type`, optional `in`, `path` for image, `text`, `properties`, `text_style`, `style`, `adjust`, `effects`, `as`), `set` (`layer`, same style/adjust/effects fields), `move` (`layer`, `above`/`below`/`in`/`to`: `"front"`|`"back"`), `group` (`layers`, optional `as`).
                  - Document/layer commands (`do` + optional `layer` and `options`): `detect_face` (returns face bounds under `found`), `detect_qr_code` (returns bounds and decoded message under `found`), `auto_levels_contrast`, `auto_levels_color`, `auto_curves_contrast`, `auto_curves_color`, `remove_background`, `enhance`, `denoise`, `deband`, `super_resolution`, `match_colors`, `auto_white_balance`, `auto_light`, `auto_color_balance`, `auto_hue_and_saturation`, `crop`, `resize_image`, `resize_canvas`, `trim_canvas`, `reveal_canvas`, `rotate_left`, `rotate_right`, `rotate_180`, `flip_horizontally`, `flip_vertically`, `change_color_profile`, `change_color_depth`, `replace_text`, `select_subject`, `select_color_range`, `draw_selection`, `draw_elliptical_selection`, `invert_selection`, `refine_selection`, `smart_refine_selection`, `deselect`, `fill`, `clear`, `merge_all`, `merge_visible`, `ungroup`, `undo`, `load_selection`, `mask`, `unmask`, `replace_image`, `convert_into_shape`, `convert_into_pixels`, `decontaminate_colors`, `apply_color_adjustments_preset`, `apply_effects_preset`, `duplicate`, `delete`.
                - `pixelmator_preview(document, size?)` — returns a JPEG preview (default `1024` px longest side; transparency renders as a grey checkerboard).
                - `pixelmator_export(document, output, format?, options?)` — writes a new file; extension chooses format (`png, jpg, heic, tiff, webp, gif, svg, pdf, psd, exr, avif, pxd, motn, mp4, mov`). Optional `format` override: `Animated GIF`, `Animated PNG`, `HDR JPEG`, `HDR HEIC`, `HDR PNG`. `options`: `compression_factor` (1–100), `bits_per_channel` (8 or 16), `color_profile`, `frame_rate`.
                - `pixelmator_close(document, user_document?)` — closes without saving. Always export first if you want to keep the work.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Design a Thumbnail, Title Card, or Lower Third From Scratch
                1. Call `pixelmator_reference("text_style")` / `("style")` / `("effects")` if unsure of exact parameter names or ranges.
                2. Call `pixelmator_open(width: 1920, height: 1080)` (or `1280` × `720` for YouTube thumbnails, `1080` × `1920` for vertical).
                3. Apply layout in `pixelmator_edit` using `"as"` aliases and grouping related layers.
                4. Call `pixelmator_preview(document)` and inspect typography, alignment, contrast, and clipping.
                5. Iterate with `pixelmator_edit` + `pixelmator_preview` until right.
                6. Export with `pixelmator_export` (`.png` for flat alpha overlays, `.pxd` to keep editable layers, `.motn` to send layers into Motion/Final Cut Pro).
                7. Close the working document with `pixelmator_close`.

                ### Enhance / Cut Out a Photo
                1. `pixelmator_open(path)` — works on a safe copy.
                2. Optionally run `detect_face` (to frame thumbnails/title cards around a face or place a lower third) or `detect_qr_code` (to confirm a QR code still scans after effects/resizing). Detection steps return their result under `found`.
                3. Run steps such as `denoise`, `enhance`, `auto_levels_contrast` / `auto_levels_color`, `auto_curves_contrast` / `auto_curves_color`, `auto_white_balance`, `super_resolution`, `remove_background`, or `crop` (`options: {"bounds": [x, y, width, height]}`).
                4. Check with `pixelmator_preview`, export to a new file (`.png` to preserve transparent background after `remove_background`), then `pixelmator_close`.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Pixelmator Pro keyboard shortcuts:
                - `V` — Arrange tool
                - `B` — Paint tool
                - `E` — Erase tool
                - `T` — Type tool
                - `U` — Shape tool
                - `C` — Crop tool
                - `A` — Color Adjustments
                - `Q` — Quick Selection / Remove Background tools
                - Hold `Space` + drag — temporary Hand tool
                - `Cmd+0` — Zoom to Fit
                - `Cmd+1` or `Option+Cmd+0` — Actual Size
                - `Cmd++` / `Cmd+-` — Zoom In / Zoom Out
                - `Cmd+N` / `Cmd+O` / `Cmd+S` — New / Open / Save
                - `K` or `Shift+Cmd+E` — Export for Web

                Key menu commands:
                - **Insert > Color Adjustments** — add a non-destructive adjustment layer.
                - **Image > Super Resolution** — ML upscale.
                - **Format > Denoise** — ML noise/artifact removal with split preview.
                - **Option + Remove Background button** — hide background with a layer mask instead of deleting.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Do not touch user-opened documents without asking**: `pixelmator_edit` and `pixelmator_close` refuse documents not opened by Kurbel unless you ask the user first and pass `user_document: true`.
                - **Partial step failures**: if step N in `pixelmator_edit` fails, steps 1 through N-1 WERE applied. Inspect the document or run `undo` before retrying.
                - **Always call `pixelmator_reference` before guessing**: enum names (such as blend modes) and effect parameters come straight from the app's scripting dictionary and invalid names are rejected.
                - **Always close working documents**: call `pixelmator_close` after `pixelmator_export` so Pixelmator Pro does not accumulate temporary unsaved windows.
                - **Generative AI is UI-only**: `Generate Fill` and `Generate Image` require Apple silicon + macOS 26+ and are not exposed in the AppleScript dictionary.
                - **Color format**: pass `#RRGGBB` (or `#RRGGBBAA`); coordinates start at `[0, 0]` top-left.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Pixelmator Pro User Guide for Mac: https://support.apple.com/guide/pixelmator-pro/
                - Apple Creator Studio newsroom (Oct 2026): https://www.apple.com/newsroom/2026/10/apple-creator-studio-adds-powerful-new-ai-features-and-even-more-creative-tools/
                """#
            ),
        ]
    )
}
