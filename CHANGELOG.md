# Changelog

Versions follow [semantic versioning](https://semver.org). Until 1.0, a minor version may change tools.
The version number lives in `App/Info.plist`, `Sources/BridgeCore/Server.swift` and `plugin/.claude-plugin/plugin.json`; tests keep them equal; each release has a Git tag such as `v0.3.1`.

## Unreleased

## 0.3.1 (26 December 2026)
- A ready-made app: Kurbel.dmg, for Macs with Apple silicon. It has no paid Apple certificate, so the first time you allow it in System Settings > Privacy & Security
- A copy from the DMG updates itself from the DMG of the next release. A copy you built is still built from the source
- The skill finds Kurbel in either Applications folder

## 0.3.0 (26 December 2026)
- Updates: Kurbel looks for a new release on GitHub once a day, shows what's new, and installs it when you click. You can turn the daily check off
- A skill for Claude Code. Settings > Connect installs, updates and removes it, together with the tools
- `craft_context`: 29 short references on directing, editing, formats, colour, sound, motion and 3D, filtered to the task at hand
- A glowing pink border shows which app an agent is working in. It can be turned off in Settings
- Fixed: H.264 renders were always shrunk to 720p, and the ProRes presets never started. Every preset now keeps the size, frame rate and sound of the source
- Fixed: a render could be reported as finished a moment too early, and a render started right after another could hang
- Motion documents that Pixelmator Pro exports as a folder can be opened
- Fixed: effect values outside their range were silently cut off by Final Cut Pro. Kurbel now refuses them and suggests the right number
- Handing an edit to an open Final Cut Pro waits until the project has arrived, and says so when a window is in the way
- Motion: `motion_edit` sets keyframes, moves, copies and removes objects, fills drop zones, sets and publishes parameters, and installs templates for Final Cut Pro in a Kurbel category
- `preview_frames` draws a draft of a Final Cut Pro timeline without the app and lists what is missing from it
- Final Cut Pro: `fcp_import` can hand a file to the open app (`open_in_app`)
- Fixed: a Motion document that had been edited twice could no longer be rendered
- MIT licence; GPL-3.0 for the optional Blender add-on
- Screen control engine tested with real clicks, drags and typing inside our own test app (`scripts/control_check.py self`). Input to other apps is still unproven and marked experimental
- Screen control no longer refuses custom views, such as a timeline, that report themselves as not enabled, and never types when a field did not take the focus
- Final Cut Pro: `fcp_timeline_read` shows a timeline clip by clip, and `fcp_timeline_edit` trims, moves, splits, inserts, deletes, connects, replaces and retimes clips, changes titles, and saves the result as a new project
- Final Cut Pro: `fcp_build_timeline` now also makes transitions, effects, fades, keyframes, connected clips, captions and markers; `fcp_effects` lists what is installed, with its parameters
- Menu bar app: Activity and Settings windows, a separate window for screen control requests, a shorter menu, and the crank as app and menu bar icon
- Website and GitHub page

## 0.2.0 (26 December 2026)
- Background tools for Final Cut Pro, Motion, Compressor, Pixelmator Pro, Logic Pro, Keynote, Pages, Numbers, Blender and Affinity
- Menu bar app with connected agents, approvals and Stop All
- Turn-taking for several agents working in the same app
