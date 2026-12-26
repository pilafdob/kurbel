# Contributing

You need the apps you want to work on, Xcode, and for the live checks `python3` and `ffmpeg`. There are no other dependencies, and it should stay that way.

## Check your change

```sh
scripts/check.sh             # build, unit tests, then live checks against the real apps
scripts/check.sh motion      # only the live checks for Motion
KEEP=1 scripts/check.sh      # keep the files the checks create
```

The checks for the other apps are separate: `scripts/studio_check.py`, `scripts/blender_live_check.py` and `scripts/control_check.py`. The live checks in `check.sh` cover Final Cut Pro and Motion. They write to a new folder in Movies and delete it when everything passes. Quit Compressor first, because it refuses jobs while its window is open.

Run one tool without an AI, and watch what it does:

```sh
.build/debug/creator-bridge call motion_templates '{"query": "lower third"}' --local
tail -f ~/Library/Logs/Kurbel/bridge.log
```

## Where things are

| Folder | Holds |
|---|---|
| `Sources/BridgeCore` | the MCP server and the tools for Final Cut Pro, Motion, Compressor and Blender |
| `Sources/StudioKit` | tools for the other apps |
| `Sources/ControlKit` | work inside app windows |
| `Sources/BridgeHost` | who is connected, what they may do, requests |
| `Sources/BridgeApp` | the menu bar app |
| `plugin` | the skill for Claude Code, which the app carries and installs |
| `integrations/blender` | the add-on for a scene that is open in Blender |
| `docs/research.md` | what each app allows, and how we know |
| `docs/permissions.md` | how access to other apps works, and the rules for it |

## Rules a change has to keep

- Existing files are never overwritten.
- A library is read from a copy. Nothing is written to one while Final Cut Pro is open.
- Look for a way in the background before you use an app's window.
- Never ask for the "System & App Protection Override", and never tell people how to turn it on.
- An error says what went wrong and what to do next. The agent reads it, and often the person does too.
- Report success only when you've checked the result.

If you find out something new about an app, add it to `docs/research.md` with the app's version, and say whether you tested it or read it.

## Pull requests

What you send in is published under the MIT licence, or GPL-3.0 for the Blender add-on.

Say what changed and why, which checks you ran, and what you couldn't test. Use made-up projects and file names in examples and pictures. If an AI helped you, read and run its work before you send it.
