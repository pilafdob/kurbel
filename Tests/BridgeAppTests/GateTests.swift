import BridgeCore
import Foundation
import Testing
@testable import BridgeHost
@testable import StudioKit

private func program(_ name: String, team: String? = "TEAM") -> Program {
    Program(name: name, path: "/x/\(name)", identifier: team == nil ? nil : "id.\(name)", team: team, signer: team)
}

private func client(_ name: String = "claude-code", program launcher: Program? = program("claude"), app: Program? = program("Claude"), ourTool: Bool = true, origin: String = "1") -> Client {
    Client(name: name, program: launcher, app: app, usesOurTool: ourTool, origin: origin)
}

private func eventually(_ what: String, _ check: () -> Bool) throws {
    for _ in 0..<300 { if check() { return }; usleep(10_000) }
    throw BridgeError("timed out waiting for \(what)")
}

/// Runs a request on its own thread, as the server does, and answers it like the user would.
private func ask(_ gate: Gate, session: String = "s", _ who: Client = client(), apps: [String] = ["Motion"], reason: String = "why", answer: Gate.Answer?) throws -> Result<Set<CreatorApp>, Error> {
    var result: Result<Set<CreatorApp>, Error>?
    let done = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        result = Result { try gate.start(session: session, client: who, apps: apps, reason: reason) }
        done.signal()
    }
    if let answer {
        try eventually("request") { gate.requests.contains { $0.session == session } }
        gate.answer(gate.requests.first { $0.session == session }!.id, answer)
    }
    #expect(done.wait(timeout: .now() + 5) == .success)
    return result!
}

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../..")

@Test func theCrankMatchesTheLogo() throws {
    let svg = try String(contentsOf: root.appendingPathComponent("front/logo/07-profile-mono.svg"), encoding: .utf8)
    func path(_ points: [CGPoint]) -> String {
        var text = "M\(Int(points[0].x)) \(Int(points[0].y))"
        for (from, to) in zip(points, points.dropFirst()) { text += from.y == to.y ? " H\(Int(to.x))" : " V\(Int(to.y))" }
        return text
    }
    for (points, width) in [(Crank.bar, Crank.barWidth), (Crank.handle, Crank.handleWidth)] {
        #expect(svg.contains("d=\"\(path(points))\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"\(Int(width))\""))
    }
}

/// scripts/app.sh reads the bundle's name and version from Info.plist; the code has its own copy.
@Test func nameAndVersionMatchTheBundle() throws {
    let data = try Data(contentsOf: root.appendingPathComponent("App/Info.plist"))
    let info = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    #expect(info["CFBundleShortVersionString"] as? String == Server.version)
    #expect(info["CFBundleName"] as? String == Product.name)
}

@Suite struct GateTests {
    let store: MemoryStore = {
        var policy = Policy()
        policy.controlOn = [CreatorApp.motion.rawValue, CreatorApp.logic.rawValue]
        return MemoryStore(policy)
    }()
    func gate(timeout: TimeInterval = 5) -> Gate { Gate(store: store, timeout: timeout) }

    @Test func noAppCanBeControlledByDefault() {
        let gate = Gate(store: MemoryStore())
        for app in CreatorApp.allCases {
            #expect(throws: BridgeError.self) { try ask(gate, apps: [app.title], answer: nil).get() }
        }
        #expect(gate.requests.isEmpty)
    }

    @Test func unreadableSettingsAllowNoControl() {
        final class Broken: PolicyStore {
            func load() throws -> Policy? { throw BridgeError("changed by someone else") }
            func save(_ policy: Policy) {}
        }
        let gate = Gate(store: Broken())
        #expect(gate.loadFailed)
        #expect(gate.policy == Policy())
    }

    @Test func approvalCoversOnlyThisAgentAndTheseApps() throws {
        let gate = gate()
        #expect(gate.apps(for: "s").isEmpty)
        #expect(try ask(gate, answer: .allow).get() == [.motion])
        #expect(gate.isAllowed(session: "s", bundleID: CreatorApp.motion.bundleID))
        #expect(!gate.isAllowed(session: "s", bundleID: CreatorApp.logic.bundleID))
        #expect(!gate.isAllowed(session: "s", bundleID: "com.apple.finder"))
        #expect(!gate.isAllowed(session: "other", bundleID: CreatorApp.motion.bundleID))
        #expect(gate.policy.approvals.isEmpty)
    }

    @Test func refusalHoldsForEveryConnectionOfTheSameProgram() throws {
        let gate = gate()
        #expect(throws: BridgeError.self) { try ask(gate, answer: .deny).get() }
        #expect(throws: BridgeError.self) { try ask(gate, session: "new", answer: nil).get() }
        #expect(gate.requests.isEmpty)
        #expect(try ask(gate, session: "else", client(origin: "2"), answer: .allow).get() == [.motion])
    }

    @Test func noAnswerMeansDeniedAndALateClickDoesNothing() throws {
        let gate = gate(timeout: 0.2)
        var expired: Gate.Request?
        gate.onExpired = { expired = $0 }
        #expect(throws: BridgeError.self) { try ask(gate, answer: nil).get() }
        let id = try #require(expired?.id)
        #expect(!gate.answer(id, .always))
        #expect(gate.apps(for: "s").isEmpty)
    }

    @Test func alwaysAllowIsRememberedForTheSameClientOnly() throws {
        _ = try ask(gate(), answer: .always).get()
        let later = gate()
        #expect(try ask(later, session: "again", answer: nil).get() == [.motion])
        // Another name, launcher or app, or a connection that skips our tool, has to ask.
        let others = [client("other", origin: "a"), client(program: program("evil"), origin: "b"), client(app: program("Terminal"), origin: "c"), client(ourTool: false, origin: "d")]
        for (index, other) in others.enumerated() {
            #expect(throws: BridgeError.self) { try ask(later, session: "\(index)", other, answer: .deny).get() }
        }
        #expect(throws: BridgeError.self) { try ask(later, session: "more", client(origin: "z"), apps: ["Motion", "Logic Pro"], answer: .deny).get() }
    }

    @Test func approvalsOfUnverifiableClientsAreNotRemembered() throws {
        let gate = gate()
        for (index, who) in [client(app: nil), client(program: program("claude", team: nil)), client(program: program("python3.12")), client(ourTool: false)].enumerated() {
            #expect(who.identity == nil)
            #expect(try ask(gate, session: "\(index)", who, answer: .always).get() == [.motion])
        }
        #expect(gate.policy.approvals.isEmpty)
    }

    @Test func approvalLastsUntilTheProgramQuits() throws {
        let gate = gate()
        #expect(try ask(gate, answer: .allow).get() == [.motion])
        gate.end(session: "s")
        #expect(gate.apps(for: "s").isEmpty)
        #expect(try ask(gate, answer: nil).get() == [.motion])
        #expect(try ask(gate, session: "reconnected", answer: nil).get() == [.motion])
        #expect(gate.policy.approvals.isEmpty)
        // Another app, run or name, or a connection that skips our tool, is a new question.
        #expect(throws: BridgeError.self) { try ask(gate, session: "run", client(origin: "2"), answer: .deny).get() }
        #expect(throws: BridgeError.self) { try ask(gate, session: "tool", client(ourTool: false, origin: "3"), answer: .deny).get() }
        #expect(try ask(gate, session: "name", client("other"), answer: .allow).get() == [.motion])
        #expect(try ask(gate, session: "app", apps: ["Motion", "Logic Pro"], answer: .allow).get() == [.motion, .logic])
        // Restarting Kurbel forgets it.
        #expect(try ask(self.gate(), answer: .allow).get() == [.motion])
    }

    @Test func skippingOurToolIsNeverRemembered() throws {
        let gate = gate(), stranger = client(ourTool: false)
        _ = try ask(gate, stranger, answer: .allow).get()
        gate.end(session: "s")
        #expect(try ask(gate, stranger, answer: .allow).get() == [.motion])
    }

    @Test func theUserTakingControlAwayEndsTheApproval() throws {
        for take in [{ $0.revoke(session: "s", client: client()) }, { $0.stopAll(); $0.resume() },
                     { try? $0.change { $0.controlOn = [] }; try? $0.change { $0.controlOn = [CreatorApp.motion.rawValue] } }] as [(Gate) -> Void] {
            let gate = gate()
            _ = try ask(gate, answer: .allow).get()
            _ = try ask(gate, session: "second", answer: nil).get()
            take(gate)
            #expect(gate.apps(for: "s").isEmpty && gate.apps(for: "second").isEmpty)
            #expect(try ask(gate, answer: .allow).get() == [.motion])
        }
        // Also after the agent gave control back itself, and after a no to another question.
        store.save({ var policy = Policy(); policy.controlOn = [CreatorApp.motion.rawValue, CreatorApp.logic.rawValue]; return policy }())
        let gate = gate()
        _ = try ask(gate, answer: .allow).get()
        gate.end(session: "s")
        gate.revoke(session: "s", client: client())
        _ = try ask(gate, answer: .allow).get()
        gate.end(session: "s")
        #expect(throws: BridgeError.self) { try ask(gate, session: "t", apps: ["Logic Pro"], answer: .deny).get() }
        #expect(throws: BridgeError.self) { try ask(gate, session: "u", answer: nil).get() }
    }

    @Test func revokedApprovalAsksAgain() throws {
        let gate = gate()
        _ = try ask(gate, answer: .always).get()
        try gate.change { $0.approvals = [] }
        #expect(throws: BridgeError.self) { try ask(gate, session: "again", answer: .deny).get() }
    }

    @Test func turningAnAppOffEndsControlAtOnce() throws {
        let gate = gate()
        _ = try ask(gate, apps: ["Motion", "Logic Pro"], answer: .allow).get()
        try gate.change { $0.controlOn = [CreatorApp.logic.rawValue] }
        #expect(gate.apps(for: "s") == [.logic])
        #expect(throws: BridgeError.self) { try ask(gate, session: "t", answer: nil).get() }
    }

    @Test func stopAllEndsEverythingUntilResumed() throws {
        let gate = gate()
        _ = try ask(gate, answer: .allow).get()
        Thread.detachNewThread { try? eventually("request") { !gate.requests.isEmpty }; gate.stopAll() }
        #expect(throws: BridgeError.self) { try ask(gate, session: "waiting", client(origin: "2"), answer: nil).get() }
        #expect(gate.apps(for: "s").isEmpty)
        #expect(throws: BridgeError.self) { try ask(gate, answer: nil).get() }
        gate.resume()
        #expect(gate.apps(for: "s").isEmpty)
        #expect(try ask(gate, answer: .allow).get() == [.motion])
    }

    @Test func disconnectingCancelsTheQuestion() throws {
        let gate = gate()
        Thread.detachNewThread { try? eventually("request") { !gate.requests.isEmpty }; gate.end(session: "s") }
        #expect(throws: BridgeError.self) { try ask(gate, answer: nil).get() }
        #expect(gate.requests.isEmpty)
    }

    @Test func badRequestsNeverReachTheUser() {
        for apps in [[], ["Finder"], ["Motion", "System Settings"]] {
            #expect(throws: BridgeError.self) { try ask(gate(), apps: apps, answer: nil).get() }
        }
    }

    @Test func textFromAgentsCannotFakeThePrompt() {
        #expect(Identify.clean("Fix\n\nSigned by Apple\u{202E}\u{200B}\u{7}  now", limit: 100) == "Fix Signed by Apple now")
        #expect(Identify.clean(String(repeating: "a", count: 500), limit: 240).count == 240)
    }

    @Test func everyBackgroundToolBelongsToAnApp() {
        for tool in VideoTools.all + StudioTools.all {
            if case .unknown = ToolOwner(tool.name) { Issue.record("ToolOwner doesn't know \(tool.name)") }
        }
    }
}

@Test func theBorderFollowsItsWindowButNotADesktopSwipe() {
    let wanted = CGRect(x: 464, y: 184, width: 632, height: 570)
    // First time: turned from the top left into AppKit's bottom left.
    let placed = BorderGeometry.corrected(.zero, reported: nil, wanted: wanted, screenHeight: 1100)
    #expect(placed == CGRect(x: 464, y: 1100 - 754, width: 632, height: 570))
    #expect(BorderGeometry.corrected(placed!, reported: wanted, wanted: wanted, screenHeight: 1100) == nil)
    // The window moved 10 to the right and 20 down.
    #expect(BorderGeometry.corrected(placed!, reported: wanted, wanted: wanted.offsetBy(dx: 10, dy: 20), screenHeight: 1100) == placed!.offsetBy(dx: 10, dy: -20))
    // A swipe shifts both alike in the list, so the border stays.
    #expect(BorderGeometry.corrected(placed!, reported: wanted.offsetBy(dx: -900, dy: 0), wanted: wanted.offsetBy(dx: -900, dy: 0), screenHeight: 1100) == nil)
    // Growing downwards keeps the top edge.
    let taller = BorderGeometry.corrected(placed!, reported: wanted, wanted: CGRect(x: 464, y: 184, width: 632, height: 600), screenHeight: 1100)!
    #expect(taller.maxY == placed!.maxY && taller.height == 600)
}

@Test func theBorderStaysOnTheScreen() {
    let screen = CGRect(x: 0, y: 57, width: 1710, height: 1017)
    // Final Cut Pro as it usually is: as large as the screen allows.
    let full = BorderGeometry.shape(around: screen, screen: screen, line: 3, light: 20)
    #expect(full.tight == Set(BorderGeometry.Side.allCases) && screen.contains(full.line.insetBy(dx: -1.5, dy: -1.5)))
    #expect(BorderGeometry.strips(full, depth: 26).allSatisfy { full.line.contains($0.rect) })
    let free = CGRect(x: 300, y: 300, width: 600, height: 400)
    #expect(BorderGeometry.shape(around: free, screen: screen, line: 3, light: 20) == .init(line: free, tight: []))
    let half = BorderGeometry.shape(around: CGRect(x: 0, y: 200, width: 800, height: 600), screen: screen, line: 3, light: 20)
    #expect(half.tight == [.left] && half.line.maxX == 800 && half.line.minX > 0)
}

@Test func aBorderBehindItsWindowIsNoticed() {
    // Seen with Final Cut Pro, which has a second window of one point in front: nothing else in the order changed.
    #expect(BorderGeometry.isCovered(border: 60, window: 24, order: [41, 24, 59, 60]))
    #expect(!BorderGeometry.isCovered(border: 60, window: 24, order: [41, 60, 24, 59]))
    #expect(!BorderGeometry.isCovered(border: 60, window: 24, order: [41, 24]))
}
