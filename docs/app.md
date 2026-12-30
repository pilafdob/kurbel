# The menu bar app

`Kurbel.app` hosts every connected agent. The command line tool inside it (`Contents/Helpers/kurbel`) is what Claude starts; it forwards messages over a private socket to the app.

## Parts

| Where | What |
|---|---|
| `Sources/BridgeHost` | Everything without windows, covered by tests: `Gate` (who may control what), `Identify` (who is asking), `Policy` (what the user chose), `AgentHost` (connections and history), `Crank` (the logo's geometry) |
| `Sources/BridgeApp` | `AppModel` takes a snapshot of the host for the views. `StatusMenu`, `ApprovalPanel`, `ActivityView`, `Footage`, and the settings panes show it |
| `Sources/BridgeCore/Relay.swift` | The tool's side of the connection. It reconnects when the app restarts |

The name is in `Product` (BridgeCore/Server.swift) and App/Info.plist, the version in `Server.version` and App/Info.plist. A test compares them.

## The gate

1. Agents start with the background tools and turn-taking. `screen_control_start` can only be granted for apps the user chose in Settings > Apps. None are chosen at first.
2. The request window names the app the agent runs in and who signed it, then the program that started it. The agent's own name and reason are quoted, with line breaks and invisible characters removed.
3. A yes counts for the apps in the request until the agent's program quits, also after it gives control back or reconnects. It is kept in memory only, for one run of the same program in the same app under the same name, and only for connections through our own tool. Ending control, disconnecting the agent, a no, Stop All or turning the app off clears it. ControlKit asks the gate again before every action. Silence for 50 seconds means no, and a refused program can't ask again for a minute.
4. Always Allow is remembered only when the app and the program are signed, the program isn't a script interpreter or shell, and the connection comes from our own signed tool.
5. Stop All ends screen control, denies open requests and blocks every tool until the user resumes. Background work that is already running, such as a render, finishes.

Actions that give agents more freedom need a real mouse or key event. Anything else, such as a press through VoiceOver or a script, needs Touch ID or the password.

Choices are kept in the login keychain. Another program can't read or forge them: macOS refuses to give our app an item that someone else wrote or changed, and the app then falls back to its defaults.

## Limits

- Software that runs under the same user account and wants to cheat can start a signed agent with its own instructions, or replace this app with another one signed on the same Mac. The gate protects against agents that go too far, not against malware.
- Another program can delete or spoil the saved choices. That turns background tools back on for all apps, and screen control off. Spoiled choices are reported under Needs Attention, deleted ones are not.
- Subagents of one Claude Code session share one connection, so a yes counts for all of them.
- The checks on mouse and key events trust what macOS reports about their origin.

## Restarts

When the app restarts, the tool introduces the client again. Calls that were running are answered with an error and never repeated. Screen control has to be approved again, unless Always Allow was chosen. If the app doesn't come back, calls wait 15 seconds and then say so.

A new agent session opens the app if it isn't running, unless the user quit it. Then the app stays closed until the user opens it, or it starts at login. Sessions that start meanwhile have no tools and tell the agent why; the tools appear once the app is open. Logging out, restarting the Mac, updates and force quitting don't count as quitting. The note is the file `kurbel.sock.quit` next to the socket.

## For developers

    lockf -k /tmp/creator-bridge-app.lock scripts/app.sh    # build, sign, check, install, restart
    BridgeApp --check-menu                                  # menu and windows without agents or saved settings
    BridgeApp --snapshots docs/screenshots                  # debug builds: draw all windows with invented agents
    BridgeApp --write-icon some.iconset                     # app icon at all sizes, used by scripts/app.sh
