extension AppGuides {
    static let logic = AppGuide(
        id: "logic",
        uri: "kurbel://guides/logic-pro",
        app: .logic,
        title: "Logic Pro",
        aliases: ["logic-pro", "logic pro", "logicx", "midi", "audio", "music", "daw"],
        summary: "MIDI composition (middle C = C3), quick General MIDI preview rendering, .logicx inspection, virtual Mackie Control mixer, and 2026 Session Players/Stem Splitter/Chord ID.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Logic Pro (Creator Studio) is Apple's digital audio workstation (DAW) for composing, recording, editing, mixing, and mastering.
                - **Tracks Area & Mixer**: Software Instrument (MIDI), Audio, and Session Player tracks route through channel strips to buses, Aux channels, and the Stereo Out.
                - **Session Players & Synth Player**: virtual backing musicians (Drummer, Bass, Keyboard) including **Synth Player** styles (*Modulated Pad*, *Rhythmic Chords*, *Pump Bass*, *808 Bass*, *Sequenced Bass*) with customizable patterns, envelopes (ADSR), LFO modulation, and note ranges.
                - **Chord ID**: drag an audio or MIDI region onto the **Chord track** to detect harmonic progressions automatically so Session Players follow your chords.
                - **Stem Splitter**: separates mixed audio files into isolated stems (vocals, drums, bass, and other instruments).
                - **Mastering Assistant**: analyzes the stereo mix and applies dynamic EQ, loudness, and polish.
                - **Piano Roll Editor (`P`)**: add, resize, move, edit velocity/CC, and quantize (`Q`) MIDI notes.
                - **Flex Time & Flex Pitch**: non-destructive timing manipulation (Slicing, Rhythmic, Monophonic, Polyphonic) and monophonic pitch/formant correction.
                - **Automation (`A`)**: track or region automation in Read, Touch, Latch, or Write modes.
                - **Track Stacks**: **Folder Stack** (organization + group volume) vs **Summing Stack** (routes child tracks through a shared Aux sub-mix bus with shared plug-ins).
                - **Control Surfaces**: hardware/virtual mixer integration (such as Mackie Control over CoreMIDI).
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Logic Pro has NO AppleScript dictionary. Kurbel works through Standard MIDI Files, macOS General MIDI synthesis, `.logicx` plist metadata, and a virtual Mackie Control surface (`Kurbel Control`):

                - `logic_write_midi(output, tracks, tempo?, time_signature?, tempos?, time_signatures?, markers?, open?)` — writes a Type 1 Standard MIDI File (`480` ticks per quarter note).
                  - All `at` and `duration` values are in **quarter notes (beats)** starting at `0`.
                  - `pitch`: integer `0`–`127` **OR** Logic note name where **`C3` is middle C (60)** (e.g. `C1` = 36, `F#2` = 54, `Bb1` = 46).
                  - `channel`: `1`–`16` (`10` is drums; auto-assigned tracks skip channel `10`).
                  - `program`: General MIDI instrument number `1`–`128`.
                  - `controls`: MIDI CC events `{controller, at, value}` (e.g. `1` modulation, `7` volume, `10` pan, `11` expression, `64` sustain).
                  - `velocity`: `1`–`127` (default `80`).
                  - `open: true`: also sends the `.mid` file to Logic Pro in the background.
                - `logic_render_midi(path, output)` — converts `.mid` to `.wav` or `.aiff` in seconds using macOS's built-in General MIDI instruments (no Logic Pro launch needed). Good for quick listening or scratch music under video.
                - `logic_inspect(path)` — reads a saved `.logicx` bundle's `ProjectInformation.plist` and `Alternatives/*/MetaData.plist` without opening Logic Pro (`tempo`, `key`, `scale`, `time_signature`, `sample_rate`, `tracks`, `audio_files`, `sampler_instruments`). Also summarizes `.mid` files.
                - `logic_open(path)` — opens `.logicx`, `.mid`, `.midi`, `.aif`, `.aiff`, `.wav`, `.caf`, `.mp3`, `.m4a`, or `.band` in Logic Pro in the background.
                - `logic_mixer(action?, channel?, position?, steps?, on?)` — virtual Mackie Control showing 8 channels at a time + master fader (`channel: 9`). Call with no `action` to read transport (`playing`, `recording`, `cycle`, `metronome`, `position`), channel strips (`name`, `value`, `fader`, `mute`, `solo`, `armed`, `selected`), and `master_fader`. Actions: `play`, `stop`, `record`, `rewind`, `forward`, `cycle`, `metronome`, `undo`, `save`, `next_channels`, `previous_channels`, `fader` (`position` `0`–`1`), `pan` (`steps` +/- right/left), `mute`, `solo`, `arm`, `select`.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Compose & Audition Music for Video or a Song Sketch
                1. Write a multi-track arrangement with `logic_write_midi` (use named tracks, `markers` for Verse/Chorus/Drop, `program` for General MIDI mockups, and `C3` = middle C).
                2. Render a fast audio draft with `logic_render_midi(path, output: "...wav")`.
                3. Check the MIDI summary or pass the `.wav` straight into `fcp_build_timeline` for scratch timing.
                4. When ready for Logic Pro's studio instruments, Session Players, or Mastering Assistant, call `logic_open(path)` so the user can assign instruments and bounce.

                ### Inspect an Existing Logic Project
                - Call `logic_inspect(path: "/path/Project.logicx")` to read tempo, key, scale, time signature, sample rate, track count, and referenced audio files without opening Logic Pro.

                ### Operate Transport & Mixer (Requires One-Time User Setup)
                1. One-time setup the user must perform in Logic Pro: choose **Logic Pro > Control Surfaces > Setup…**, click **New > Install**, add **Mackie Control**, and set **both Output Port and Input Port to `Kurbel Control`**.
                2. Call `logic_mixer()` with no arguments to inspect the current 8-channel bank and transport state.
                3. Use `next_channels` / `previous_channels` to bank to the right tracks, then adjust `fader`, `pan`, `mute`, or `solo`. Check `confirmed_by_logic` in the response.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Logic Pro keyboard shortcuts:
                - `Space` — Play / Stop
                - `R` — Record
                - `C` — Toggle Cycle
                - `K` — Toggle Metronome
                - `P` — Toggle Piano Roll Editor
                - `Q` — Quantize selected MIDI events
                - `A` — Show/Hide Automation
                - `X` — Toggle Mixer
                - `E` — Toggle Editors
                - `Y` — Toggle Sound Library
                - `I` — Toggle Inspector
                - `Cmd+B` — Open Bounce Project dialog
                - `Ctrl+B` — Bounce Selected Regions in Place
                - `Ctrl+Cmd+B` — Bounce Tracks in Place
                - `Shift+Cmd+D` — Create Track Stack (Folder or Summing)
                - `Option+K` — Open Key Commands window

                Exporting stems: **File > Export > Tracks as Audio Files** exports clean dry or processed stems for every track or summing stack.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Middle C is `C3` (MIDI 60), NOT `C4`**: Logic Pro labels MIDI 60 as `C3` (`C-2` = 0, `C1` = 36, `C3` = 60, `G8` = 127). Using scientific pitch notation puts every track an octave too low!
                - **General MIDI preview quality**: `logic_render_midi` uses macOS's built-in General MIDI synthesizer, which is much simpler than Logic Pro's native instruments. Use it for drafts, not final masters.
                - **`logic_inspect` is metadata only**: Apple's internal `ProjectData` binary is left untouched, so `logic_inspect` shows only last-saved plist metadata — not regions, plug-ins, automation, or live mixer settings.
                - **`logic_mixer` modifies the user's open project**: `record` creates a real recording and `save` overwrites the user's project. Only run `record` or destructive mixer actions when the user explicitly asked.
                - **Background launch dialogs**: `logic_open` opens behind other windows and may wait if Logic Pro prompts to download Sound Library content or shows an alert.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Logic Pro User Guide for Mac: https://support.apple.com/guide/logicpro/welcome/mac
                - Tracks area interface: https://support.apple.com/guide/logicpro/tracks-area-interface-lgcp0fc74906/mac
                - Mixer interface: https://support.apple.com/guide/logicpro/mixer-interface-lgcpe3bb7dc5/mac
                - Session Player Editor: https://support.apple.com/guide/logicpro/session-player-editor-interface-lgcpe9b19df5/mac
                - Stem Splitter: https://support.apple.com/guide/logicpro/extract-vocal-and-instrumental-stems-with-stem-splitter-lgcp16b71f08/mac
                - Mastering Assistant overview: https://support.apple.com/guide/logicpro/mastering-assistant-overview-lgcp97241270/mac
                - Key commands overview: https://support.apple.com/guide/logicpro/key-commands-overview-lgcpa3b0b973/mac
                - Control Surfaces Support Guide: https://support.apple.com/guide/controlsurfaces/welcome/mac
                """#
            ),
        ]
    )
}
