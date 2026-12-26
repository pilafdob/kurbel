extension CraftLibrary {
    static let editingCards: [CraftCard] = [
        CraftCard(
            id: "murch-rule-of-six",
            domain: .editing,
            title: "Walter Murch's Rule of Six (What Makes a Good Cut)",
            summary: "Prioritize cuts in order: Emotion (51%), Story (23%), Rhythm (10%), Eye-Trace (7%), 2D Plane (5%), 3D Space (4%).",
            apps: ["final_cut", "motion"],
            media: ["video", "cinema", "short_form"],
            platforms: ["cinema", "youtube", "broadcast", "reels", "tiktok"],
            tags: ["murch", "rule_of_six", "editing", "cuts", "pacing", "storytelling"],
            priority: 1,
            body: #"""
            Walter Murch (*In the Blink of an Eye*) ranked the six criteria of every edit. When criteria conflict, sacrifice lower items to preserve higher ones:

            1. **Emotion (51%)** — Does the cut feel true to the emotion of the moment? If the emotional beat lands, audiences forgive minor continuity slips.
            2. **Story (23%)** — Does the cut advance the narrative or reveal necessary information? Cut any shot that repeats what the viewer already knows.
            3. **Rhythm (10%)** — Does the cut happen at a musically and psychologically natural beat? Cutting 4 frames too early feels rushed; 8 frames too late feels sluggish.
            4. **Eye-Trace (7%)** — Where is the viewer's eye looking right before the cut, and does the next shot's focal point land near that spot (or guide the eye smoothly)?
            5. **2D Plane of the Screen (5%)** — Does the cut respect screen direction and the 180-degree axis?
            6. **3D Space of the Action (4%)** — Does physical geography stay believable across the cut?

            **Practical rule for AI editors**: before placing a cut or trimming a clip, ask *what emotional or story beat changes at this timestamp?* Never cut purely on a fixed timer (e.g., every 2.0 seconds mechanically) unless matching a deliberate musical rhythm.
            """#
        ),
        CraftCard(
            id: "good-editing-techniques",
            domain: .editing,
            title: "Good Editing Standards: J-Cuts, L-Cuts & Invisible Craft",
            summary: "Use J-cuts and L-cuts to smooth dialogue/scene transitions, cut on motion, hold reaction beats, and bridge cuts with continuous audio.",
            apps: ["final_cut", "logic"],
            media: ["video", "cinema", "short_form"],
            platforms: ["youtube", "cinema", "broadcast", "reels", "tiktok"],
            tags: ["j_cut", "l_cut", "editing", "cuts", "audio", "pacing", "good_editing"],
            priority: 1,
            body: #"""
            Professional editing feels invisible because audio and motion lead the viewer's brain across each splice:

            - **J-Cut (Audio Leads Video)**: start the incoming clip's audio **0.5–2.0 seconds before** its picture cuts in. Draws the audience forward into the next thought, speaker, or location.
            - **L-Cut (Video Leads Audio)**: cut to a new shot (often a listener's reaction or B-roll) while the previous speaker's audio finishes for **0.5–2.0 seconds**. Lets emotion resonate and hides dialogue edits.
            - **Cut on Action**: splice mid-movement (turning a head, opening a door, placing a product down) rather than after the motion stops. Kinetic momentum masks the cut.
            - **Match Cut**: link two scenes via matching geometry, motion direction, or sound (e.g., spinning wheel -> spinning clock) for cohesive transitions without cheesy effects.
            - **Breathing Room & Reactions**: after a big reveal or punchline, hold 0.3–1.0s of reaction or visual payoff instead of immediately slamming into the next sentence.
            - **Continuous Audio Bed / Room Tone**: lay subtle ambience or room tone underneath dialogue cuts so silence never "drops out" to digital zero between clips.
            - **B-Roll Coverage**: when covering talking-head audio with B-roll, show visuals that *illustrate or deepen* what is being said — not generic stock filler.
            """#
        ),
        CraftCard(
            id: "bad-editing-antipatterns",
            domain: .editing,
            title: "Bad Editing Anti-Patterns (What Never to Do)",
            summary: "Eliminate flash frames, audio clicks, accidental jump cuts, unreadable fast titles, transition spam, and un-matched A/B exposure jumps.",
            apps: ["final_cut", "motion", "compressor"],
            media: ["video", "short_form", "cinema"],
            platforms: ["instagram", "reels", "tiktok", "youtube", "shorts", "broadcast", "cinema"],
            tags: ["anti_patterns", "bad_editing", "editing", "cuts", "mistakes", "quality"],
            priority: 1,
            body: #"""
            Check every timeline against these amateur editing red flags before exporting:

            1. **Flash Frames / Orphan Frames**: 1–3 frame slivers accidentally left at cut boundaries. Always inspect timeline cut points and trim cleanly to whole frames.
            2. **Audio Pops & Clicks at Splices**: hard-cutting non-zero waveforms creates audible clicks. Apply short **2–6 frame audio crossfades** (or fade handles) on dialogue/music cuts.
            3. **Accidental Jump Cuts**: cutting between two nearly identical angles (<30° change) without an intentional punch-in (>= 15–20% scale jump) or B-roll cutaway.
            4. **Unreadable Flash Text**: putting titles/lower thirds on screen for <1.5 seconds or before the viewer can read the text twice.
            5. **Transition & Effect Spam**: dropping 3D Cube, Page Curl, Star Wipe, or whip-zooms between every clip. Over-decorated edits scream amateur template slop.
            6. **Mismatched Frame Rates / Judder**: mixing 24fps, 25fps, and 30fps without intentional conforming creates stuttering pans. Probe every clip with `media_probe` first.
            7. **Dead Air vs. Suffocating Cuts**: leaving 2 seconds of awkward pre-speech fumbling kills retention; conversely, chopping every single breath to 0ms makes speech sound robotic and stressful.
            8. **Un-matched Color / Exposure Jumps**: cutting from a warm, bright A-cam to a green, underexposed B-cam without primary shot matching.
            9. **Music Drowning Speech**: leaving music at `0 dB` under dialogue instead of ducking to `-18` to `-24 dB` (and checking intelligibility).
            """#
        ),
        CraftCard(
            id: "transitions-and-effects-discipline",
            domain: .editing,
            title: "Transitions & Effects Discipline",
            summary: "Hard cuts should be 95%+ of your edits; dissolves mark time/space passage; fade-to-black closes acts; use stylized transitions sparingly.",
            apps: ["final_cut", "motion"],
            media: ["video", "cinema", "short_form", "motion_graphics"],
            platforms: ["cinema", "youtube", "reels", "tiktok", "broadcast"],
            tags: ["transitions", "effects", "editing", "cuts", "dissolve"],
            priority: 2,
            body: #"""
            Every transition carries grammatical meaning:
            - **Hard Cut (95%+ of edits)**: instant, clean, invisible. Default for all continuous action, dialogue, and B-roll.
            - **Cross Dissolve (0.5–1.5s)**: communicates passage of time, location shift, montage compression, or dreamlike softening. Do **not** put cross dissolves between normal talking-head cuts.
            - **Fade to / from Black (0.5–1.5s)**: signals the end of a chapter, act, or entire piece.
            - **Dip to Color / Flash**: rare accent for high-energy music videos or flashbacks.
            - **Whip Pan / Directional Wipe / Speed Ramp**: effective in fast-paced travel, sports, or short-form Reels **only** when motivated by matching camera motion in both clips.

            **Effects rule**: an effect should serve clarity, mood, or story. If removing an effect makes the edit cleaner and stronger, remove it.
            """#
        ),
        CraftCard(
            id: "pacing-hooks-and-retention",
            domain: .editing,
            title: "Pacing, Hooks & Audience Retention Structure",
            summary: "Short-form needs a visual+verbal hook in 0–3s and pattern interrupts every 3–5s; long-form breathes through setup, escalation, and payoff.",
            apps: ["final_cut", "motion"],
            media: ["video", "short_form", "cinema"],
            platforms: ["instagram", "reels", "tiktok", "youtube", "shorts"],
            tags: ["pacing", "hooks", "retention", "short_form", "editing", "rhythm"],
            priority: 1,
            body: #"""
            ### Short-Form (Instagram Reels, TikTok, YouTube Shorts — 15–60s)
            - **0–3s Hook**: open on motion, visual contrast, or the finished result immediately (never open with a 3-second static logo intro!). Pair a clear visual hook with a concise spoken or on-screen premise.
            - **Pattern Interrupts (every 3–5s)**: maintain visual momentum via angle/scale changes, B-roll inserts, kinetic text callouts, or sound design accents — without frantic chaos.
            - **Payoff & Loop**: deliver the promised payoff clearly, trim any trailing "um / thanks for watching" dead air, and optionally bridge the final audio/visual beat back into frame 1 for a clean loop.

            ### Long-Form (YouTube, Documentary, Brand Films)
            - **Act Rhythm**: alternate high-density information or tension with brief visual/musical breathing room so viewers absorb key points.
            - **Beat-Synced Montage**: cut on musical downbeats for predictable energy, or cut 2–3 frames *before* the beat for forward momentum; vary shot lengths (e.g., 3s -> 1.5s -> 0.8s -> 4s hero hold) rather than metronomic identical lengths.
            - **Kill Your Darlings**: if a clip is pretty but stalls the story or repeats a point, cut it.
            """#
        ),
    ]
}
