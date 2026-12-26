import BridgeCore
import CoreGraphics
import Foundation

/// An app, or one window of it, that an agent can have to itself for a while.
struct Place: Hashable {
    let app: String, window: CGWindowID?
    func overlaps(_ other: Place) -> Bool { app == other.app && (window == nil || other.window == nil || window == other.window) }
}

/// Decides which agent may act, and when. Only bookkeeping: nothing here touches the screen, so all of it is unit tested.
///
/// - **Lanes** last as long as one of our own actions. Every running app is a lane, so a drag is never mixed with another
///   agent's click, while different apps are worked on in parallel.
/// - **Turns** last until an agent gives them up or they run out. They also cover agents that bring their own computer use,
///   whose clicks we never see.
final class Arbiter {
    /// Permission to work, taken at the start of a call. It dies when everything is stopped or the agent leaves,
    /// even if work is allowed again a moment later, so a stopped drag never carries on.
    struct Pass { let session: String; fileprivate let stops: Int, endings: Int }

    struct Turn { let session: String, place: Place, task: String, since: Date; var expires: Date }

    private struct Ticket { let number: Int, session: String, apps: Set<pid_t>; var rank: Int }
    private struct Waiter { let number: Int, session: String, place: Place }

    private let condition = NSCondition()
    private var stopped = false, stops = 0, counter = 0
    private var endings: [String: Int] = [:]
    private var tickets: [Ticket] = [], busy = Set<pid_t>(), served: [pid_t: [String: Int]] = [:]
    private var turns: [Turn] = [], waiters: [Waiter] = [], acting: [Int: (session: String, places: [Place])] = [:]
    private var changes: [CGWindowID: [String: Int]] = [:], actors: [pid_t: String] = [:]

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        condition.lock(); defer { condition.unlock() }
        return try body()
    }

    // MARK: Stopping

    var isStopped: Bool { locked { stopped } }

    func stop() {
        locked {
            stopped = true
            stops += 1
            // Cancel queued work immediately. Running actions keep their lanes and places until they unwind.
            turns.removeAll()
            waiters.removeAll()
            tickets.removeAll()
            actors.removeAll()
            condition.broadcast()
        }
    }

    func resume() { locked { stopped = false } }

    /// Where agents are at work now: places someone has a turn in, and apps in the middle of one of our own actions.
    var occupied: (places: Set<Place>, apps: Set<pid_t>) {
        locked { (stopped ? [] : Set(turns.filter { $0.expires > Date() }.map(\.place)), busy) }
    }

    func end(_ session: String) {
        locked {
            endings[session, default: 0] += 1
            turns.removeAll { $0.session == session }
            waiters.removeAll { $0.session == session }
            tickets.removeAll { $0.session == session }
            actors = actors.filter { $0.value != session }
            condition.broadcast()
        }
    }

    func pass(_ session: String) throws -> Pass {
        try locked {
            if stopped { throw BridgeError("The user stopped all agents. Do not retry; ask them what to do.") }
            return Pass(session: session, stops: stops, endings: endings[session] ?? 0)
        }
    }

    private func requireAlive(_ pass: Pass) throws {
        guard !stopped, stops == pass.stops, (endings[pass.session] ?? 0) == pass.endings else {
            throw BridgeError("Stopped: the user stopped all agents, or this agent's access ended.")
        }
    }

    /// Called between the small steps of an action, so a stop takes effect in the middle of a drag.
    func check(_ pass: Pass) throws { try locked { try requireAlive(pass) } }

    // MARK: Lanes

    /// Runs `body` while holding every named app. Among agents waiting for an app, the one served least recently goes first,
    /// so an agent with a long list of calls cannot shut out another. All apps are taken at once, so nobody can deadlock.
    func hold<T>(_ apps: Set<pid_t>, _ pass: Pass, timeout: TimeInterval = 45, _ body: () throws -> T) throws -> T {
        try locked {
            counter += 1
            let number = counter, deadline = Date().addingTimeInterval(timeout)
            tickets.append(Ticket(number: number, session: pass.session, apps: apps, rank: apps.map { served[$0]?[pass.session] ?? 0 }.max() ?? 0))
            defer { tickets.removeAll { $0.number == number }; condition.broadcast() }
            while true {
                try requireAlive(pass)
                if isNext(number) { break }
                guard condition.wait(until: deadline) else {
                    throw BridgeError("Other agents kept this app busy for \(Int(timeout)) s. Nothing was done; try again.")
                }
            }
            busy.formUnion(apps)
            counter += 1
            for app in apps { served[app, default: [:]][pass.session] = counter }
            // Other calls this agent already has in the queue move back too.
            for index in tickets.indices where tickets[index].session == pass.session && !tickets[index].apps.isDisjoint(with: apps) { tickets[index].rank = counter }
        }
        defer {
            locked {
                // Engine records focus even when an action throws. Discard late writes before handing off the lane.
                if stops != pass.stops || (endings[pass.session] ?? 0) != pass.endings {
                    for app in apps where actors[app] == pass.session { actors[app] = nil }
                }
                busy.subtract(apps)
                condition.broadcast()
            }
        }
        return try body()
    }

    private func isNext(_ number: Int) -> Bool {
        guard let mine = tickets.first(where: { $0.number == number }), busy.isDisjoint(with: mine.apps) else { return false }
        return !tickets.contains { !$0.apps.isDisjoint(with: mine.apps) && ($0.rank, $0.number) < (mine.rank, mine.number) }
    }

    /// Calls waiting for a lane.
    var queued: Int { locked { tickets.count } }

    // MARK: Turns

    /// Takes a turn, or extends one this agent already has. Waits in line up to `wait` seconds.
    func take(_ place: Place, _ pass: Pass, seconds: Double, wait: Double, task: String = "") throws -> Turn {
        try locked {
            counter += 1
            let number = counter, deadline = Date().addingTimeInterval(wait)
            waiters.append(Waiter(number: number, session: pass.session, place: place))
            defer { waiters.removeAll { $0.number == number }; condition.broadcast() }
            while true {
                try requireAlive(pass)
                expireTurns()
                if let index = turns.firstIndex(where: { $0.session == pass.session && $0.place == place }) { return try extend(index, seconds) }
                let holder = turns.first { $0.session != pass.session && $0.place.overlaps(place) }
                let inAction = acting.values.contains { $0.session != pass.session && $0.places.contains(where: place.overlaps) }
                let earlier = waiters.filter { $0.number < number && $0.session != pass.session && $0.place.overlaps(place) }.count
                if holder == nil, !inAction, earlier == 0 {
                    let turn = Turn(session: pass.session, place: place, task: task, since: Date(), expires: Date().addingTimeInterval(seconds))
                    turns.append(turn)
                    return turn
                }
                guard Date() < deadline else {
                    let who = holder.map { "Another agent has the turn\($0.task.isEmpty ? "" : " (\"\($0.task)\")"), for up to \(Self.left($0)) s more" } ?? "Other agents are ahead of you"
                    throw BridgeError("Not your turn. \(who); \(earlier) waiting before you. Do not act there. Try again with 'wait', or do other work first.")
                }
                condition.wait(until: min(deadline, holder?.expires ?? deadline))
            }
        }
    }

    /// A turn can go on as long as nobody waits for it. Once somebody does, five minutes in all is the limit.
    static let limitWhenOthersWait: TimeInterval = 300

    func extend(_ place: Place, _ pass: Pass, seconds: Double) throws -> Turn {
        try locked {
            try requireAlive(pass)
            expireTurns()
            guard let index = turns.firstIndex(where: { $0.session == pass.session && $0.place == place }) else {
                throw BridgeError("You do not have this turn; it may have run out. Stop acting there, take a turn again, and look before you go on.")
            }
            return try extend(index, seconds)
        }
    }

    private func extend(_ index: Int, _ seconds: Double) throws -> Turn {
        let turn = turns[index], wanted = Date().addingTimeInterval(seconds)
        let wantedByOthers = waiters.contains { $0.session != turn.session && $0.place.overlaps(turn.place) }
        if wantedByOthers, wanted.timeIntervalSince(turn.since) > Self.limitWhenOthersWait {
            throw BridgeError("Other agents are waiting and you have had this turn for a while. Finish in the \(Self.left(turn)) s left and release it.")
        }
        turns[index].expires = max(turn.expires, wanted)
        return turns[index]
    }

    /// Gives up this agent's turns at a place, including those on its windows when the whole app is named.
    func release(_ place: Place, _ session: String) -> Int {
        locked {
            let before = turns.count
            turns.removeAll { $0.session == session && ($0.place == place || (place.window == nil && $0.place.app == place.app)) }
            condition.broadcast()
            return before - turns.count
        }
    }

    func currentTurns() -> [(turn: Turn, waiting: Int)] {
        locked {
            expireTurns()
            return turns.map { turn in (turn, waiters.filter { $0.session != turn.session && $0.place.overlaps(turn.place) }.count) }
        }
    }

    static func left(_ turn: Turn) -> Int { max(0, Int(turn.expires.timeIntervalSinceNow.rounded(.up))) }
    private func expireTurns() { let now = Date(); turns.removeAll { $0.expires <= now } }

    /// Runs one of our own actions, unless another agent has a turn there. A turn asked for meanwhile starts after it.
    func whileActing<T>(at places: [Place], _ pass: Pass, _ body: () throws -> T) throws -> T {
        let number = try locked { () -> Int in
            try requireAlive(pass)
            expireTurns()
            if let turn = turns.first(where: { turn in turn.session != pass.session && places.contains(where: turn.place.overlaps) }) {
                throw BridgeError("Another agent has the turn here for up to \(Self.left(turn)) s. Nothing was done. Use turn_take with 'wait', or work elsewhere.")
            }
            counter += 1
            acting[counter] = (pass.session, places)
            return counter
        }
        defer { locked { acting[number] = nil; condition.broadcast() } }
        return try body()
    }

    // MARK: Who changed what

    func noteChange(_ window: CGWindowID, by session: String) { locked { changes[window, default: [:]][session, default: 0] += 1 } }

    /// How often anyone but this agent has changed the window. A look remembers it; a higher number later means the look is old.
    func foreignChanges(_ window: CGWindowID, for session: String) -> Int {
        locked { (changes[window] ?? [:]).reduce(0) { $1.key == session ? $0 : $0 + $1.value } }
    }

    func noteActor(_ app: pid_t, _ session: String) { locked { actors[app] = session } }
    func lastActor(_ app: pid_t) -> String? { locked { actors[app] } }
}
