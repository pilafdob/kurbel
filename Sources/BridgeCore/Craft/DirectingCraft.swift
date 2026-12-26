extension CraftLibrary {
    static let directingCards: [CraftCard] = [
        CraftCard(
            id: "shot-sizes-and-emotion",
            domain: .directing,
            title: "Shot Sizes & Visual Storytelling Grammar",
            summary: "Every shot size carries an emotional distance — establish geography wide, escalate to close-ups for intimacy or turning points.",
            apps: ["final_cut", "blender", "motion"],
            media: ["video", "cinema", "short_form", "3d"],
            platforms: ["cinema", "youtube", "broadcast", "reels", "tiktok"],
            tags: ["directing", "shots", "framing", "cinematography", "coverage", "storytelling"],
            priority: 1,
            body: #"""
            Directors choose shot scale by emotional intent, not variety for its own sake:
            - **Extreme Wide Shot (EWS) / Establishing Shot**: orients time, place, and scale; shows isolation or environment dominance.
            - **Wide / Full Shot (WS/FS)**: full body head-to-toe; shows physical action, choreography, and spatial relationships between people.
            - **Medium Shot (MS)**: waist-up; the conversational workhorse balancing body language with environment.
            - **Medium Close-Up (MCU)**: chest-up; standard for interviews, talking-head explainers, and emotional dialogue.
            - **Close-Up (CU)**: head and shoulders; maximum emotional intimacy — save for key revelations, reactions, or product hero beats.
            - **Extreme Close-Up (ECU) / Insert**: eyes, hands, a button press, a logo, or a single detail; directs attention with zero ambiguity and works as a clean editing bridge.
            - **Over-the-Shoulder (OTS)** & **POV**: anchors dialogue geography and puts the audience inside a character's perspective.

            **Good directing pattern**: open a scene with geography (WS/MS), tighten gradually as stakes rise (MCU -> CU), and use Inserts/ECUs to compress time or hide cut points.
            **Bad pattern**: cutting randomly between identical shot sizes, or burning Close-Ups on mundane exposition so the climax has nowhere left to escalate.
            """#
        ),
        CraftCard(
            id: "focal-length-and-perspective",
            domain: .directing,
            title: "Lens Focal Length & Perspective Psychology",
            summary: "Wide lenses (18–24mm) exaggerate depth and distortion; 35–50mm feels natural; 85–135mm flatters faces and products by compressing space.",
            apps: ["blender", "final_cut", "pixelmator"],
            media: ["video", "cinema", "3d", "image"],
            platforms: ["cinema", "youtube", "instagram", "web"],
            tags: ["focal_length", "lens", "camera", "perspective", "dof", "cinematography", "product"],
            priority: 1,
            body: #"""
            Focal length (on a 35mm full-frame equivalent sensor) controls both field of view and spatial distortion:
            - **18–24mm (Wide)**: expands space, exaggerates foreground-to-background distance, adds kinetic energy to movement. **Avoid** for tight portraits or product packshots — close noses and box edges warp unnaturally.
            - **35mm (Documentary / Cinema Sweet Spot)**: natural environmental context with gentle depth; classic for handheld narrative and walk-and-talk scenes.
            - **50mm (Human Eye Neutral)**: minimal perspective distortion; ideal for natural dialogue, lifestyle scenes, and medium product shots.
            - **85–105mm (Portrait & Product Hero)**: gently compresses background, eliminates barrel distortion, isolates the subject with creamy bokeh. Default choice for interviews and 3D product packshots.
            - **135–200mm (Telephoto)**: strong spatial compression (makes distant backgrounds loom closer), voyeuristic or dramatic tension.

            **Depth of Field (DoF)**:
            - Use moderate apertures (`f/2.8`–`f/5.6` in narrative, `f/4`–`f/8` in 3D product shots) so eyes or front branding stay tack-sharp while background clutter softens.
            - Avoid ultra-shallow `f/1.2` on moving subjects or text/product labels where one eye or half the logo falls out of focus.
            """#
        ),
        CraftCard(
            id: "spatial-continuity-rules",
            domain: .directing,
            title: "Spatial Continuity: 180-Degree & 30-Degree Rules",
            summary: "Keep cameras on one side of the axis of action (180° rule) and shift camera angle by at least 30° between cuts on the same subject.",
            apps: ["final_cut", "blender"],
            media: ["video", "cinema", "3d"],
            platforms: ["cinema", "youtube", "broadcast"],
            tags: ["180_rule", "30_rule", "continuity", "eyeline", "directing", "camera", "cuts"],
            priority: 1,
            body: #"""
            Audiences build a mental map of every scene within seconds. Breaking spatial continuity pulls them out of the story:

            - **The 180-Degree Rule (Axis of Action)**:
              - Draw an imaginary line between two interacting subjects (or along a subject's direction of travel). Keep all cameras on **one side** of that line.
              - Character A stays on screen-left looking right; Character B stays on screen-right looking left. Crossing the line flips screen direction so both appear to look the same way.
              - **How to cross the line cleanly when needed**: (1) move the camera smoothly across the line in a continuous shot, (2) cut to a **neutral shot** directly on the axis (straight-on or overhead), or (3) insert a cutaway/detail shot before re-establishing the new side.
            - **The 30-Degree Rule**:
              - When cutting between two shots of the **same subject**, move the camera by **at least 30 degrees** (and/or change shot size meaningfully, e.g., MS -> CU).
              - Shifts of 5–15 degrees look like an accidental glitch (**unmotivated jump cut**).
            - **Eyeline Match**:
              - When a character looks off-screen left/up, the next shot must show what they see positioned consistently with that gaze angle and height.
            """#
        ),
        CraftCard(
            id: "camera-movement-and-composition",
            domain: .directing,
            title: "Motivated Camera Movement & Frame Composition",
            summary: "Every camera move needs a story or action motivation; compose with headroom, looking room, foreground depth, and clear focal hierarchy.",
            apps: ["final_cut", "blender", "motion", "pixelmator", "affinity"],
            media: ["video", "cinema", "3d", "image", "short_form"],
            platforms: ["cinema", "youtube", "instagram", "reels", "tiktok"],
            tags: ["camera", "composition", "framing", "movement", "rule_of_thirds", "directing"],
            priority: 2,
            body: #"""
            ### Camera Movement Discipline
            - **Locked-off (Tripod)**: projects authority, calm, comedy timing, or architectural precision. Do not add artificial handheld shake to everything.
            - **Push-in (Dolly / Slow Zoom)**: intensifies focus, realization, or emotional gravity.
            - **Pull-out**: reveals context, isolation, or concludes a beat.
            - **Tracking / Pan / Tilt**: motivated by a subject's physical movement or a reveal of new story information.
            - **Bad habit**: floating, aimless camera drift in 3D animations or constant speed-ramped swoops with no subject action motivating them.

            ### Composition Fundamentals
            - **Rule of Thirds**: place eyes along the upper-third horizontal line (~33% from top) and primary subjects at third intersections.
            - **Headroom**: leave a comfortable, modest gap above the subject's head — too much makes them look small/sinking; chopping the chin or top of the skull awkwardly feels claustrophobic (intentional tight CUs can crop the forehead slightly while keeping eyes on the upper third).
            - **Lead / Looking Room**: leave extra negative space in the direction a subject is facing or moving. Cramming a face against the edge they are looking toward creates tension (use only deliberately for claustrophobia/conflict).
            - **Foreground / Midground / Background**: layer depth (e.g., soft out-of-focus foreground element + sharp hero midground + separated background) so flat 2D frames feel dimensional.
            """#
        ),
        CraftCard(
            id: "cinematic-lighting-and-mood",
            domain: .directing,
            title: "Cinematic Lighting, Contrast Ratios & Mood",
            summary: "Light for shape and depth, not flat brightness: use 3-point lighting (Key, Fill, Rim), soft vs. hard sources, and color temperature contrast.",
            apps: ["blender", "final_cut", "pixelmator"],
            media: ["video", "cinema", "3d", "image"],
            platforms: ["cinema", "youtube", "instagram", "web"],
            tags: ["lighting", "3_point_lighting", "mood", "contrast", "cinematography", "color"],
            priority: 2,
            body: #"""
            Great lighting creates 3D form on a 2D screen through controlled shadow — never illuminate everything evenly from the front:

            - **Three-Point Lighting Foundation**:
              1. **Key Light**: primary directional source, placed ~30–45° off camera axis and slightly above eye level to sculpt form and cast motivating shadows.
              2. **Fill Light** (or bounce card): softer, lower-intensity source opposite the key to control shadow depth.
              3. **Rim / Back Light**: behind the subject aimed toward camera to trace hair/shoulders/edges and separate the subject from the background.
            - **Lighting Ratios (Key : Fill)**:
              - **High-Key (2:1 to 3:1)**: bright, clean, optimistic — comedy, tech explainers, commercials, clean product ads.
              - **Natural / Dramatic (4:1 to 6:1)**: strong shape with readable shadows — interviews, documentaries, modern cinema.
              - **Low-Key / Chiaroscuro (8:1+)**: deep shadows, mystery, thriller, luxury products.
            - **Hard vs. Soft Light**: softness depends on the **apparent size** of the light source relative to the subject. Large diffused softboxes close to the subject wrap smoothly; small bare lights create crisp, dramatic shadows.
            - **Motivated Practicals & Color Contrast**: anchor light to a visible or implied source (window, lamp, screen) and pair warm keys (~3200K tungsten/amber) with cool ambient fill (~5600K daylight/blue) for effortless depth.
            - **Bad habit**: flat on-camera front lighting that erases facial structure, or unmotivated neon-purple/cyan washes that look like generic AI slop.
            """#
        ),
    ]
}
