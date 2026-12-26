extension CraftLibrary {
    static let motionDesignCards: [CraftCard] = [
        CraftCard(
            id: "animation-easing-and-motion-principles",
            domain: .motionAndDesign,
            title: "Motion Graphics Easing Curves & Animation Principles",
            summary: "Avoid robotic linear keyframes: use Ease-Out for entrances, Ease-In for exits, Ease-In-Ease-Out for moves, subtle 103-105% overshoot, and 40-80ms stagger.",
            apps: ["motion", "keynote", "final_cut", "blender"],
            media: ["motion_graphics", "video", "short_form", "3d"],
            platforms: ["instagram", "reels", "tiktok", "youtube", "web", "cinema"],
            tags: ["easing", "animation", "motion", "keyframes", "overshoot", "timing"],
            priority: 1,
            body: #"""
            Real-world objects have mass, momentum, and friction. Linear interpolation looks mechanical and cheap:

            - **Ease-Out (Fast start -> smooth stop)**: **primary curve for entrances** (titles, lower thirds, UI cards popping in). Feels snappy and responsive.
            - **Ease-In (Slow start -> fast exit)**: use when elements **leave** the frame off-screen.
            - **Ease-In-Ease-Out (Smooth S-curve)**: ideal for repositioning, scaling, or camera moves that start and end on-screen.
            - **Subtle Overshoot & Settle**: scaling or sliding to ~103–105% then settling to 100% adds organic weight without cartoonish bounce.
            - **Timing & Stagger**:
              - Snappy UI / title entrance: **0.25–0.45 seconds** (7–14 frames at 30fps).
              - Stagger grouped elements (e.g., accent bar -> name -> subtitle) by **40–80 ms** (1–3 frames) for polish.
              - Avoid sluggish 1.5-second fades or simultaneous bouncing of 6 unrelated elements.
            """#
        ),
        CraftCard(
            id: "motion-typography-and-lower-thirds",
            domain: .motionAndDesign,
            title: "Motion Typography, Lower Thirds & Readability",
            summary: "Use bold sans-serifs, >= 4.5:1 contrast, keep titles on screen long enough to read twice (>= 1.5-2s), and respect 80% Title-Safe or platform safe zones.",
            apps: ["motion", "final_cut", "pixelmator", "keynote", "affinity"],
            media: ["motion_graphics", "video", "short_form"],
            platforms: ["youtube", "instagram", "reels", "tiktok", "broadcast", "cinema"],
            tags: ["typography", "lower_thirds", "titles", "contrast", "safe_zones", "readability"],
            priority: 1,
            body: #"""
            Viewers read moving video much more slowly than static web pages:
            - **Typeface Choice**: clean, sturdy sans-serifs (e.g., Helvetica Neue Bold, Inter, Avenir Next, DIN Alternate) with open counters. Avoid hairline/ultra-thin weights or ornate scripts that shimmer under H.264 compression.
            - **"Read Twice" Duration Rule**: keep every title or lower third on screen long enough to read aloud twice — **minimum 1.5–2.0 seconds** for short headlines, **3–5 seconds** for two-line lower thirds.
            - **Contrast**: aim for **>= 4.5:1** contrast (or **>= 3:1** for large display type). Over busy video, place a clean solid/translucent pill, subtle dark scrim, or soft shadow rather than raw thin white text on bright footage.
            - **Lower-Third Anatomy**: 1 primary line (Name, bold, larger) + 1 secondary line (Role/Context, lighter/smaller, 60–70% scale), left-aligned with clean internal padding. Keep inside **Title-Safe (80%)** on 16:9 or the **950 × 979 px** safe center on 9:16 social video.
            - **One Focal Block**: never force viewers to read two competing text regions on opposite corners of the screen at once.
            """#
        ),
        CraftCard(
            id: "subtitles-and-captions-standards",
            domain: .motionAndDesign,
            title: "Subtitle & Caption Standards (WPM, Line Length & Timing)",
            summary: "Target 150–160 WPM (2.5–3 words/sec), max 37–42 characters per line, max 2 lines, >= 0.8s minimum display, broken at natural phrase boundaries.",
            apps: ["final_cut", "motion", "compressor"],
            media: ["video", "short_form", "cinema"],
            platforms: ["instagram", "reels", "tiktok", "youtube", "shorts", "broadcast", "cinema"],
            tags: ["subtitles", "captions", "wpm", "typography", "safe_zones", "accessibility"],
            priority: 1,
            body: #"""
            Captions are essential for both accessibility and sound-off mobile viewing:
            - **Reading Speed**: **150–160 WPM** (~2.5–3 words/sec) for general video; **~130 WPM** for dense technical/educational topics.
            - **Line Limits (16:9 Standard)**: max **37–42 characters per line**, max **2 lines** on screen simultaneously.
            - **Short-Form Vertical Captions (9:16)**: shorter chunks (**2–5 words** per beat) centered cleanly **above the bottom 35% UI zone** (roughly middle-lower third, never behind the handle/description).
            - **Duration Bounds**: never flash a caption for **< 0.8 seconds**; give a full 2-line subtitle **3–4 seconds**.
            - **Line Breaks**: split at natural grammatical boundaries (keep adjectives with nouns, prepositions with their phrases) — never orphan a single word on line 2.
            - **Legibility**: high-contrast white or warm-yellow text with a clean dark pill/box or crisp outline; avoid frantic rainbow word-shaking that causes eye fatigue.
            """#
        ),
        CraftCard(
            id: "graphic-design-hierarchy-and-layout",
            domain: .motionAndDesign,
            title: "Graphic Design Hierarchy, Color & Anti-Slop Standards",
            summary: "One clear focal point, 60-30-10 color balance, max 2 typefaces, generous margins/whitespace, and zero decorative AI-slop clutter.",
            apps: ["pixelmator", "affinity", "keynote", "pages"],
            media: ["image", "thumbnail", "motion_graphics", "print"],
            platforms: ["instagram", "carousel", "youtube", "web", "print"],
            tags: ["design", "hierarchy", "layout", "typography", "color", "anti_patterns"],
            priority: 1,
            body: #"""
            Strong visual design is disciplined subtraction, not decoration:

            - **Visual Hierarchy (1-2-3 Read Order)**: establish one unmistakable **Primary** hero (large headline or crisp subject), a quiet **Secondary** support line, and generous **Whitespace** around them. If everything is loud, nothing stands out.
            - **60–30–10 Color Rule**: 60% dominant calm background, 30% supporting surface/structure, 10% purposeful accent color that *means* something.
            - **Typography Pairing**: max **2 font families** (or 1 family using weight/size contrast). Keep clear size ratios (e.g., Headline 2.5–3× Body size) and consistent left alignment on structured cards.
            - **Margins & Breathing Room**: on a 1080px-wide social graphic, keep **~60–70 px** outer margins so text never touches edges.
            - **Avoid Generic AI-Slop Clichés**: no decorative neon glows, unmotivated glassmorphism, floating tilted device mock-ups, random sparkle stars, dense icon-card grids, or low-contrast rainbow gradients behind text.
            """#
        ),
        CraftCard(
            id: "print-vs-web-image-standards",
            domain: .motionAndDesign,
            title: "Print Production vs. Web Image Export Standards",
            summary: "Web uses sRGB (PNG/WebP/AVIF/JPG); commercial print requires 300 DPI at final physical size, CMYK, 3mm (0.125\") bleed past trim, and 6mm (0.25\") safety margin.",
            apps: ["affinity", "pixelmator", "pages"],
            media: ["print", "image"],
            platforms: ["print", "web"],
            tags: ["print", "bleed", "dpi", "cmyk", "srgb", "export", "specs"],
            priority: 2,
            body: #"""
            ### Web & Screen Delivery
            - **Color Space**: **sRGB** (universal browser/OS fidelity; avoid exporting untagged AdobeRGB/CMYK for web, which washes out colors).
            - **Resolution**: exact pixel dimensions (`1x` or `2x` Retina); PPI metadata is largely ignored on screens.
            - **Formats**: **PNG** (lossless, sharp UI/text, alpha transparency), **WebP / AVIF** (smallest modern web payload), **JPEG** (photos, 80–90% quality), **SVG** (crisp scalable logos/icons).

            ### Commercial Print Production
            - **Resolution**: **300 DPI** at final physical trim size (72–96 PPI screen files print visibly pixelated).
            - **Color Space**: **CMYK** (with the printer's ICC profile) so saturated RGB neons don't shift unexpectedly on paper.
            - **Bleed**: extend background colors and edge-to-edge photos **3 mm (0.125 inches)** *past* the trim line on all four sides so cutter tolerances never leave white slivers.
            - **Safety Margin**: keep all text, logos, and borders at least **6 mm (0.25 inches)** *inside* the trim line.
            - **Export**: print-ready **PDF/X-4** with crop marks and bleed enabled, fonts embedded or outlined.
            """#
        ),
    ]
}
