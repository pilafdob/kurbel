import BridgeCore
import Foundation

/// Decides which agent may operate which apps. Every approval comes from `answer`, which only the app's own window calls,
/// or from an earlier answer for the same client: until its program quits, or for good after "Always Allow".
public final class Gate {
    public enum Answer { case deny, allow, always }

    public struct Request: Identifiable {
        public let id: UUID
        public let session: String
        public let client: Client
        public let apps: Set<CreatorApp>
        /// Written by the agent. Never proof of anything.
        public let reason: String
        public let expires: Date
        public var canRemember: Bool { client.identity != nil }

        public init(id: UUID, session: String, client: Client, apps: Set<CreatorApp>, reason: String, expires: Date) {
            self.id = id; self.session = session; self.client = client; self.apps = apps; self.reason = reason; self.expires = expires
        }
    }

    private enum Outcome { case answered(Answer), expired, gone, stopped }
    private final class Waiting {
        let request: Request, done = DispatchSemaphore(value: 0)
        var outcome: Outcome?
        init(_ request: Request) { self.request = request }
    }

    /// Below the 60 seconds after which many MCP clients give up on a call.
    private let timeout: TimeInterval
    /// Stops an agent that was refused from asking again and again.
    private let pause: TimeInterval
    private let store: PolicyStore
    private let lock = NSRecursiveLock()
    private var current: Policy
    private var grants: [String: Set<CreatorApp>] = [:]
    /// What the user allowed until the agent's program quits: a client includes the run of its program. Only in memory, so it
    /// also ends when this app does.
    private var allowed: [Client: Set<CreatorApp>] = [:]
    /// The client behind each session with a grant, so taking control away reaches all of its connections.
    private var clients: [String: Client] = [:]
    private var waiting: [Waiting] = []
    private var refusals: [String: Date] = [:]
    private var stopped = false

    /// Called after any change, on any thread.
    public var onChange: (() -> Void)?
    /// Called when an agent's grant changes or ends, on any thread. Ending comes with an empty set.
    public var onGrant: ((_ session: String, _ apps: Set<CreatorApp>) -> Void)?
    /// Called when nobody answered in time.
    public var onExpired: ((Request) -> Void)?

    public init(store: PolicyStore, timeout: TimeInterval = 50, pause: TimeInterval = 60) {
        self.store = store; self.timeout = timeout; self.pause = pause
        do { current = try store.load() ?? Policy() } catch {
            // The defaults allow no screen control and no remembered approval.
            current = Policy()
            loadFailed = true
            Log.write("policy: \(error) Using the defaults.")
        }
    }

    // MARK: Asking

    /// Blocks until the user answers. Returns the apps this agent may now operate.
    public func start(session: String, client: Client, apps names: [String], reason: String) throws -> Set<CreatorApp> {
        let entry = try locked { () throws -> Waiting? in
            guard !stopped else { throw BridgeError(Self.stoppedText) }
            let apps = try resolve(names)
            let missing = apps.subtracting(grants[session] ?? [])
            if missing.isEmpty { return nil }
            if missing.isSubset(of: allowed[client] ?? []) {
                Log.write("gate: [\(session.prefix(8))] \(missing.titles) allowed earlier in this run of \(client.displayName)")
                grant(session, missing, client)
                return nil
            }
            if current.remembers(client, missing) {
                Log.write("gate: [\(session.prefix(8))] \(missing.titles) allowed, remembered for \(client.displayName)")
                grant(session, missing, client)
                return nil
            }
            guard !waiting.contains(where: { $0.request.session == session }) else {
                throw BridgeError("You already asked for screen control. Wait for the user's answer to that request.")
            }
            if let refused = refusals[client.origin], Date().timeIntervalSince(refused) < pause {
                throw BridgeError("The user just said no. Don't ask again unless they tell you to. New requests are refused for a minute.")
            }
            guard waiting.count < 8 else { throw BridgeError("Too many agents are waiting for an answer. Try again later.") }
            let entry = Waiting(Request(id: UUID(), session: session, client: client, apps: missing,
                                        reason: Identify.clean(reason, limit: 240), expires: Date().addingTimeInterval(timeout)))
            waiting.append(entry)
            Log.write("gate: [\(session.prefix(8))] \(client.displayName) (\"\(client.name)\") asks for \(missing.titles): \(entry.request.reason)")
            return entry
        }
        onChange?()
        guard let entry else { return locked { grants[session] ?? [] } }

        _ = entry.done.wait(timeout: .now() + timeout)
        let outcome = locked { () -> Outcome in
            waiting.removeAll { $0 === entry }
            // Set under the lock, so a late click can't approve a request that has run out.
            if entry.outcome == nil { entry.outcome = .expired }
            return entry.outcome!
        }
        onChange?()
        Log.write("gate: [\(session.prefix(8))] \(entry.request.apps.titles): \(outcome)")
        switch outcome {
        case .answered(.deny): throw BridgeError("The user said no. Continue with the background tools, or ask them in the conversation how to go on.")
        case .answered: return locked { grants[session] ?? [] }
        case .expired:
            onExpired?(entry.request)
            throw BridgeError("Nobody answered within \(Int(timeout)) seconds, so the request was denied. Tell the user you need them at the Mac, and ask again when they are there.")
        case .gone: throw BridgeError("The agent disconnected.")
        case .stopped: throw BridgeError(Self.stoppedText)
        }
    }

    private func resolve(_ names: [String]) throws -> Set<CreatorApp> {
        let choices = CreatorApp.allCases.map(\.title).joined(separator: ", ")
        guard !names.isEmpty else { throw BridgeError("Name the apps you need: \(choices).") }
        var apps: Set<CreatorApp> = []
        for name in names {
            guard let app = CreatorApp.named(name) else { throw BridgeError("Screen control doesn't cover '\(Identify.clean(name, limit: 60))'. It covers \(choices).") }
            guard current.allowsControl(app) else {
                throw BridgeError("The user hasn't chosen \(app.title) for screen control in \(Product.name), and that is the normal setup. Use the background tools. If they can't do the job and you have your own computer use, use that, and take turns with other agents through \(Product.name)'s turn tools.")
            }
            apps.insert(app)
        }
        return apps
    }

    // MARK: Answering (user interface only)

    public var requests: [Request] { locked { waiting.filter { $0.outcome == nil }.map(\.request) } }

    /// False when the request is no longer open.
    @discardableResult
    public func answer(_ id: UUID, _ answer: Answer) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let entry = waiting.first(where: { $0.request.id == id }), entry.outcome == nil, entry.request.expires > Date() else { return false }
        let request = entry.request
        entry.outcome = .answered(answer)
        switch answer {
        case .deny:
            refusals = refusals.filter { Date().timeIntervalSince($0.value) < pause }
            refusals[request.client.origin] = Date()
            allowed = allowed.filter { $0.key.origin != request.client.origin }
        case .allow, .always:
            // An app may have been turned off while the question was open.
            let apps = request.apps.filter(current.allowsControl)
            grant(request.session, apps, request.client)
            if answer == .always, let identity = request.client.identity {
                // Settings lists this one, and taking it back there must be enough.
                allowed[request.client]?.subtract(apps)
                try? change {
                    $0.approvals.append(.init(client: identity, clientTitle: "\(request.client.displayName) (\(request.client.name))",
                                              apps: Set(request.apps.map(\.rawValue)), date: Date()))
                }
            } else if request.client.usesOurTool {
                // What a connection that skips our tool says about itself is worth nothing, so nothing is kept for it.
                allowed[request.client, default: []].formUnion(apps)
            }
        }
        entry.done.signal()
        return true
    }

    // MARK: Grants

    public func apps(for session: String) -> Set<CreatorApp> { locked { stopped ? [] : grants[session] ?? [] } }

    /// Whether an agent may touch this app now. Anything that isn't a known, approved app is refused.
    public func isAllowed(session: String, bundleID: String) -> Bool {
        guard let app = CreatorApp.named(bundleID) else { return false }
        return apps(for: session).contains(app)
    }

    /// Gives screen control back, or cancels the question. The user's approval stays, so the agent can come back without asking.
    /// Also called when an agent disconnects.
    public func end(session: String) { end(session, forget: nil) }

    /// The user takes screen control away. Every connection of that program loses it and has to ask again.
    public func revoke(session: String, client: Client) { end(session, forget: client) }

    private func end(_ session: String, forget client: Client?) {
        locked {
            if let client {
                allowed[client] = nil
                for (other, its) in clients where its == client && other != session {
                    clients[other] = nil
                    if grants.removeValue(forKey: other) != nil { onGrant?(other, []) }
                }
            }
            clients[session] = nil
            for entry in waiting where entry.request.session == session && entry.outcome == nil { entry.outcome = .gone; entry.done.signal() }
            if grants.removeValue(forKey: session) != nil { onGrant?(session, []) }
        }
        onChange?()
    }

    private func grant(_ session: String, _ apps: Set<CreatorApp>, _ client: Client) {
        clients[session] = client
        grants[session, default: []].formUnion(apps)
        onGrant?(session, grants[session]!)
    }

    // MARK: Stop

    static let stoppedText = "The user pressed Stop All, so no tools work until they resume. Don't retry. Ask the user what to do."
    public var isStopped: Bool { locked { stopped } }

    /// Ends all screen control and blocks every tool until `resume`. Agents have to ask for screen control again.
    public func stopAll() {
        locked {
            stopped = true
            for entry in waiting where entry.outcome == nil { entry.outcome = .stopped; entry.done.signal() }
            let sessions = Array(grants.keys)
            grants = [:]
            allowed = [:]
            for session in sessions { onGrant?(session, []) }
        }
        Log.write("gate: stopped by the user")
        onChange?()
    }

    public func resume() {
        locked { stopped = false }
        Log.write("gate: resumed by the user")
        onChange?()
    }

    // MARK: Policy

    public var policy: Policy { locked { current } }
    /// True when saved settings exist but another program changed them, or the keychain is locked.
    public private(set) var loadFailed = false
    /// True while the last change is only in memory.
    public private(set) var saveFailed = false

    /// Applies at once, also to agents that already have screen control. Throws when it couldn't be saved; then it lasts until the app quits.
    public func change(_ edit: (inout Policy) -> Void) throws {
        lock.lock(); defer { lock.unlock(); onChange?() }
        edit(&current)
        // Turning an app off and on again asks again.
        allowed = allowed.mapValues { $0.filter(current.allowsControl) }.filter { !$0.value.isEmpty }
        for (session, apps) in grants {
            let left = apps.filter(current.allowsControl)
            guard left != apps else { continue }
            grants[session] = left.isEmpty ? nil : left
            onGrant?(session, left)
        }
        saveFailed = true
        try store.save(current)
        saveFailed = false
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try body() }
}
