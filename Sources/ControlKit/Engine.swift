import BridgeCore
import CoreGraphics
import Foundation

/// Lets several agents see and operate app windows at once without getting in each other's way.
final class Engine {
    /// What an agent saw. Its coordinates are pixels of the picture it got.
    private struct Look { let size: CGSize, scale: CGFloat, foreign: Int; var picture: Picture? }
    private struct Known { let window: CGWindowID, item: Item }
    private struct Memory { var looks: [CGWindowID: Look] = [:], refs: [String: Known] = [:], names: [AnyHashable: String] = [:] }

    let arbiter = Arbiter()
    /// Whether an agent (by session) may see and operate an app (by bundle id). Asked before every step and during drags.
    var isAllowed: (_ session: String, _ bundleID: String) -> Bool
    private let screen: Screen, mechanism: Mechanism
    private let lock = NSLock()
    private var memories: [String: Memory] = [:]

    init(screen: Screen, mechanism: Mechanism, isAllowed: @escaping (String, String) -> Bool) {
        self.screen = screen; self.mechanism = mechanism; self.isAllowed = isAllowed
    }

    func end(_ session: String) {
        arbiter.end(session)
        lock.withLock { _ = memories.removeValue(forKey: session) }
    }

    private func remember<T>(_ session: String, _ body: (inout Memory) -> T) -> T { lock.withLock { body(&memories[session, default: Memory()]) } }

    // MARK: Finding apps and windows

    private func allowedApps(_ session: String) -> [App] { screen.apps().filter { isAllowed(session, $0.bundleID) } }

    /// Every path to a window goes through here, so nothing outside the allowed apps can be seen or touched.
    /// That includes permission prompts, which belong to system processes.
    private func target(_ args: Arguments) throws -> (window: Window, app: App) {
        guard let id = CGWindowID(exactly: try args.double("window")) else { throw BridgeError("'window' must be a window id from screen_apps.") }
        guard let window = screen.windows().first(where: { $0.id == id }) else { throw BridgeError("There is no window \(id) any more. Call screen_apps.") }
        guard let app = allowedApps(args.session).first(where: { $0.pid == window.pid }) else { throw BridgeError("Window \(id) belongs to an app you may not operate.") }
        return (window, app)
    }

    private func pick(_ wanted: String, from apps: [App]) throws -> [App] {
        let exact = apps.filter { "\($0.pid)" == wanted || $0.bundleID.caseInsensitiveCompare(wanted) == .orderedSame || $0.name.caseInsensitiveCompare(wanted) == .orderedSame }
        let found = exact.isEmpty ? apps.filter { $0.name.localizedCaseInsensitiveContains(wanted) } : exact
        guard let first = found.first else { throw BridgeError("No running app is called '\(wanted)'. Open it first, or use its bundle id.") }
        guard found.allSatisfy({ $0.bundleID == first.bundleID }) else { throw BridgeError("'\(wanted)' could be \(found.map(\.name).joined(separator: " or ")). Use the full name.") }
        return found
    }

    private func app(_ args: Arguments) throws -> App {
        let found = try pick(try args.string("app"), from: allowedApps(args.session))
        guard found.count == 1 else { throw BridgeError("Several copies are running. Use a pid: \(found.map { "\($0.pid)" }.joined(separator: ", ")).") }
        return found[0]
    }

    /// Windows a person would recognise, not the invisible helpers apps keep.
    private func usefulWindows(of app: App, in all: [Window]) -> [Window] {
        all.filter { $0.pid == app.pid && $0.frame.width > 40 && $0.frame.height > 40 && ($0.onScreen || ($0.layer == 0 && !$0.title.isEmpty)) }
    }

    func list(_ args: Arguments) throws -> [JSON] {
        let all = screen.windows()
        return textContent(allowedApps(args.session).map { app -> JSON in
            ["app": app.name, "bundle_id": app.bundleID, "pid": Int(app.pid), "windows": usefulWindows(of: app, in: all).map { window -> JSON in
                var entry: JSON = ["window": Int(window.id), "title": window.title, "size": [Int(window.frame.width), Int(window.frame.height)]]
                if !window.onScreen { entry["hidden"] = true }
                return entry
            }]
        })
    }

    // MARK: Turns

    /// Turns name apps by bundle id, so all copies of an app share one. Any running app will do: this only hands out turns.
    private func place(_ args: Arguments) throws -> Place {
        let apps = try pick(try args.string("app"), from: screen.apps())
        guard args.raw["window"] != nil else { return Place(app: apps[0].bundleID, window: nil) }
        guard let id = CGWindowID(exactly: try args.double("window")), let window = screen.windows().first(where: { $0.id == id }), apps.contains(where: { $0.pid == window.pid }) else {
            throw BridgeError("\(apps[0].name) has no such window. 'window' is the macOS window number; leave it out to take the whole app.")
        }
        return Place(app: apps[0].bundleID, window: id)
    }

    private func describe(_ turn: Arbiter.Turn, for session: String) -> JSON {
        var entry: JSON = ["app": turn.place.app, "holder": turn.session == session ? "you" : "agent \(turn.session.prefix(4))", "seconds_left": Arbiter.left(turn)]
        if let window = turn.place.window { entry["window"] = Int(window) }
        if !turn.task.isEmpty { entry["task"] = turn.task }
        return entry
    }

    private static func turnLength(_ args: Arguments) -> Double { min(300, max(5, args.optionalDouble("seconds") ?? 60)) }

    func takeTurn(_ args: Arguments) throws -> [JSON] {
        let pass = try arbiter.pass(args.session)
        // Other agents will read this, so it is kept to one short line.
        let task = (args.optionalString("task") ?? "").components(separatedBy: .controlCharacters).joined(separator: " ").prefix(80)
        // Many MCP clients give up on a call after a minute.
        let turn = try arbiter.take(try place(args), pass, seconds: Self.turnLength(args), wait: min(45, max(0, args.optionalDouble("wait") ?? 0)), task: String(task))
        return textContent(describe(turn, for: args.session).merging(["next": "Look at the window again before you act: others may have changed it. Call turn_release as soon as you are done."]) { $1 })
    }

    func extendTurn(_ args: Arguments) throws -> [JSON] {
        textContent(describe(try arbiter.extend(try place(args), try arbiter.pass(args.session), seconds: Self.turnLength(args)), for: args.session))
    }

    func releaseTurn(_ args: Arguments) throws -> [JSON] {
        textContent(arbiter.release(try place(args), args.session) > 0 ? "Released." : "You had no turn there. It may have run out.")
    }

    func listTurns(_ args: Arguments) throws -> [JSON] {
        let turns = arbiter.currentTurns()
        return textContent(turns.isEmpty ? "No turns are taken." : turns.map { describe($0.turn, for: args.session).merging(["waiting": $0.waiting]) { $1 } } as Any)
    }

    // MARK: Looking

    /// Pictures are at most this wide or high, which is about as much as Claude sees without scaling them itself.
    private static let longestSide: CGFloat = 1500
    private func scale(of window: Window) -> CGFloat { min(1, Self.longestSide / max(window.frame.width, window.frame.height)) }

    func look(_ args: Arguments) throws -> [JSON] {
        let pass = try arbiter.pass(args.session), (window, app) = try target(args), scale = scale(of: window)
        if let area = args.raw["zoom"] as? [Double] {
            guard area.count == 4, area[2] > 4, area[3] > 4 else { throw BridgeError("'zoom' is [x, y, width, height] in picture coordinates.") }
            let rect = CGRect(x: area[0] / scale, y: area[1] / scale, width: area[2] / scale, height: area[3] / scale).intersection(CGRect(origin: .zero, size: window.frame.size))
            guard rect.width > 1, rect.height > 1 else { throw BridgeError("'zoom' lies outside the window.") }
            let image = try screen.capture(window, scale: min(3, Self.longestSide / max(rect.width, rect.height)), area: rect)
            return [imageContent(jpeg: try jpeg(image))] + textContent("Enlarged part. Coordinates for actions stay those of the whole window's picture.")
        }

        // Both are taken before what the agent gets to see: a change in between makes the look seem old, never wrong.
        let foreign = arbiter.foreignChanges(window.id, for: args.session), picture = screen.picture(window)
        var content: [JSON] = [], lines = ["window \(window.id) \"\(window.title)\", \(Int(window.frame.width * scale)) x \(Int(window.frame.height * scale))"]
        let wantsElements = args.raw["elements"] as? Bool != false
        var noPicture: Error?
        if args.raw["image"] as? Bool != false {
            do { content.append(imageContent(jpeg: try jpeg(screen.capture(window, scale: scale, area: nil)))) } catch {
                // Screen Recording is optional. The elements are enough to work with, as long as there are any.
                guard wantsElements else { throw error }
                noPicture = error
                lines.append("No picture. \(error)")
            }
        }
        if wantsElements {
            do {
                try mechanism.requireAccess(to: app)
                let found = try mechanism.items(in: window, limit: 400)
                lines += found.items.map { describe($0, window, scale, pass.session) }
                if !found.complete { lines.append("(more not listed; use screen_find)") }
            } catch {
                if let noPicture { throw BridgeError("Nothing to see. \(noPicture) \(error)") }
                lines.append("No element list. \(error)")
            }
        }
        try arbiter.check(pass)
        remember(pass.session) { $0.looks[window.id] = Look(size: window.frame.size, scale: scale, foreign: foreign, picture: picture) }
        return content + textContent(lines.joined(separator: "\n"))
    }

    /// One line per item: `e12 button "Play" 320,410 40x20`. The numbers are its middle and size in picture coordinates.
    private func describe(_ item: Item, _ window: Window, _ scale: CGFloat, _ session: String) -> String {
        let ref = remember(session) { memory -> String in
            let ref = memory.names[item.handle] ?? "e\(memory.names.count + 1)"
            memory.names[item.handle] = ref
            memory.refs[ref] = Known(window: window.id, item: item)
            return ref
        }
        let x = (item.frame.midX - window.frame.minX) * scale, y = (item.frame.midY - window.frame.minY) * scale
        var line = "\(ref) \(item.kind) \"\(item.label.prefix(80))\" \(Int(x)),\(Int(y)) \(Int(item.frame.width * scale))x\(Int(item.frame.height * scale))"
        if item.secure { line += " password field, not available" } else if !item.value.isEmpty, item.value != item.label { line += " value=\"\(item.value.prefix(120))\"" }
        if item.isDisabled { line += " disabled" }
        if item.focused { line += " focused" }
        return line
    }

    func find(_ args: Arguments) throws -> [JSON] {
        let pass = try arbiter.pass(args.session), (window, app) = try target(args), query = try args.string("query")
        try mechanism.requireAccess(to: app)
        let found = try mechanism.items(in: window, limit: 5000)
        let matches = found.items.filter { [$0.label, $0.kind, $0.secure ? "" : $0.value].contains { $0.localizedCaseInsensitiveContains(query) } }
        var lines = matches.prefix(30).map { describe($0, window, scale(of: window), pass.session) }
        if matches.count > 30 { lines.append("(\(matches.count - 30) more; be more specific)") }
        if !found.complete { lines.append("(the window has more elements than could be searched)") }
        return textContent(lines.isEmpty ? "Nothing matches \"\(query)\"." : lines.joined(separator: "\n"))
    }

    func wait(_ args: Arguments) throws -> [JSON] {
        let pass = try arbiter.pass(args.session), (window, app) = try target(args)
        let appear = args.optionalString("text"), gone = args.optionalString("text_gone")
        let seconds = min(30, max(0.2, args.optionalDouble("seconds") ?? 10)), started = Date()
        let first = appear == nil && gone == nil ? screen.picture(window) : nil
        if appear == nil, gone == nil, first == nil { throw BridgeError("Window \(window.id) cannot be captured, so a change cannot be noticed. Wait for a text instead.") }
        if appear != nil || gone != nil { try mechanism.requireAccess(to: app) }
        while true {
            try arbiter.check(pass)
            let current = try target(args).window
            var met = false
            if let text = appear ?? gone {
                let found = try mechanism.items(in: current, limit: 5000)
                let present = found.items.contains { !$0.secure && ($0.label.localizedCaseInsensitiveContains(text) || $0.value.localizedCaseInsensitiveContains(text)) }
                // Not finding it in a list that was cut short proves nothing.
                met = appear != nil ? present : !present && found.complete
            } else if let first, let now = screen.picture(current) { met = first.change(to: now) != nil }
            let spent = Date().timeIntervalSince(started)
            if met || spent > seconds { return textContent(["happened": met, "seconds": (spent * 10).rounded() / 10] as JSON) }
            usleep(200_000)
        }
    }

    // MARK: Acting

    static let kinds = ["click", "drag", "scroll", "type", "key", "menu", "arrange"]

    /// Runs steps in order as one unit: no other agent of ours acts in the same apps until all are done or one fails.
    func act(_ steps: [(kind: String, args: Arguments)], session: String) throws -> [JSON] {
        let pass = try arbiter.pass(session)
        var pids = Set<pid_t>()
        for step in steps {
            guard Self.kinds.contains(step.kind) else { throw BridgeError("Unknown step '\(step.kind)'. Use \(Self.kinds.joined(separator: ", ")).") }
            let app = try app(for: step.kind, step.args)
            try mechanism.requireAccess(to: app)
            pids.insert(app.pid)
        }
        var results: [JSON] = []
        try arbiter.hold(pids, pass) {
            for (index, step) in steps.enumerated() {
                do { results.append(try perform(step.kind, step.args, pass)) } catch {
                    guard steps.count > 1 else { throw error }
                    throw BridgeError("Step \(index + 1) (\(step.kind)) failed: \(error)\nDone before it: \(jsonText(results))\nSteps not tried: \(steps.count - index - 1).")
                }
            }
        }
        return textContent(steps.count == 1 ? results[0] : results)
    }

    private func app(for kind: String, _ args: Arguments) throws -> App { kind == "menu" ? try app(args) : try target(args).app }

    private func perform(_ kind: String, _ args: Arguments, _ pass: Arbiter.Pass) throws -> JSON {
        // Read again inside the lane: windows and permissions may have changed while this call waited.
        let app = try app(for: kind, args)
        try mechanism.requireAccess(to: app)
        // Keys and menu commands go to the app as a whole, so all its windows count.
        let whole = kind == "key" || kind == "menu"
        let windows = whole ? usefulWindows(of: app, in: screen.windows()) : [try target(args).window]
        let places = whole ? [Place(app: app.bundleID, window: nil)] : windows.map { Place(app: app.bundleID, window: $0.id) }

        return try arbiter.whileActing(at: places, pass) {
            let action = try build(kind, args, app, pass.session), before = windows.map(screen.picture)
            defer { arbiter.noteActor(app.pid, pass.session) }
            let how: String
            do {
                how = try mechanism.perform(action) {
                    try arbiter.check(pass)
                    guard isAllowed(pass.session, app.bundleID) else { throw BridgeError("The user ended your access to \(app.name).") }
                }
            } catch {
                // It may have been half done, so others must look again.
                windows.forEach { arbiter.noteChange($0.id, by: pass.session) }
                throw error
            }
            return report(how, observe(windows, before, pass.session))
        }
    }

    /// Looks at the windows again until something changed or half a second passed, and records who changed them.
    private func observe(_ windows: [Window], _ before: [Picture?], _ session: String) -> [(window: CGWindowID, area: CGRect?, known: Bool)] {
        let deadline = Date().addingTimeInterval(0.5)
        var after: [Picture?], changed = false
        repeat {
            usleep(60_000)
            after = windows.map(screen.picture)
            changed = zip(before, after).contains { old, new in old.flatMap { old in new.flatMap(old.change) } != nil }
        } while !changed && Date() < deadline
        return zip(windows, zip(before, after)).map { window, pictures in
            guard let old = pictures.0, let new = pictures.1 else {
                // Unknown counts as changed: other agents must look again rather than trust an old picture.
                arbiter.noteChange(window.id, by: session)
                return (window.id, nil, false)
            }
            let area = old.change(to: new)
            if area != nil {
                arbiter.noteChange(window.id, by: session)
                remember(session) { $0.looks[window.id]?.picture?.absorb(from: old, to: new) }
            }
            return (window.id, area, true)
        }
    }

    /// Says only what was seen. macOS can drop input without an error, so "delivered" alone never means that it worked.
    private func report(_ how: String, _ seen: [(window: CGWindowID, area: CGRect?, known: Bool)]) -> JSON {
        let changed = seen.filter { $0.area != nil }
        var result: JSON = ["sent_by": how]
        if !changed.isEmpty {
            result["effect"] = "window changed"
            result["changed"] = changed.map { ["window": Int($0.window), "area": [$0.area!.minX, $0.area!.minY, $0.area!.width, $0.area!.height].map { Int($0) }] as JSON }
        } else if seen.isEmpty || seen.contains(where: { !$0.known }) {
            result["effect"] = "unknown: the window could not be captured"
        } else {
            result["effect"] = "none seen within half a second. It may not have arrived; look before trying again"
        }
        return result
    }

    // MARK: Longer jobs

    /// Exports a Final Cut Pro project. Nobody else acts in Final Cut Pro through these tools until the export has started.
    func share(_ args: Arguments) throws -> [JSON] {
        let order = try FinalCutShare.Order(args), pass = try arbiter.pass(args.session)
        guard let app = allowedApps(args.session).first(where: { $0.bundleID == FinalCutShare.bundleID }) else {
            throw BridgeError("Final Cut Pro is not open, or you may not operate it. Open the library first, for example with fcp_import and open_in_app.")
        }
        let windows = usefulWindows(of: app, in: screen.windows())
        try arbiter.hold([app.pid], pass) {
            try arbiter.whileActing(at: [Place(app: app.bundleID, window: nil)], pass) {
                defer { windows.forEach { arbiter.noteChange($0.id, by: pass.session) }; arbiter.noteActor(app.pid, pass.session) }
                try FinalCutShare {
                    try self.arbiter.check(pass)
                    guard self.isAllowed(pass.session, app.bundleID) else { throw BridgeError("The user ended your access to \(app.name).") }
                }.run(order)
            }
        }
        let progress = Compressor.wait(order.output, seconds: min(25, max(0, args.optionalDouble("wait_seconds") ?? 20)))
        return textContent(progress.merging(["codec": "ProRes 422", "next": "Follow a longer export with render_status and this output. Then check it with preview_frames. For a smaller file, convert it with render and preset h264."]) { $1 })
    }

    // MARK: Turning arguments into actions

    private func build(_ kind: String, _ args: Arguments, _ app: App, _ session: String) throws -> Action {
        if kind == "menu" {
            guard let path = args.raw["path"] as? [String], path.count > 1 else { throw BridgeError("'path' is the menu and then the command, such as [\"Edit\", \"Undo\"]. screen_menus lists them.") }
            if path.last!.lowercased().hasPrefix("quit") { throw Self.noQuitting }
            return .menu(path, app)
        }
        let window = try target(args).window
        func modifiers() throws -> Set<Modifier> { try Set((args.raw["modifiers"] as? [String] ?? []).map(Self.modifier)) }
        func spot(_ ref: String, _ point: String) throws -> Spot {
            if let name = args.optionalString(ref) { return try self.spot(ref: name, window, session) }
            guard let numbers = args.raw[point] as? [Double], numbers.count == 2 else { throw BridgeError("Say where: '\(ref)' for an element, or '\(point)' as [x, y].") }
            return try self.spot(numbers, window, session)
        }
        func bare(_ point: CGPoint) throws -> Spot {
            guard window.frame.contains(point) else { throw BridgeError("The drag would leave the window, which is not possible.") }
            return Spot(window: window, point: point, item: nil)
        }
        switch kind {
        case "click":
            guard let button = Button(rawValue: args.optionalString("button") ?? "left") else { throw BridgeError("'button' is left or right.") }
            return .click(try spot("ref", "at"), button: button, count: args.raw["double"] as? Bool == true ? 2 : 1, modifiers: try modifiers())
        case "drag":
            let scale = scale(of: window)
            var path = [try spot("ref", "from")]
            // Points on the way are only passed over, so what is under them does not matter.
            for middle in args.raw["via"] as? [[Double]] ?? [] {
                guard middle.count == 2 else { throw BridgeError("'via' is a list of [x, y] points.") }
                path.append(try bare(CGPoint(x: window.frame.minX + middle[0] / scale, y: window.frame.minY + middle[1] / scale)))
            }
            if let by = args.raw["by"] as? [Double] {
                guard by.count == 2 else { throw BridgeError("'by' is a distance [x, y].") }
                path.append(try bare(CGPoint(x: path[0].point.x + by[0] / scale, y: path[0].point.y + by[1] / scale)))
            } else { path.append(try spot("to_ref", "to")) }
            return .drag(path, modifiers: try modifiers(), holdStart: min(5, args.optionalDouble("hold_start") ?? 0.1), holdEnd: min(5, args.optionalDouble("hold_end") ?? 0.15),
                         seconds: min(10, max(0.1, args.optionalDouble("seconds") ?? 0.4)))
        case "scroll":
            func distance(_ name: String) -> Double { min(20_000, max(-20_000, args.optionalDouble(name) ?? 0)) }
            guard distance("down") != 0 || distance("right") != 0 else { throw BridgeError("Say how far: 'down' or 'right', in points.") }
            return .scroll(try spot("ref", "at"), right: distance("right"), down: distance("down"))
        case "type":
            let text = try args.string("text"), place = args.raw["ref"] == nil && args.raw["at"] == nil ? nil : try spot("ref", "at")
            if place == nil { try requireOwnFocus(app, session) }
            return .type(text, place, window, replace: args.raw["replace"] as? Bool ?? false)
        case "key":
            let (key, held) = try Self.combination(try args.string("keys"))
            if key == "q", held.contains(.cmd) { throw Self.noQuitting }
            // Commands reach the app wherever the focus is; plain keys could end up in a field another agent chose.
            if !held.contains(.cmd) { try requireOwnFocus(app, session) }
            return .key(key, modifiers: held, window)
        default:
            let frame = window.frame
            func number(_ name: String, _ usual: CGFloat) -> CGFloat { min(20_000, max(-20_000, args.optionalDouble(name) ?? usual)) }
            return .arrange(window, CGRect(x: number("x", frame.minX), y: number("y", frame.minY), width: max(100, number("width", frame.width)), height: max(80, number("height", frame.height))))
        }
    }

    private static let noQuitting = BridgeError("Apps cannot be quit from here, because other agents or the user may be working in them.")

    /// An app has one keyboard focus for all agents. Typing without saying where is safe only for whoever acted last.
    private func requireOwnFocus(_ app: App, _ session: String) throws {
        guard arbiter.lastActor(app.pid) == session else {
            throw BridgeError("You were not the last to act in \(app.name), so the focus may be elsewhere. Click first, in the same screen_batch.")
        }
        if mechanism.focused(in: app)?.secure == true { throw Self.password }
    }

    private static let password = BridgeError("That is a password field. Passwords are for the user to type.")

    private static func modifier(_ name: String) throws -> Modifier {
        let other = ["command": "cmd", "option": "alt", "opt": "alt", "control": "ctrl"]
        guard let modifier = Modifier(rawValue: other[name] ?? name) else { throw BridgeError("Unknown modifier '\(name)'. Use cmd, shift, alt or ctrl.") }
        return modifier
    }

    /// "cmd+shift+z" to ("z", [cmd, shift]). A plus sign itself is "plus".
    static func combination(_ text: String) throws -> (key: String, modifiers: Set<Modifier>) {
        var parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.popLast(), !key.isEmpty else { throw BridgeError("'keys' is a key with modifiers, such as cmd+shift+z, space or left. Write plus for a plus sign.") }
        return (key, try Set(parts.map(modifier)))
    }

    /// An element from a list. It may have moved since, which is fine, but it must still be the same thing.
    private func spot(ref: String, _ window: Window, _ session: String) throws -> Spot {
        guard let known = remember(session, { $0.refs[ref] }), known.window == window.id else { throw BridgeError("\(ref) is not an element you were shown in window \(window.id). Look again.") }
        guard let now = mechanism.refresh(known.item), now.kind == known.item.kind, now.label == known.item.label else {
            throw BridgeError("\(ref) (\(known.item.kind) \"\(known.item.label)\") is gone or has become something else. Look again.")
        }
        try requireUsable(now)
        let point = CGPoint(x: now.frame.midX, y: now.frame.midY)
        guard window.frame.contains(point) else { throw BridgeError("\(ref) is out of view. Scroll to it and look again.") }
        return Spot(window: window, point: point, item: now)
    }

    /// A point in the picture the agent saw. Refused when the window is no longer as it was then.
    private func spot(_ numbers: [Double], _ window: Window, _ session: String) throws -> Spot {
        let name = "[\(Int(numbers[0])), \(Int(numbers[1]))]"
        guard let look = remember(session, { $0.looks[window.id] }) else { throw BridgeError("Look at window \(window.id) first: coordinates refer to its latest picture.") }
        guard arbiter.foreignChanges(window.id, for: session) == look.foreign else { throw BridgeError("Another agent changed window \(window.id) after you looked. Look again.") }
        guard window.frame.size == look.size else { throw BridgeError("Window \(window.id) changed size after you looked. Look again.") }
        let local = CGPoint(x: numbers[0] / look.scale, y: numbers[1] / look.scale)
        guard CGRect(origin: .zero, size: window.frame.size).contains(local) else { throw BridgeError("\(name) is outside the window's picture.") }
        // Without pictures nobody could tell whether something else is there by now.
        guard let then = look.picture else { throw BridgeError("There is no picture of window \(window.id), so \(name) cannot be checked. Use a ref.") }
        guard let now = screen.picture(window) else { throw BridgeError("Window \(window.id) cannot be captured right now, so \(name) cannot be checked. Try again or use a ref.") }
        guard then.same(as: now, around: local) else { throw BridgeError("What is at \(name) changed after you looked, perhaps because of the user. Look again.") }
        let point = CGPoint(x: window.frame.minX + local.x, y: window.frame.minY + local.y), item = mechanism.item(at: point, in: window)
        if let item { try requireUsable(item) }
        return Spot(window: window, point: point, item: item)
    }

    private func requireUsable(_ item: Item) throws {
        if item.secure { throw Self.password }
        if item.isDisabled { throw BridgeError("\(item.kind) \"\(item.label)\" is disabled.") }
    }

    func menus(_ args: Arguments) throws -> [JSON] {
        _ = try arbiter.pass(args.session)
        let app = try app(args)
        try mechanism.requireAccess(to: app)
        return textContent(try mechanism.menu(args.raw["path"] as? [String] ?? [], in: app).map { "\($0.title)\($0.submenu ? " >" : "")\($0.enabled ? "" : "  (disabled)")" }.joined(separator: "\n"))
    }
}
