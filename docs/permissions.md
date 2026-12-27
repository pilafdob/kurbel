# How Kurbel gets access to other apps

Decided 26 December 2026 for macOS 27.3 and later. The rule: Kurbel never asks for "System & App Protection Override", and must be useful without any permission to control apps.

## The three layers
1. **Background tools.** Files, fcptool, Compressor, and each app's own scripting. No control permission. Scriptable apps ask once through Automation. Everything that can live here should.
2. **Chosen apps only, optional.** For what layer 1 can't do. macOS lets a person pick single apps for Kurbel to control ("Choose Apps"), each set to Ask First by default. Kurbel requests exactly the app a task needs, at that moment, after the person agreed in Kurbel.
3. **The agent's own computer use, optional.** Some agents, such as Claude in its desktop app, bring their own screen control with its own consent. Kurbel can't call it, but can hand out turns, so several agents don't work in the same window at once.

## Who asks, and how often
| Question | From | How often |
|---|---|---|
| May this agent control these apps? | Kurbel | Once per run of the agent's program, or once for good with Always Allow |
| May Kurbel control this app? | macOS 27.3 | Once per app if it is set to Always. With Ask First, macOS decides when to ask again |
| Screen Recording | macOS | Only after a click in Settings > Apps. Optional: without it, agents get the element list and use refs |
| Automation | macOS | Once per scriptable app: Pixelmator Pro, Keynote, Pages, Numbers |
| Desktop, Documents, Downloads, external and network drives | macOS | Once per place, when an agent names a file there. The question shows our reason from Info.plist |

A copy from the DMG is a new app to macOS after every update, so the macOS questions come back. Only a Developer ID certificate would change that.

## Rules for the code
- Don't ask for something before it is needed, and don't report an optional permission as a problem.
- Never pass kAXTrustedCheckTargetAllApplications, never prompt without kAXTrustedCheckOptionTargetBundleIdentifier, and never explain how to turn the override on. Filip decided on 27 December 2026: Kurbel may send people to that settings page for "Choose Apps" only, because macOS has no other place for it.
- Never request the assistive technology entitlement. Kurbel isn't assistive technology.
- Below macOS 27.3 only one broad switch exists, so layer 2 is not offered there.
- Check each target every time. AXIsProcessTrusted() is true when any one app is allowed, and results are advisory. kAXErrorAPIDisabled means not allowed.
- Input can be dropped silently for an app set to Ask First until the person answers. Confirm an effect; never report success because a call returned.

## Known and unknown
- Seen on this Mac (27.4), 27 December: a request for one app shows nothing until Kurbel is on the list; the log of `com.apple.accessibility.per-app-access` says `notEntitled`. Only assistive technology gets that first question. The user adds Kurbel with + and Choose Apps. After that, requests for further apps do bring up macOS's question.
- `Privacy_Accessibility` opens the page with "Choose Apps", `Privacy_AccessibilityApps` one for assistive technology only.
- An app set to Ask First reads as not allowed until a request reaches it, so the request has to be made. Access counts per app that was opened normally: one started by a terminal counts as the terminal.
- Final Cut Pro, chosen this way: reading, menus and buttons work. Mouse and key events pass macOS (`kTCCServicePostEventPerTarget`, allowed) and are ignored by the app, also in front.
- Seen on this Mac (27.4): the settings text "You can choose specific apps for this app to control instead", with Ask First and Always per app.
- So layer 2 has no dragging in Final Cut Pro. Private functions that others use for it are ruled out.
- Not tested: how often Ask First asks again, and whether one request that names several apps shows one question.
- macOS's log has microphone checks for Kurbel and Apple's fcptool. Kurbel needs no microphone, so it has no such entitlement or usage text.
- Apple has published no details yet on the assistive technology entitlement.

## Sources
- https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes (27.4 beta notes, read 27 December 2026: nothing about permissions)
- https://developer.apple.com/news?id=oqng0zjk says who may request the entitlements: backup apps and assistive technology
- https://developer.apple.com/videos/play/wwdc2019/701/ on when macOS asks about files
- AXUIElement.h in the macOS 27.3 SDK
- https://www.recall.ai/blog/ax-app-access
- https://github.com/bevry-vibes/macos-tcc
- https://www.clawmessenger.com/blog/macos-27-3-ai-agent-permissions
- https://github.com/mattias-arrelid/poltergeist/pull/52 and https://github.com/gootecks/S8-DJAY-BRIDGE/issues/248
