# What the apps allow

Tested on 26 December 2026 with macOS 27.4, Final Cut Pro 13.0.1, Motion 7.0, Compressor 6.0. "Tested" means tried on
this Mac. "Reported" comes from the web and has not been checked here.

## Final Cut Pro
- `Contents/MacOS/fcptool` creates, inspects, imports and exports libraries without opening the app. Tested. Apple does
  not document it, so any update may change it.
- It needs absolute paths, takes 6 to 14 s per call, and fails with "Library permissions error" when two calls use one
  library. It is reported to rewrite libraries it opens, so we read from a copy.
- FCPXML 1.13 to 1.15. We write 1.13 for compatibility. Clip times count from the media's own timecode.
- An import drops what it cannot place and mostly says so: unknown effects as warnings, unknown effect parameters only in
  its log (we turn those into warnings), transitions without enough footage as "unexpected value" (we check first).
- AppleScript is read-only. No way to render a timeline without the app was found: Compressor's command line rejects
  .fcpxml and .fcpxmld (tested).
- Rendering works through File > Share with Kurbel as a custom share destination (`fcp_share`, tested 27 December 2026):
  https://developer.apple.com/documentation/professional-video-applications/receiving-media-and-data-through-a-custom-share-destination.md

### Exporting with File > Share (tested)
- The Share menu is off while another app is in front, or while a library and not a project is chosen.
- A `.fcpxdest` file is a keyed archive of one destination; opening it adds it, named after the file. Kurbel makes its own from
  `DefaultDestinations.plist` in the app. The receiving app is named by its path. It must have `com.apple.proapps.MediaAssetProtocol` in Info.plist.
- Even then Final Cut Pro shows a save panel, until the app is chosen again under Action in the export window. `fcp_share` does that each time.
- The save panel is drawn by another process, so its buttons can't be reached with access to Final Cut Pro alone.
- Then Final Cut Pro sends `make` and `get location info`, and writes the movie. Its closing `open` event was not seen, so the file is watched instead.
- Pitfall: the Apple menu's recent items can hold an entry with the same name as the destination.

### What FCPXML needs (tested by importing and exporting again)
- Effect uids: Motion templates are `.../` plus the path below `METemplates`, `PETemplates` or `Templates` in the app;
  the user's own are `~/` plus the path below `~/Movies/Motion Templates.localized`. Built-in ones are `FxPlug:` plus the
  id in Filters.bundle, audio presets their file name, audio units `AudioUnit: 0x` plus type, subtype and maker in hex.
- Parameters are found only by `key`, never by name. For templates the key is `9999`, then the ids of the objects from
  the top down, then the ids of the parameter. In between, filters add `3`, behaviours `4`, text styles `5`, widgets of a
  rig `100`, particle cells `300`. No key was found for masks and 3D text materials.
- Exporting a clip with a fresh effect lists the parameters of built-in effects, with their keys and defaults.
- Color Adjustments assumes HLG unless `Control Range` (key 19) is 0, which is SDR.
- `timeMap` times and values both count from the media's timecode. Times counted from zero import as an empty gap.
- Connected storylines count their clips from zero; everything else counts in the parent's own time.
- On clips, only the main role survives (`Voice`, not `Voice.Anna`). On `audio-channel-source` and titles both do.
- The project duration includes connected clips that run past the end. An odd frame of a transition goes before the cut.
- `XMLDocument` drops the `>` of a DOCTYPE without a line break after it, which its own output lacks. We write that line.

### Not tested yet
Checked in the open app on 26 December 2026: `open_in_app` works for a new and an open library, and an open library is protected unless `user_asked` is set. Final Cut Pro waits with the import while a welcome screen, advert or question is showing. Titles, fades, speed, keyframes, markers, order and effects of a built and edited timeline looked as requested. Seen in still frames, not in playback, and without listening to the sound.
With computer use on the background window, clicks, selection, playhead moves and menus worked. Three timeline drags did nothing. File > Share was refused by Claude's computer use.
Many effect sliders are stored as 0 to 1 and shown as 0 to 100. Final Cut Pro cuts larger values off without a warning.

The test, for repeating it. Handing a file to the open app (`fcp_import` with `open_in_app`). With a person at the Mac and Final Cut Pro open:
1. Build a small FCPXML with `fcp_build_timeline`, then call `fcp_import` with `open_in_app: true` and a `new_library`.
   Expected: no dialog, the library opens with the project, and `fcp_timeline_read` shows it.
2. Leave that library open, make an edited version, and import it with `existing_library` without `user_asked`.
   Expected: refused, because the library is open (this checks the `lsof` route).
3. The same with `user_asked: true`. Expected: the new project appears beside the old one, without a dialog.

### Pictures and titles in an export (measured on 27 December 2026)
- `adjust-conform` is kept in the library but not drawn: fill and none look like fit, with fcptool and with the app's own import. Kurbel writes a scale instead.
- Title points count for a frame of 1080 lines and grow with the frame height. Basic Title has the baseline of its first line in the middle and never wraps.
- Drafts and exported frames of a test chart, with both of these, looked the same side by side.

### What the drafts of `preview_frames` prove
The live check compares drafts of a timeline that Final Cut Pro stored with the source footage, so times, speed and
position are right as we understand FCPXML. Size, position and titles were compared with an export, see above; colours and effects were not.

## Motion
- No scripting. Documents are XML ("OZML"). Editing existing values and rendering works (tested); apart from a 2010
  Apple guide the format is undocumented, so we never invent structure. The one exception is position, scale, rotation and
  opacity: newer documents leave them out at their default, and all shipped documents write them alike.
- Tested by rendering: keyframes, moving and copying objects, pictures and movies in drop zones.
- Object times are project times. Keyframe times count from the object's `offset`. `out` is the last frame shown. Documents
  below version 5 count frames, later ones write value, scale, flags and epoch.
- A document in `~/Movies/Motion Templates.localized/Titles.localized/Kurbel/Name/Name.moti` works in Final Cut Pro at once
  (tested with fcptool), also with newly published parameters. A project (.motn) works as a generator.
  https://developer.apple.com/library/mac/documentation/AppleApplications/Conceptual/motion_XML_guide/Overview/Overview.html
- Text is stored in two ways. Old documents also list every character; newer ones keep text inside a parameter.
- A title template (.moti) renders once it is saved as .motn.

## Compressor's command line
- Writes only to ~/Movies and ~/Desktop. Source must be a `file://` URL that is not percent-encoded.
- Refuses jobs while the Compressor app is open.
- A helper app runs the jobs. Every few seconds it checks for a running app with Compressor's bundle ID, and quits when
  two checks find none, even with work queued. Two such restarts fail a job with "2x job controller down". Polling with
  `-monitor` provokes this. Found by reading the helper's code and confirmed by watching it.
- Shipped setting files are traps. `YouTubeUpToHD` limits the size to 720p. `apcn`, `apch`, `ap4h` and `apco` are placeholders for Final Cut Pro ("EUSSEncoder") that never start. `Original` and `proRes422Name` work, so `RenderSetting` builds all presets from those two.
- Converted movies are copied into place in pieces, without a work file beside them. Done means unchanged for a second and playable.
- Submitting a job hung once, right after an earlier job had ended. Kurbel gives up after 20 seconds and tries once more if no job was made.
- Our answer: keep one paused Compressor process alive per render, read progress from the output file, one render at
  a time. See `Compressor.hold` in Sources/BridgeCore/Render.swift.

## Other apps, suggested order
1. **Pixelmator Pro**: large AppleScript dictionary (tested: 3,197 lines), and it makes stills and titles for video.
2. **Logic Pro**: no dictionary. Reported routes are MIDI files, Mackie Control emulation and Accessibility. Two active
   Swift servers exist: https://github.com/MongLong0214/logic-pro-mcp and https://github.com/koltyj/logic-pro-mcp
3. **Keynote, Pages, Numbers**: Apple announced its own MCP support (beta), so use that rather than build one.
   https://www.apple.com/newsroom/2026/10/apple-creator-studio-adds-powerful-new-ai-features-and-even-more-creative-tools/

## Similar projects
- https://github.com/DareDev256/fcp-mcp-server (Python, FCPXML editing, active)
- https://github.com/teemukinos/creator-studio-mcp (TypeScript, all apps, menus and AppleScript)
- SpliceKit injects code into a modified Final Cut Pro. Powerful, but it disables the app's sandbox, so we avoid it.
- No dedicated Motion server was found. That is our clearest gap to fill.
