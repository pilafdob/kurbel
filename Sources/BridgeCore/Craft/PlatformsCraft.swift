extension CraftLibrary {
    static let platformsCards: [CraftCard] = [
        CraftCard(
            id: "instagram-reels-specs",
            domain: .platforms,
            title: "Instagram Reels: Resolution, Safe Zones & Cross-Surface Crops (2026)",
            summary: "9:16 (1080x1920), keep text inside ~950x979px safe center (top 14%, bottom 35%, sides 6%), and design for 4:5 Feed and 3:4 Profile Grid crops.",
            apps: ["final_cut", "motion", "compressor", "pixelmator", "affinity"],
            media: ["video", "short_form", "motion_graphics"],
            platforms: ["instagram", "reels"],
            tags: ["instagram", "reels", "safe_zones", "aspect_ratio", "resolution", "bitrate", "specs"],
            priority: 1,
            body: #"""
            ### Canvas & Encoding Specs
            - **Aspect Ratio / Resolution**: `9:16`, **1080 × 1920 px** (recommended; minimum 500px / 720p; some ad pipelines accept 1440 × 2560).
            - **Frame Rate**: 23–60 fps (**30 fps** or **60 fps** recommended; always match source).
            - **Container / Codec**: `.mp4` or `.mov`, **H.264** or **HEVC** (progressive scan, closed GOP, 4:2:0 chroma).
            - **Bitrate**: target **8–15 Mbps** (25 Mbps max) so Meta's re-encoder preserves gradients and sharp type. Max file size **4 GB**.
            - **Audio**: AAC-LC, Stereo, 48 kHz, 128+ kbps (320 kbps master), **-14 to -16 LUFS**, max **-1 dBTP**.

            ### UI Safe Zones (on 1080 × 1920)
            - **Top margin**: keep clear of top **14%** (~220–269 px) — camera/back/title UI.
            - **Bottom margin**: keep clear of bottom **35%** (~450–672 px) — handle, caption, audio ticker, nav bar.
            - **Side margins**: keep clear of outer **6%** (~65 px) on left and right — Like/Comment/Share/Save buttons on right.
            - **Effective Visual Safe Center**: roughly **950 × 979 px** centered vertically above the bottom caption zone.

            ### Cross-Surface Crops (Critical!)
            - **Reels Tab**: full `9:16` (1080 × 1920).
            - **Home Feed Preview**: center-cropped to **`4:5`** (1080 × 1350).
            - **Profile Grid Thumbnail (2025/2026 layout)**: center-cropped to **`3:4`** (1080 × 1440).
            - **Rule**: keep faces, hero graphics, and cover titles inside the centered `4:5` / `3:4` overlap so your Reel never looks awkwardly sliced on the Profile Grid or Home Feed.
            """#
        ),
        CraftCard(
            id: "instagram-stories-feed-carousels",
            domain: .platforms,
            title: "Instagram Stories, Feed Posts & Carousels (2026)",
            summary: "Feed prefers 4:5 (1080x1350) for maximum screen footprint; Stories are 9:16 (top 14%, bottom 20-25% clear); Carousels lock all slides to slide 1's aspect ratio.",
            apps: ["pixelmator", "affinity", "final_cut", "motion", "keynote"],
            media: ["image", "video", "short_form", "motion_graphics"],
            platforms: ["instagram", "stories", "carousel"],
            tags: ["instagram", "stories", "carousel", "feed", "safe_zones", "aspect_ratio", "specs"],
            priority: 1,
            body: #"""
            ### Instagram Stories
            - **Aspect Ratio / Resolution**: `9:16`, **1080 × 1920 px**.
            - **Safe Zones**: keep clear of top **14%** (~250 px: profile icon & progress bars) and bottom **20%–25%** (~384–480 px: reply bar & DM/like UI).
            - **Video specs**: MP4/MOV, H.264/HEVC, AAC stereo 48 kHz, max 4 GB.

            ### Instagram Feed (Single Image or Video)
            - **Vertical (Recommended — largest mobile footprint)**: **`4:5`** (**1080 × 1350 px**).
            - **Square**: `1:1` (**1080 × 1080 px**).
            - **Landscape**: `1.91:1` (**1080 × 566 px**) — smallest screen footprint; avoid unless framing demands wide cinema.
            - **Profile Grid**: crops feed previews to **`3:4`** (1080 × 1440), so avoid placing critical text right on the far left/right edges of a `4:5` or `1:1` post.

            ### Instagram Carousels (Up to 20 Slides)
            - **Strict Aspect-Ratio Lock**: **every slide must match slide 1's aspect ratio** (`4:5` 1080 × 1350 recommended, or `1:1`). Mixing ratios causes Instagram to auto-crop or pad subsequent slides.
            - **Design rhythm**: Slide 1 = bold hook/cover; Slides 2–N = one clear idea per slide with generous margins (~60–70 px on 1080px width); Final slide = summary or CTA.
            """#
        ),
        CraftCard(
            id: "tiktok-and-youtube-shorts-specs",
            domain: .platforms,
            title: "TikTok & YouTube Shorts: Universal Vertical Master Specs",
            summary: "Export one 1080x1920 H.264 master keeping text clear of top 15-20%, bottom 30-35%, right 120-180px, and left 80-120px; mix audio to -14 to -16 LUFS.",
            apps: ["final_cut", "motion", "compressor"],
            media: ["video", "short_form"],
            platforms: ["tiktok", "youtube", "shorts"],
            tags: ["tiktok", "shorts", "youtube", "safe_zones", "vertical", "bitrate", "lufs", "specs"],
            priority: 1,
            body: #"""
            A single well-framed `9:16` master works cleanly across **TikTok**, **YouTube Shorts**, and **Instagram Reels**:

            - **Resolution / Aspect Ratio**: `9:16`, **1080 × 1920 px** (Full HD; avoid 720p upscaling softness).
            - **Frame Rate**: match source — `23.976`, `24`, `25`, `30`, or `60` fps (`30` or `60` fps favored for crisp motion).
            - **Codec & Bitrate**: MP4/MOV, H.264, AAC-LC stereo 48 kHz (128–320 kbps).
              - **1080p @ 30fps**: target **8–12 Mbps**.
              - **1080p @ 60fps**: target **12–20 Mbps**.
              - Keep organic uploads under **500 MB** (TikTok organic cap; YouTube allows up to 256 GB).
            - **Universal Vertical Safe Center (on 1080 × 1920)**:
              - **Top**: clear **15%–20%** (~240–280 px) — search bar, tabs, status bar.
              - **Bottom**: clear **30%–35%** (~600–660 px) — creator handle, description, audio ticker, nav bar.
              - **Right edge**: clear **120–180 px** — vertical stack of Like/Comment/Bookmark/Share icons.
              - **Left edge**: clear **80–120 px**.
            - **Audio Loudness**: **-14 to -16 LUFS** integrated, **-1.0 dBTP** True Peak ceiling.
            """#
        ),
        CraftCard(
            id: "youtube-longform-and-thumbnails",
            domain: .platforms,
            title: "YouTube Long-Form (16:9) & Thumbnail Design Standards",
            summary: "16:9 1080p/4K Rec.709 (-14 LUFS); thumbnails at 1280x720 with 3-5 words max, 80-120px bold type, bottom-right clear, tested at 168x94px.",
            apps: ["final_cut", "compressor", "pixelmator", "affinity", "motion"],
            media: ["video", "thumbnail", "image"],
            platforms: ["youtube", "web"],
            tags: ["youtube", "thumbnail", "thumbnails", "16_9", "safe_zones", "specs", "typography"],
            priority: 1,
            body: #"""
            ### YouTube Long-Form Video
            - **Aspect Ratio / Resolution**: `16:9` — **1920 × 1080** (HD) or **3840 × 2160** (4K UHD; uploading 4K triggers higher-bitrate VP9/AV1 streaming even for 1080p viewers).
            - **Color Space**: **Rec. 709** (SDR standard) or Rec. 2020 PQ/HLG (HDR).
            - **Audio**: **-14 LUFS** integrated, **-1.0 dBTP** True Peak ceiling. (Note: YouTube turns down mixes louder than -14 LUFS, but does **not** boost overly quiet mixes like -22 LUFS.)
            - **End Screen Safe Zone**: leave the last 5–20 seconds visually uncluttered if the creator places clickable YouTube End Screen cards.

            ### YouTube Thumbnail Standards
            - **Dimensions**: **1280 × 720 px** (`16:9`), PNG or high-quality JPG (< 2 MB).
            - **3-Element Rule**: at most 3 visual anchors (e.g., expressive face/subject + key object + 3–5 word hook). Cluttered collages fail instantly.
            - **Word Count & Scale**: **3–5 words max**, bold/black weight (`700–900`), **80–120 px** on canvas. Never repeat the video title word-for-word — complement it with a curiosity gap or visual proof.
            - **Bottom-Right Dead Zone**: **never** put text or key details in the bottom-right corner — YouTube overlays the video duration timestamp badge there.
            - **The Squint / Micro-Scale Test**: view the thumbnail shrunk to **~168 × 94 px** (25% scale). If the subject and words aren't readable in half a second, simplify and raise contrast.
            """#
        ),
        CraftCard(
            id: "cinema-broadcast-and-mezzanine",
            domain: .platforms,
            title: "Cinema, Broadcast & ProRes Mezzanine Delivery Standards",
            summary: "Use 23.976/24fps for cinema, 25/50 PAL, 29.97/30/60 NTSC; master intermediates in ProRes 422 HQ / 4444 (alpha); keep graphics inside 80% Title-Safe.",
            apps: ["final_cut", "compressor", "motion"],
            media: ["video", "cinema"],
            platforms: ["cinema", "broadcast", "web"],
            tags: ["cinema", "broadcast", "prores", "frame_rate", "safe_zones", "specs", "mezzanine"],
            priority: 2,
            body: #"""
            ### Standard Resolutions & Frame Rates
            - **UHD 4K**: `3840 × 2160` (`16:9`) | **HD**: `1920 × 1080` (`16:9`)
            - **DCI 4K Cinema**: `4096 × 2160` (Flat `1.85:1` = `3996 × 2160`, Scope `2.39:1` = `4096 × 1716`).
            - **Frame Rates**:
              - **23.976 / 24 fps**: narrative cinema, music videos, high-end brand films (classic 180° shutter motion blur).
              - **25 / 50 fps**: European/PAL broadcast.
              - **29.97 / 30 / 59.94 / 60 fps**: US/NTSC broadcast, sports, tech/screen demos, smooth social motion.

            ### Mezzanine / Master Codecs (Apple ProRes)
            - **ProRes 422 Proxy**: fast offline editing only — never deliver final masters from proxy media.
            - **ProRes 422**: everyday editing & lightweight mastering.
            - **ProRes 422 HQ**: broadcast/archive master intermediate before H.264/HEVC web encoding.
            - **ProRes 4444**: preserves **alpha channel transparency** + 4:4:4 chroma — required for Motion/Keynote/Blender overlays composited onto Final Cut Pro timelines.
            - **Broadcast Safe Zones**: **Action-Safe = 90%** (5% margin per edge); **Title-Safe = 80%** (10% margin per edge).
            """#
        ),
    ]
}
