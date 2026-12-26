extension CraftLibrary {
    static let colorAudioCards: [CraftCard] = [
        CraftCard(
            id: "color-grading-pipeline",
            domain: .colorAndAudio,
            title: "Color Grading Pipeline & Color Spaces (Rec.709, P3, HDR, AgX/ACES)",
            summary: "Grade in order: Primary exposure/contrast/white balance -> Shot matching -> Secondary skin/sky isolation -> Creative look. Target Rec.709 for SDR web.",
            apps: ["final_cut", "pixelmator", "blender", "compressor"],
            media: ["video", "cinema", "image", "3d"],
            platforms: ["youtube", "instagram", "cinema", "broadcast", "web"],
            tags: ["color", "grading", "rec709", "hdr", "aces", "agx", "lut"],
            priority: 1,
            body: #"""
            ### Color Spaces
            - **Rec. 709 (ITU-R BT.709)**: universal SDR standard for HD TV, YouTube, Instagram, and web. Default unless HDR delivery is explicitly requested.
            - **Display P3 / Rec. 2020 (PQ / HLG)**: wide-gamut & HDR delivery (Apple devices, HDR YouTube/Compressor Dolby Vision 8.4).
            - **ACES 1.3/2.0 & AgX (3D / VFX)**: scene-referred view transforms (e.g., Blender 5.x) that roll off bright highlights naturally without harsh neon clipping.

            ### Disciplined Grading Order
            1. **Technical Transform**: convert Log/RAW footage to working space (Rec. 709 / ACES) first — never stack creative LUTs blindly on raw Log.
            2. **Primary Correction**: set black point, white point, midtone exposure, contrast, and neutral white balance.
            3. **Shot Matching**: match exposure, contrast, and skin tones across every camera angle in a scene before stylizing.
            4. **Secondary Adjustments**: isolate skin tones, skies, or product brand colors carefully.
            5. **Creative Look & Vignette**: subtle cohesive tone applied *last* (at 20–60% intensity rather than 100% heavy LUTs).

            **Bad grading habits**: crushed detail-less blacks, clipped flat white highlights, radioactive orange-and-teal skin tones, or mismatched white balance between consecutive cuts.
            """#
        ),
        CraftCard(
            id: "scopes-and-skin-tones",
            domain: .colorAndAudio,
            title: "Objective Scopes: Waveform IRE, RGB Parade & Skin-Tone Line",
            summary: "Trust scopes over tired eyes: keep SDR blacks around 0–5 IRE, whites below 90–95 IRE, and human skin tones aligned to the Vectorscope's 10–11 o'clock I-Line.",
            apps: ["final_cut", "pixelmator", "blender"],
            media: ["video", "cinema", "image"],
            platforms: ["cinema", "broadcast", "youtube", "instagram"],
            tags: ["scopes", "waveform", "vectorscope", "skin_tones", "ire", "color", "grading"],
            priority: 2,
            body: #"""
            Human eyes adapt to room light within minutes; colorists verify every grade on scopes:

            - **Waveform Monitor (0–100 IRE in Rec. 709)**:
              - **0–5 IRE**: clean deep shadows / black floor (avoid flat-lining large areas at 0 IRE unless deliberate silhouette).
              - **45–70 IRE**: typical human skin midtones (varies by complexion and lighting mood; avoid pushing faces above ~75–80 IRE where highlights clip).
              - **85–95 IRE**: bright diffuse whites (leave headroom below 100 IRE so specular highlights stay distinct).
            - **Vectorscope & Skin-Tone Line ("I-Line")**:
              - Measures hue (angle) and saturation (radius from center).
              - **Universal Skin-Tone Rule**: across *all* human ethnicities, natural skin tones cluster tightly along the diagonal **I-Line** pointing toward the **10–11 o'clock** position. Hue stays on the line; saturation varies how far out along the line it extends.
            - **RGB Parade**:
              - Neutral blacks, greys, and whites align at identical heights across Red, Green, and Blue channels. A lifted Blue floor reveals a cold shadow cast; lifted Red/Green shows a warm/yellow shift.
            """#
        ),
        CraftCard(
            id: "audio-loudness-lufs-standards",
            domain: .colorAndAudio,
            title: "Audio Loudness (LUFS / LKFS) & True Peak Delivery Standards",
            summary: "Target -14 LUFS / -1 dBTP for YouTube/IG/TikTok/Spotify, -16 LUFS for Apple Podcasts, -24 LKFS US TV, -23 LUFS EU TV, and -27 LKFS streaming cinema.",
            apps: ["logic", "final_cut", "compressor"],
            media: ["audio", "video", "short_form", "cinema"],
            platforms: ["youtube", "instagram", "reels", "tiktok", "shorts", "broadcast", "cinema", "web"],
            tags: ["lufs", "lkfs", "loudness", "true_peak", "audio", "mastering", "mixing"],
            priority: 1,
            body: #"""
            **LUFS** and **LKFS** measure perceived loudness over time identically (ITU-R BS.1770). **True Peak (dBTP)** is a strict ceiling preventing inter-sample clipping after AAC/MP3/Opus encoding.

            | Destination | Integrated Target | True Peak Ceiling | Notes |
            |---|---|---|---|
            | **YouTube, Instagram, TikTok, Spotify, Apple Music** | **-14 LUFS** (-14 to -16) | **-1.0 dBTP** | Over-loud tracks get turned down; YouTube does NOT boost quiet mixes. |
            | **Apple Podcasts / Spoken Word** | **-16 LUFS** (stereo) | **-1.0 dBTP** | Clear, non-fatiguing mobile/headphone listening. |
            | **EU Broadcast (EBU R128)** | **-23 LUFS** | **-1.0 dBTP** | Strict automated QC compliance. |
            | **US Broadcast (ATSC A/85)** | **-24 LKFS** | **-2.0 dBTP** | Often dialogue-gated. |
            | **Streaming Cinema (Netflix / Disney)** | **-27 LKFS** (dialogue-gated) | **-2.0 dBTP** | Preserves wide theatrical dynamic range. |
            | **Theatrical Cinema (DCP)** | No LUFS normalization | -0.1 to -1.0 dBFS | Calibrated to 85 dB SPL on stage; full dynamic contrast. |

            **Rule**: place a True Peak limiter **last** on the master bus set to `-1.0 dBTP` (or `-2.0 dBTP` for broadcast/Netflix) and verify integrated loudness across the full timeline.
            """#
        ),
        CraftCard(
            id: "audio-mixing-dialogue-music-sfx",
            domain: .colorAndAudio,
            title: "Mixing Dialogue, Music & SFX for Picture",
            summary: "Dialogue is king (-20 to -12 dBFS); duck music to -18 to -24 dB under speech (carving 2–4 kHz), keep room tone continuous, and crossfade cuts.",
            apps: ["logic", "final_cut"],
            media: ["audio", "video", "short_form", "cinema"],
            platforms: ["youtube", "instagram", "reels", "tiktok", "broadcast", "cinema"],
            tags: ["audio", "mixing", "dialogue", "music", "sfx", "ducking", "eq"],
            priority: 1,
            body: #"""
            **Golden Rule**: **Dialogue is king.** Intelligibility beats everything else — mix dialogue *first*, then build music and SFX around it.

            - **Dialogue (The Anchor)**:
              - Target conversational peaks around **-12 to -6 dBFS** (averaging **-20 to -12 dBFS** in web/TV mixes).
              - High-pass filter rumble below **70–90 Hz**; gentle compression (2:1–3:1) evens out quiet words and loud laughs.
            - **Music (The Emotion)**:
              - Under speech, lower music to roughly **-18 to -24 dB** relative to dialogue (in Kurbel's `fcp_build_timeline`, start around `volume_db: -18` and adjust after listening).
              - Instead of only riding faders, apply a subtle **2–4 kHz EQ dip** (2–3 dB) or gentle sidechain ducking on the music bus where human vocal clarity lives.
              - Swell music up smoothly in non-speaking gaps, then duck cleanly *before* the next spoken word (L/J-style audio anticipation).
            - **Ambience & Sound Effects (SFX)**:
              - Keep subtle room tone / ambience around **-36 to -45 dBFS** so cuts never drop into jarring digital silence.
              - Let transient SFX (whooshes, hits, clicks) punctuate visual motion without exceeding your True Peak ceiling.
              - Add **2–6 frame audio crossfades** at cut boundaries to prevent digital clicks.
            """#
        ),
    ]
}
