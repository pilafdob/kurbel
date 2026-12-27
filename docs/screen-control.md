# Screen control

How several agents can work in app windows at once, what has been tested, and what has not.
Permissions are decided in [permissions.md](permissions.md).

## Two ways to work in a window
1. **Recommended: the agent's own computer use, with turns.** The agent calls `turn_take`, works with its own tools, then
   calls `turn_release`. Needs no permission for Kurbel. Turns are an agreement between agents: they cannot stop one that does not ask.
2. **Optional: chosen apps.** The `screen_*` tools, for apps the user picked one by one in macOS. They work through menus, buttons,
   lists and text fields. Simulated clicks, keys and drags are a last resort that Final Cut Pro ignores.

## How it works
| Part | Job |
|---|---|
| `Arbiter` | Turns, the queue for each app, stopping, and who changed which window |
| `Engine` | Looks, element refs, checks before acting, and what changed afterwards |
| `Gesture` | The single steps of a click or drag, and the way back when a drag is interrupted |
| `Mechanism` | The one place that reads elements and delivers input. `ChosenApps` is the real one |

- Actions in one app never overlap. Different apps run in parallel. The agent served least recently goes first.
- Coordinates belong to the agent's latest picture. They are refused once another agent changed the window, or the spot looks different.
- Refs are checked again before use and must still name the same thing.
- Pictures need Screen Recording, which is optional. Without it, agents get the element list and use refs; coordinates are refused, and effects are reported as unknown.
- Password fields, quitting apps, and apps the user did not choose are refused.
- An interrupted drag goes back to its start and lets go there.
- An answer reports the effect that was seen. That a call returned proves nothing.

## What is tested
`python3 scripts/control_check.py self` takes under a minute and needs no permission. It also works on a locked screen.

It runs the real engine and tools for several MCP clients, with three windows of our own test app. The test app turns each step
into a real AppKit event in its own queue, and reads and presses its own elements. Results come from the app's own log.
The connection exists only in development builds, and each side checks the other's signature. None of it is part of Kurbel.

**This proves**, inside the test app:
- Coordinates and refs reach the right element; clicks, double clicks, modifiers, right clicks and typing arrive complete.
- Drags work between tracks, along a path, with alt, and in an app's own nested tracking loop.
- Eight agents in two windows: 20 drags and 9 words arrived exactly, none mixed.
- Old coordinates are refused, and turns are kept and passed on.
- Stop All, disconnecting, and ending access halfway through a drag put the clip back and leave no button pressed.

**This does not prove:**
- That a real app reacts as the test app does. Final Cut Pro doesn't: see below.
- Scrolling through the event queue, since a wheel event has to be handed to the view directly.

## Tried in Final Cut Pro 13.0.1, macOS 27.4, 27 December 2026
| Works | Ignored by the app |
|---|---|
| Pictures of the window, also on another desktop | Clicks as events, in front or behind |
| The list of elements, once the window was on the current desktop | Keys as events |
| Menus: listing and choosing commands | |
| Pressing buttons and disclosure triangles, choosing from pop-up menus | |
| Selecting rows, opening projects, Return as a dialog's own button | Buttons in save panels, which belong to another process |

So `Direct.swift` comes first: it selects rows, opens items, scrolls by scroll bar, turns shortcuts into menu commands, and
presses a dialog's own buttons for Return and Escape.

## Found on the way
- **Drag and drop between views or apps does not work with events sent to one app.** The system runs such drags with the real cursor:
  ours started and ended without a drop. `screen_drag` is for things an app moves itself, such as clips on its timeline.
- **A window that is not in front may ignore the first click.** That is AppKit's default, unless a view asks for such clicks.
  Even if macOS lets the events through, a background timeline may not react. The engine then reports no effect.
- Custom views often report "not enabled" although they work, so only real controls are treated as disabled.
- Pressing an element can answer "failed" although it worked, and asking for the focus can do nothing without an error.
