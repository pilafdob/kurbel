import AppKit
import BridgeCore
import Foundation

/// Sharing apps between agents, and operating their windows.
public enum ControlTools {
    private static let engine = Engine(screen: MacScreen(), mechanism: ChosenApps()) { _, app in isAllowed(app) }

    /// The Creator Studio apps, whichever edition is installed, and the test app.
    private static let creativeApps = Set(CreatorApp.allCases.map(\.rawValue) + CreatorApp.allCases.compactMap { $0.url.flatMap { Bundle(url: $0)?.bundleIdentifier } }
        + ["local.creator-bridge.fixture"])

    /// Which apps, by bundle id, may be operated at all.
    public static var isAllowed: (String) -> Bool = { creativeApps.contains($0) }

    /// Which apps this one agent may operate. The app must set it: the user's yes counts for one agent and the apps it named.
    public static var isAllowedForSession: (_ session: String, _ bundleID: String) -> Bool {
        get { engine.isAllowed }
        set { engine.isAllowed = { newValue($0, $1) && isAllowed($1) } }
    }

    /// Lets go of everything an agent holds, turns included. Must be called for every agent that disconnects, whether or
    /// not it had screen control.
    public static func end(session: String) { engine.end(session) }

    /// Stops every action, also halfway, ends all turns, and refuses new ones until `resume()`.
    public static func stopAll() { engine.arbiter.stop() }
    public static func resume() { engine.arbiter.resume() }
    public static var isStopped: Bool { engine.arbiter.isStopped }

    /// An app that an agent is working in now, or one window of it.
    public struct Occupied: Hashable {
        public let bundleID: String, window: CGWindowID?
        public init(bundleID: String, window: CGWindowID? = nil) { self.bundleID = bundleID; self.window = window }
    }
    public static var occupied: Set<Occupied> {
        let now = engine.arbiter.occupied
        let acting = now.apps.compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }.map { Occupied(bundleID: $0) }
        return Set(now.places.map { Occupied(bundleID: $0.app, window: $0.window) } + acting)
    }

    /// For every agent, without any permission. They only hand out turns.
    public static let coordination: [Tool] = coordination(engine)
    /// For agents the user allowed to operate apps.
    public static let all: [Tool] = control(engine)

    static func coordination(_ engine: Engine) -> [Tool] {
        let app = Schema.field("string", "Running app, by name or bundle id")
        let window = Schema.field("integer", "macOS window number, to share the app with agents in its other windows. Leave out for the whole app")
        let seconds = Schema.field("number", "How long you need, 5 to 300 (default 60)")
        return [
            Tool(name: "turn_take", description: """
                The recommended way to work in app windows: use your own computer use, and take a turn with this tool first. Several agents may be working on this Mac, \
                and only turns keep them from disturbing each other. A turn does not give you access to the app and does not stop anyone by force: it works because every agent asks first. \
                If it is not your turn, do not act there. The tools named after an app work in files and need no turn.
                """, schema: Schema.object(["app": app, "window": window, "seconds": seconds, "wait": Schema.field("number", "Wait in line up to this many seconds, at most 45 (default 0)"),
                                            "task": Schema.field("string", "A few words on what you are doing, for the other agents")], required: ["app"]), readOnly: false, run: engine.takeTurn),
            Tool(name: "turn_extend", description: "Keep your turn longer. Do this before it runs out; afterwards another agent may already be working there.",
                 schema: Schema.object(["app": app, "window": window, "seconds": seconds], required: ["app"]), readOnly: false, run: engine.extendTurn),
            Tool(name: "turn_release", description: "Give your turn back. Do it as soon as you are done, or while you do something else.",
                 schema: Schema.object(["app": app, "window": window], required: ["app"]), readOnly: false, run: engine.releaseTurn),
            Tool(name: "turn_list", description: "Shows who has a turn, for how much longer, and how many agents wait.", schema: Schema.object([:]), readOnly: true, run: engine.listTurns),
        ]
    }

    static func control(_ engine: Engine) -> [Tool] {
        let window = Schema.field("integer", "Window id from screen_apps"), ref = Schema.field("string", "Element, such as e12, from screen_look or screen_find")
        func point(_ about: String) -> JSON { Schema.array(["type": "number"], about + " [x, y] in the latest picture of the window") }
        let modifiers = Schema.array(["type": "string", "enum": Modifier.allCases.map(\.rawValue)], "Keys held down meanwhile")
        let app = Schema.field("string", "App name, bundle id or pid")

        func tool(_ name: String, _ about: String, _ fields: JSON, _ required: [String], readOnly: Bool, _ run: @escaping (Arguments) throws -> [JSON]) -> Tool {
            Tool(name: "screen_" + name, description: about, schema: Schema.object(fields, required: required), readOnly: readOnly, run: run)
        }
        // Tested in Final Cut Pro (docs/screen-control.md). Other apps can differ, so every answer reports the effect that was seen.
        let checked = " Trust only the 'effect' in the answer, and look."
        let events = " Works in few apps: Final Cut Pro ignores simulated mouse input."
        func action(_ kind: String, _ about: String, _ fields: JSON, _ required: [String]) -> Tool {
            tool(kind, about + checked, fields, required, readOnly: false) { try engine.act([(kind, $0)], session: $0.session) }
        }
        return [
            tool("apps", "Lists the running apps the user chose for you, and their windows. This is an optional extra: if you have your own computer use, prefer that together with turn_take.", [:], [], readOnly: true, engine.list),
            tool("look", "Shows a window, also when it is behind others: a picture, and its elements with refs. Without the optional Screen Recording permission there is no picture; then use refs, as coordinates are refused. Coordinates in other tools are pixels of this picture. If a tool says that the window changed, look again.",
                 ["window": window, "image": Schema.field("boolean", "false for the element list only"), "elements": Schema.field("boolean", "false for the picture only"),
                  "zoom": Schema.array(["type": "number"], "[x, y, width, height]: show only this part, enlarged")], ["window"], readOnly: true, engine.look),
            tool("find", "Finds elements in a window by name, kind or value.", ["window": window, "query": Schema.field("string", "Text to look for")], ["window", "query"], readOnly: true, engine.find),
            tool("wait", "Waits until a window changes, or until a text appears or is gone.",
                 ["window": window, "text": Schema.field("string", "Wait for this text"), "text_gone": Schema.field("string", "Wait until this text is gone"),
                  "seconds": Schema.field("number", "At most this long, up to 30 (default 10)")], ["window"], readOnly: true, engine.wait),
            tool("menus", "Lists the menus of an app, or the commands in one.", ["app": app, "path": Schema.array(["type": "string"], "Menu and submenu; leave out for the menu bar")], ["app"], readOnly: true, engine.menus),
            action("click", "Presses a button, or selects a row or clip. Use refs. Empty canvas, such as a timeline, usually does not react; use menus and the tools named after the app there.",
                   ["window": window, "ref": ref, "at": point("Point"), "button": ["type": "string", "enum": Button.allCases.map(\.rawValue)], "double": Schema.field("boolean", "Double click"), "modifiers": modifiers], ["window"]),
            action("drag", "Drags within one window." + events + " To move clips, use fcp_timeline_edit.",
                   ["window": window, "ref": ref, "from": point("Start"), "to_ref": ref, "to": point("End"), "by": Schema.array(["type": "number"], "Distance [x, y] instead of an end"),
                    "via": Schema.array(Schema.array(["type": "number"], "[x, y]"), "Points to pass on the way"), "modifiers": modifiers,
                    "hold_start": Schema.field("number", "Seconds to rest after pressing"), "hold_end": Schema.field("number", "Seconds to rest before letting go"),
                    "seconds": Schema.field("number", "Length of the movement (default 0.4)")], ["window"]),
            action("scroll", "Scrolls at an element or a point. Distances are in points.",
                   ["window": window, "ref": ref, "at": point("Point"), "down": Schema.field("number", "Negative scrolls up"), "right": Schema.field("number", "Negative scrolls left")], ["window"]),
            action("type", "Types text into an element or at a point; without either, into what you last clicked. Not for passwords.",
                   ["window": window, "text": Schema.field("string", "Text"), "ref": ref, "at": point("Point"), "replace": Schema.field("boolean", "Replace what is there")], ["window", "text"]),
            action("key", "Runs the menu command with this shortcut, or presses a dialog's default button (return) or cancel button (escape). Other keys may be ignored.", ["window": window, "keys": Schema.field("string", "Such as cmd+shift+z, space, return, escape or left")], ["window", "keys"]),
            action("menu", "Chooses a menu bar command.", ["app": app, "path": Schema.array(["type": "string"], "Such as [\"Edit\", \"Undo\"]")], ["app", "path"]),
            action("arrange", "Moves or resizes a window. Numbers are screen points.",
                   ["window": window, "x": Schema.field("number", "Left"), "y": Schema.field("number", "Top"), "width": Schema.field("number", "Width"), "height": Schema.field("number", "Height")], ["window"]),
            Tool(name: "fcp_share", description: "Export a finished movie with Final Cut Pro itself, with all effects and titles, as ProRes 422. Final Cut Pro comes to the front for a few seconds. The library has to be open in it, or is opened.",
                 schema: Schema.object(["library": Schema.field("string", "The .fcpbundle"), "project": Schema.field("string", "Project name, as fcp_timeline_read shows it"), "output": Schema.field("string", "New .mov file"),
                                        "wait_seconds": Schema.field("number", "Wait this long for the movie, default 20, at most 25")], required: ["library", "project", "output"]), readOnly: false, run: engine.share),
            tool("batch", "Runs up to 20 steps as one unit; no other agent acts through these tools in the same apps in between. Stops at the first step that fails, but a step without effect does not count as failed. Use turn_take for longer work.",
                 ["steps": Schema.array(["type": "object", "properties": ["do": ["type": "string", "enum": Engine.kinds]], "required": ["do"]],
                                        "Each step is {\"do\": \"click\", ...} with the fields of screen_click, screen_drag and so on")], ["steps"], readOnly: false) { args in
                let steps = args.list("steps")
                guard (1...20).contains(steps.count) else { throw BridgeError("Give 1 to 20 steps.") }
                return try engine.act(steps.map { (try $0.string("do"), Arguments($0.raw.filter { $0.key != "do" }, session: args.session)) }, session: args.session)
            },
        ]
    }
}
