<p align="center"><img src="assets/logo.svg" alt="Kurbel logo: a hand crank with a white handle" width="96" height="96"></p>

<h1 align="center">Kurbel</h1>

<p align="center">
  <strong>Lets Claude and other AI agents work in Final Cut Pro, Motion and other creative apps on your Mac.</strong><br>
  They edit timelines, animate titles in Motion's format and export finished movies,<br>
  mostly in the background, while you do something else.
</p>

<p align="center">
  <img alt="Version 0.4.0, in development" src="https://img.shields.io/badge/version-0.4.0%20in%20development-f5508f">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-lightgrey">
  <img alt="Set up for Claude Code" src="https://img.shields.io/badge/set%20up%20for-Claude%20Code-555">
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> · <a href="#what-works-today">What works</a> · <a href="#what-agents-may-touch">Control</a> · <a href="#privacy">Privacy</a> · <a href="https://pilafdob.github.io/kurbel/">Website</a>
</p>

<p align="center">
  <img src="assets/demo.gif" alt="The request: Let the sun go down. As the crank turns, a flat drawing of a harbour, titled August, goes from day to night: the sun sinks into the sea, the sky turns from blue to pink to nearly black, and the lamp in the lighthouse comes on." width="760">
</p>

<sub>The pictures are real. An agent drew the harbour in Pixelmator Pro, set the sunset as keyframes in a Motion project and rendered it, all through Kurbel. The crank is drawn, and the waiting time is cut.</sub>

Kurbel is German for the hand crank on early film cameras.

### Why Kurbel?

- You get files you can keep working on. A timeline arrives as a normal Final Cut library, a title as a Motion project.
- It knows Motion. Agents can search its templates, read what's inside a project, set keyframes and change text, colours and media.
- Agents see what they made. After a render they get frames back as pictures and can correct themselves.
- Nearly everything works without permission to control your other apps. Only exporting from Final Cut Pro needs it, for that one app.

## Quick start

You need:

- macOS 15 or later. Only macOS 27.4 has been tried.
- The apps you want to use. [What works today](#what-works-today) names the versions.
- [Claude Code](https://code.claude.com/docs/en/overview). Other apps that speak MCP are untested.

### Download

1. Download [Kurbel.dmg](https://github.com/pilafdob/kurbel/releases/latest/download/Kurbel.dmg), for Macs with Apple silicon. Open it and drag Kurbel to Applications.
2. Open Kurbel. macOS blocks it the first time, because it has no paid Apple certificate and Apple hasn't checked it.
3. If you trust it, go to System Settings > Privacy & Security, scroll down and click **Open Anyway**. No other security setting has to change.
4. Kurbel appears in the menu bar and welcomes you. Click **Install in Claude Code** there, or later in Settings > Connect. That installs a skill, which teaches Claude how to work with Kurbel, together with the tools.

Start a new Claude Code session and ask: "Which of my creative apps can you work with?"

To let agents export finished movies from Final Cut Pro, turn on Screen Control for it in Kurbel's Settings > Apps. Kurbel then shows you how to choose it in macOS.

You can also build it yourself. Then macOS doesn't block it, and it keeps its permissions after an update. That needs Xcode with Swift 6 and an Apple Development certificate: add your Apple Account in Xcode's settings and create one there.

### Let Claude Code build it

```text
Install Kurbel on this Mac for me: https://github.com/pilafdob/kurbel

1. Check that this Mac has macOS 15 or later and Swift 6 or later (swift --version).
2. Run "security find-identity -v -p codesigning" and look for an "Apple Development" certificate. If there is none, help me make one in Xcode's settings, and wait until I'm done.
3. Clone the repository somewhere you're allowed to write. Read README.md, scripts/app.sh and scripts/install_staged.py, tell me what the scripts do, and ask if you may run them.
4. After my yes, run scripts/app.sh. It puts Kurbel in the Applications folder of my home folder and opens it.
5. Ask me to open Kurbel's Settings > Connect and click "Install in Claude Code", and wait until I'm done.
6. Ask me to start a new session, call the status tool there and tell me which of my apps it found.

Don't use sudo and don't change any security setting. If a step fails, show me the error first.
```

### Or build it yourself

```sh
git clone https://github.com/pilafdob/kurbel.git
cd kurbel
scripts/app.sh
```

`scripts/app.sh` builds and signs the app, puts it in `~/Applications` and opens it. If Kurbel is already there, the old copy is kept in `~/Library/Application Support/Kurbel/Backups`.

Then connect it as in step 4 above.

### Updates

Kurbel looks for a new version once a day and shows it in Settings > General, with its notes. When you click **Install and Restart**, it replaces itself with the new version.

- **From the DMG:** it downloads the new DMG and compares it with the checksum GitHub lists. To macOS every version is then a new app, so it asks for permissions again, and you choose the apps for screen control again.
- **Built yourself:** your Mac builds the source of the release with your certificate. The permissions stay, and the old copy is kept.

If the skill in Claude Code is older than the app, Kurbel tells you, and one click updates it.

### Without the app

You can leave the app out. Then you get the tools for Final Cut Pro, Motion, Compressor and Blender, and no menu.

```sh
swift build -c release
claude mcp add kurbel -- "$PWD/.build/release/creator-bridge" serve
```

## What works today

| App | Tried with the real app | Built, but not tried yet | Not there |
|---|---|---|---|
| **Final Cut Pro** 13.0.1 | New timelines with clips, titles, sound, transitions, effects, fades and captions. Trimming, moving, splitting and replacing clips in a copy of a timeline. A rough picture of a timeline without opening the app. Handing an edit to Final Cut Pro while it's open. Exporting the finished movie in ProRes, with effects and titles. | | Dragging in Final Cut Pro's own timeline. |
| **Motion** 7.0 and **Compressor** 6.0 | Changing text and colours, keyframes, copying and removing objects, pictures and movies in drop zones. Your own titles for Final Cut Pro. Rendering to H.264 and ProRes. | | Curved keyframes. New layers inside Motion: they come from a template or from Pixelmator Pro. Two renders at once, or any while Compressor is open. |
| **Pixelmator Pro** 5.0 | Layers, text, colour adjustments and effects. Removing a background, reading QR codes. Export to PNG, JPEG, PSD and Motion. | Finding a face in a photo. | |
| **Logic Pro** 13.0.1 | Writing music as MIDI, reading it, and turning it into sound with the Mac's own instruments. Reading the tempo, key and tracks of Logic projects. | Opening files in Logic Pro and moving its mixer. | |
| **Blender** 5.3.1 | Reading a scene, adding and changing objects, full renders with Cycles and EEVEE, export to GLB, glTF, USD, FBX, OBJ and STL. | | |
| **Keynote, Pages, Numbers** | Export: slides as pictures or an H.264 movie, a Pages text as PDF, a table as Excel. | The other export formats. For editing, Kurbel points your agent to Apple's own server for these apps. | |
| **Affinity** | | Opening a copy, and finding Affinity's own server for agents. | |
| **Using app windows** | Menus, buttons, lists and dialogs in Final Cut Pro. Taking turns when several agents want the same window. | The same in the other apps. | Simulated clicks and drags in Final Cut Pro, which ignores them. |

Much of the Final Cut part relies on a command line tool inside the app that Apple doesn't document. An update can break it.

### A timeline from a list of files

> Three seconds of the camera clip, then the still for two, then two seconds of the other clip. Put "Hello & welcome" over the start and "On the still" over the picture. Music underneath, quiet.

<img src="assets/timeline.svg" alt="Drawing of a seven-second timeline. Titles: Hello and welcome from 0.5 to 2.5 seconds, On the still from 3.5 to 4.5. Video: camera clip for 3 seconds, a still for 2, another clip for 2. Music for the first 6 seconds." width="760">

<sub>A drawing to scale, not a screenshot. The numbers come from the project's test edit. Final Cut Pro accepted it and, when asked, gave back the same lengths: 3, 2 and 2 seconds.</sub>

### Things to ask

- "Find me a lower third in Motion, put my name in it and render five seconds."
- "Make a vertical timeline from the clips in this folder, two seconds each, with this song underneath."
- "Cut the first two seconds off the interview and put a cross dissolve before the outro."
- "Let the title slide in from the left over half a second."
- "Remove the background from this photo and save it as a PNG."
- "Make a vertical reel from these clips with three short titles, export it and show me a few frames."

### Tools

| For | Tools |
|---|---|
| Final Cut Pro | `fcp_build_timeline`, `fcp_timeline_read`, `fcp_timeline_edit`, `fcp_effects`, `fcp_validate`, `fcp_import`, `fcp_library_inspect`, `fcp_library_export`, and `fcp_share` to export a finished movie, once you agree |
| Motion | `motion_templates`, `motion_inspect`, `motion_edit` |
| Rendering and checking | `render`, `render_status`, `preview_frames`, `media_probe` |
| Pixelmator Pro | `pixelmator_open`, `pixelmator_inspect`, `pixelmator_edit`, `pixelmator_reference`, `pixelmator_preview`, `pixelmator_export`, `pixelmator_close` |
| Logic Pro | `logic_write_midi`, `logic_render_midi`, `logic_inspect`, `logic_open`, `logic_mixer` |
| Blender | `blender_status`, `blender_inspect`, `blender_reference`, `blender_edit`, `blender_export`, `blender_render`, `blender_preview` |
| Keynote, Pages, Numbers | `iwork_servers`, `keynote_export`, `pages_export`, `numbers_export` |
| Affinity | `affinity_servers`, `affinity_open_copy` |
| Several agents at once | `turn_take`, `turn_extend`, `turn_release`, `turn_list` |
| App windows | `screen_control_start`, and more tools once you agree |
| Help | `status`, `app_guide`, and `craft_context` for good practice in directing, editing, formats, colour, sound and 3D |

Agents work on Blender files without its window. To let them into the scene you have open, install the add-on in `integrations/blender`.

## What agents may touch

**Your files.** Results are new files, and a name that's taken is refused. Libraries, designs and presentations are opened as copies. There are exceptions: `fcp_import` can add a timeline to a library you already have, while Final Cut Pro is closed. `blender_edit` can change the scene you have open, and `logic_mixer` works on the open project. The agent is told to do this only when you ask for it. That is an instruction and not a lock, so keep a backup.

**Your apps.** Kurbel works without permission to control other apps. For some, such as Pixelmator Pro, macOS asks once whether Kurbel may send them commands. You can turn off each app in Kurbel's menu.

**App windows.** Using an app's menus, buttons and dialogs is optional and needs macOS 27.3. It's off until you choose a single app for it. Exporting from Final Cut Pro needs it. macOS keeps that choice on the page called "System & App Protection Override". You click **Choose Apps** there; Kurbel never asks for the override itself, which would let it control your whole Mac.

**Final Cut Pro's Share menu.** The first export adds an entry called "Kurbel Movie". You can use it too: those movies go to `~/Movies/Kurbel Exports`. To remove it, delete it in Final Cut Pro > Settings > Destinations.

**Your yes.** Your AI app asks before it uses a tool. Claude Code, for example, does so unless you've allowed it. Before an agent may use the windows of an app you chose, Kurbel asks you too: which agent, which app and why. You allow it until that agent quits, always allow that agent, or deny it.

**What you see.** A glowing pink border marks the app an agent is working in, if it uses Kurbel's tools for open apps or takes a turn there. You can switch the border off in Settings.

**Stop.** "Stop All Agents" in the menu ends window control and refuses new work until you resume. A render that is already running may finish.

## Privacy

Kurbel collects nothing. It goes online only for updates: once a day it asks GitHub for the newest version, which you can turn off in Settings, and it downloads one only when you click. GitHub sees your IP address, as with any visit. Your agent goes online too: file names, title text and pictures that it reads through these tools go to the company behind it, under your account with them.

A log of commands, file paths and timings stays on your Mac in `~/Library/Logs/Kurbel`. You can delete it at any time.

## How it works

```
Claude Code
  └─ kurbel, a small helper
       └─ Kurbel in the menu bar: your choices, requests, Stop
            ├─ files: Motion documents, FCPXML, MIDI
            ├─ command line tools inside Final Cut Pro, Compressor and Blender
            ├─ scripting in Pixelmator Pro, Keynote, Pages and Numbers
            └─ menus and buttons in apps you chose, such as File > Share in Final Cut Pro
```

Compressor makes one movie at a time. The four-second sunset above took 11 to 15 seconds on the Mac this was built on. What we learned about each app, including the traps, is in [docs/research.md](docs/research.md).

## Who makes it

I'm Filip. I make Kurbel with the help of AI.

## Help

Something broken? [Open an issue](https://github.com/pilafdob/kurbel/issues). Found a security problem? Report it privately, as described in [SECURITY.md](SECURITY.md). Want to change something? Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

Kurbel is [MIT licensed](LICENSE). The optional Blender add-on in `integrations/blender` is under GPL-3.0, because it follows the design of [mcp-for-blender](https://github.com/ahujasid/mcp-for-blender).

## Unofficial

Kurbel is an independent project. It isn't made, approved or supported by Apple, Anthropic or the makers of the other apps. Final Cut Pro, Motion, Compressor, Logic Pro, Pixelmator Pro, Keynote, Pages, Numbers, Xcode and Mac are trademarks of Apple Inc. Claude is a trademark of Anthropic. Blender and Affinity belong to their owners.
