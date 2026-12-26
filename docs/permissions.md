# How Kurbel gets access to other apps

Decided 26 December 2026 for macOS 27.3 and later. The rule: Kurbel never asks for "System & App Protection Override", and must be useful without any permission to control apps.

## The three layers
1. **Background tools.** Files, fcptool, Compressor, and each app's own scripting. No control permission. Scriptable apps ask once through Automation. Everything that can live here should.
2. **Chosen apps only, optional.** For what layer 1 can't do. macOS lets a person pick single apps for Kurbel to control ("Choose Apps"), each set to Ask First by default. Kurbel requests exactly the app a task needs, at that moment, after the person agreed in Kurbel.
3. **The agent's own computer use, optional.** Some agents, such as Claude in its desktop app, bring their own screen control with its own consent. Kurbel can't call it, but can hand out turns, so several agents don't work in the same window at once.

## Rules for the code
- Never pass kAXTrustedCheckTargetAllApplications, never prompt without kAXTrustedCheckOptionTargetBundleIdentifier, and never send people to the override or explain how to turn it on.
- Never request the assistive technology entitlement. Kurbel isn't assistive technology.
- Below macOS 27.3 only one broad switch exists, so layer 2 is not offered there.
- Check each target every time. AXIsProcessTrusted() is true when any one app is allowed, and results are advisory. kAXErrorAPIDisabled means not allowed.
- Input can be dropped silently for an app set to Ask First until the person answers. Confirm an effect; never report success because a call returned.

## Known and unknown
- Seen on this Mac (27.4): the settings text "You can choose specific apps for this app to control instead", with Ask First and Always per app.
- Reported by other developers, untested here: chosen apps may refuse synthetic mouse input or accept it only after approval, and CGPreflightPostEventAccess() can be false although input arrives. Dragging in layer 2 is therefore unproven.
- Apple has published no details yet on the assistive technology entitlement.

## Sources
- https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes (the 27.4 beta notes list no further change)
- AXUIElement.h in the macOS 27.3 SDK
- https://www.recall.ai/blog/ax-app-access
- https://github.com/bevry-vibes/macos-tcc
- https://www.clawmessenger.com/blog/macos-27-3-ai-agent-permissions
- https://github.com/mattias-arrelid/poltergeist/pull/52 and https://github.com/gootecks/S8-DJAY-BRIDGE/issues/248
