import BridgeCore
import CoreGraphics
import Foundation
import Testing
@testable import ControlKit

@Test func toolNamesAreUnique() {
    let names = (ControlTools.all + ControlTools.coordination).map(\.name)
    #expect(Set(names).count == names.count)
}

// MARK: Lanes

@Suite struct Lanes {
    let arbiter = Arbiter()

    @Test func agentsAlternateInsteadOfOneDrainingItsQueue() throws {
        let order = Box<[String]>([]), greedy = try arbiter.pass("greedy"), other = try arbiter.pass("other")
        let gate = DispatchSemaphore(value: 0), group = DispatchGroup()
        func queue(_ pass: Arbiter.Pass, _ expected: Int) {
            group.enter()
            Thread.detachNewThread { try? arbiter.hold([1], pass) { order.change { $0.append(pass.session) } }; group.leave() }
            #expect(eventually { arbiter.queued == expected })
        }
        Thread.detachNewThread { try? arbiter.hold([1], greedy) { gate.wait() } }
        #expect(eventually { refusal { try arbiter.hold([1], other, timeout: 0) {} } != "" })
        for count in 1...4 { queue(greedy, count) }
        queue(other, 5); queue(other, 6)
        gate.signal(); group.wait()
        #expect(order.value == ["other", "greedy", "other", "greedy", "greedy", "greedy"])
    }

    @Test func stoppingWakesThoseWaitingAndOldPassesStayDead() throws {
        let pass = try arbiter.pass("a"), waiting = try arbiter.pass("b"), gate = DispatchSemaphore(value: 0), message = Box("")
        Thread.detachNewThread { try? arbiter.hold([1], pass) { gate.wait() } }
        #expect(eventually { refusal { try arbiter.hold([1], pass, timeout: 0) {} } != "" })
        Thread.detachNewThread { message.change { $0 = refusal { try arbiter.hold([1], waiting) {} } } }
        #expect(eventually { arbiter.queued == 1 })
        arbiter.stop()
        #expect(eventually { message.value.contains("Stopped") })
        #expect(refusal { _ = try arbiter.pass("c") }.contains("ask them"))
        arbiter.resume()
        gate.signal()
        #expect(refusal { try arbiter.check(waiting) }.contains("Stopped"))
        #expect(refusal { try arbiter.check(try arbiter.pass("b")) } == "")
    }
}

// MARK: Turns

@Suite struct Turns {
    let arbiter = Arbiter()
    let app = Place(app: "x", window: nil), first = Place(app: "x", window: 1), second = Place(app: "x", window: 2)

    @Test func anAppAndItsWindowsExcludeEachOther() throws {
        let a = try arbiter.pass("a"), b = try arbiter.pass("b")
        _ = try arbiter.take(first, a, seconds: 30, wait: 0, task: "cutting")
        #expect(refusal { _ = try arbiter.take(first, b, seconds: 30, wait: 0) }.contains("cutting"))
        #expect(refusal { _ = try arbiter.take(app, b, seconds: 30, wait: 0) }.contains("Not your turn"))
        _ = try arbiter.take(second, b, seconds: 30, wait: 0)
        _ = try arbiter.take(Place(app: "y", window: nil), b, seconds: 30, wait: 0)
        #expect(arbiter.currentTurns().count == 3)
        #expect(arbiter.release(app, "a") == 1)
        #expect(refusal { _ = try arbiter.take(app, a, seconds: 30, wait: 0) }.contains("Not your turn"))
        arbiter.end("b")
        #expect(refusal { _ = try arbiter.take(app, a, seconds: 30, wait: 0) } == "")
    }

    @Test func thoseWaitingAreServedInOrderAndTheHolderCannotJumpTheQueue() throws {
        let order = Box<[String]>([]), holder = try arbiter.pass("a"), group = DispatchGroup()
        _ = try arbiter.take(app, holder, seconds: 60, wait: 0)
        for (number, name) in ["b", "c", "a"].enumerated() {
            if name == "a" { #expect(arbiter.release(app, "a") == 1) }
            let pass = try arbiter.pass(name)
            group.enter()
            Thread.detachNewThread {
                if (try? arbiter.take(app, pass, seconds: 60, wait: 10)) != nil { order.change { $0.append(name) }; usleep(50_000); _ = arbiter.release(app, name) }
                group.leave()
            }
            if name != "a" { #expect(eventually { arbiter.currentTurns().first?.waiting == number + 1 }) }
        }
        group.wait()
        #expect(order.value == ["b", "c", "a"])
    }

    @Test func aTurnRunsOutAndCannotBeExtendedAfterwards() throws {
        let a = try arbiter.pass("a"), b = try arbiter.pass("b")
        _ = try arbiter.take(app, a, seconds: 0.2, wait: 0)
        _ = try arbiter.extend(app, a, seconds: 0.4)
        _ = try arbiter.take(app, b, seconds: 30, wait: 3)
        #expect(refusal { _ = try arbiter.extend(app, a, seconds: 30) }.contains("do not have this turn"))
    }

    @Test func extendingEndsWhenOthersWait() throws {
        let a = try arbiter.pass("a"), b = try arbiter.pass("b")
        _ = try arbiter.take(app, a, seconds: 60, wait: 0)
        _ = try arbiter.extend(app, a, seconds: 301)
        Thread.detachNewThread { _ = try? arbiter.take(app, b, seconds: 1, wait: 3) }
        #expect(eventually { arbiter.currentTurns().first?.waiting == 1 })
        #expect(refusal { _ = try arbiter.extend(app, a, seconds: 301) }.contains("waiting"))
        arbiter.end("a")
    }

    @Test func aTurnStartsOnlyAfterARunningActionEnds() throws {
        let a = try arbiter.pass("a"), b = try arbiter.pass("b"), started = DispatchSemaphore(value: 0), ended = Box(false)
        Thread.detachNewThread { try? arbiter.whileActing(at: [first], a) { started.signal(); usleep(300_000); ended.change { $0 = true } } }
        started.wait()
        #expect(refusal { _ = try arbiter.take(app, b, seconds: 5, wait: 0) }.contains("Not your turn"))
        _ = try arbiter.take(app, b, seconds: 5, wait: 5)
        #expect(ended.value)
        #expect(refusal { try arbiter.whileActing(at: [first], a) {} }.contains("Another agent has the turn"))
    }

    @Test func toolsWorkWithoutAccessToTheApp() throws {
        let world = World(), engine = Engine.simulated(world)
        world.access = false; world.canCapture = false
        #expect(try engine.call("agent-a", "turn_take", ["app": "bank", "seconds": 30, "task": "line one\nline two"]).contains("\"holder\" : \"you\""))
        #expect(refusal { try engine.call("agent-b", "turn_take", ["app": "Bank"]) }.contains("Not your turn"))
        #expect(try engine.call("agent-b", "turn_list").contains("line one line two"))
        #expect(try engine.call("agent-a", "turn_release", ["app": "test.bank"]) == "Released.")
        #expect(refusal { try engine.call("agent-a", "turn_take", ["app": "One", "window": 2]) }.contains("no such window"))
    }
}

// MARK: Pictures and input

@Test func picturesShowWhereSomethingChanged() {
    let before = Picture(width: 50, height: 40, pixels: [UInt8](repeating: 100, count: 2000))
    var after = before
    #expect(before.change(to: after) == nil)
    for y in 10..<20 { for x in 20..<30 { after.pixels[y * 50 + x] = 200 } }
    #expect(before.change(to: after) == CGRect(x: 80, y: 40, width: 40, height: 40))
    #expect(!before.same(as: after, around: CGPoint(x: 100, y: 60)))
    #expect(before.same(as: after, around: CGPoint(x: 10, y: 150)))
    // A text cursor, one cell wide, does not count.
    var cursor = before
    for y in 10..<15 { cursor.pixels[y * 50 + 25] = 200 }
    #expect(before.same(as: cursor, around: CGPoint(x: 100, y: 50)))
}

@Test func dragsMoveInSmallStepsThroughEveryCorner() {
    let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 50)], points = DragPath.points(corners, seconds: 0.4)
    #expect(points.first == corners[0] && points.last == corners[2] && points.contains(corners[1]))
    #expect(zip(points, points.dropFirst()).allSatisfy { hypot($1.x - $0.x, $1.y - $0.y) < 6 })
}

@Test func keyCombinations() throws {
    let (key, modifiers) = try Engine.combination("Cmd+Shift+Z")
    #expect(key == "z" && modifiers == [.cmd, .shift])
    #expect(refusal { _ = try Engine.combination("hyper+z") }.contains("Unknown modifier"))
    #expect(refusal { _ = try Engine.combination("cmd+") }.contains("plus"))
}

// MARK: Several agents at once

@Suite struct Agents {
    let world = World()
    let engine: Engine
    init() { engine = Engine.simulated(world) }

    private func ref(_ agent: String, _ window: Int, _ label: String) throws -> String {
        let line = try engine.call(agent, "screen_look", ["window": window, "image": false]).split(separator: "\n").first { $0.contains("\"\(label)\"") }
        return String(try #require(line).split(separator: " ")[0])
    }

    @Test func eightAgentsDragInTwoAppsWithoutMixing() {
        let failures = Box<[String]>([])
        inParallel(8) { number in
            let window = number % 2 + 1, clip = number / 2, agent = "agent\(number)"
            do {
                let ref = try self.ref(agent, window, "clip\(clip)")
                for _ in 0..<3 { try engine.call(agent, "screen_drag", ["window": window, "ref": ref, "by": [4, 40], "seconds": 0.1]) }
            } catch { failures.change { $0.append("\(error)") } }
        }
        #expect(failures.value.isEmpty, "\(failures.value)")
        #expect(world.mixed == 0)
        #expect(world.mostAtOnce == 2)
        #expect(world.dropped.count == 24)
        for window: CGWindowID in [1, 2] { for clip in 0..<4 { #expect(world.at(window, clip).y.rounded() == 150 && world.at(window, clip).x.rounded() == Double(clip * 80 + 42)) } }
    }

    @Test func coordinatesAreRefusedAfterAnotherAgentsChangeButNotAfterOnesOwn() throws {
        try engine.call("a", "screen_look", ["window": 1]); try engine.call("b", "screen_look", ["window": 1])
        #expect(try engine.call("a", "screen_drag", ["window": 1, "from": [30, 30], "to": [30, 100], "seconds": 0.1]).contains("window changed"))
        #expect(refusal { try engine.call("b", "screen_click", ["window": 1, "at": [110, 30]]) }.contains("Another agent changed"))
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [110, 30]]) } == "")
        try engine.call("b", "screen_look", ["window": 1])
        #expect(refusal { try engine.call("b", "screen_click", ["window": 1, "at": [110, 30]]) } == "")
    }

    @Test func coordinatesAreRefusedWhereTheUserChangedSomething() throws {
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [110, 30]]) }.contains("Look at window"))
        try engine.call("a", "screen_look", ["window": 1])
        world.edit(1, 1) { $0.y = 150 }
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [110, 30]]) }.contains("changed after you looked"))
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [190, 30]]) } == "")
        // The agent's own action must not hide what the user did elsewhere.
        try engine.call("a", "screen_drag", ["window": 1, "from": [270, 30], "to": [270, 100], "seconds": 0.1])
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [110, 30]]) }.contains("changed after you looked"))
        world.frames[1]!.size.width = 420
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [190, 30]]) }.contains("changed size"))
    }

    @Test func refsFollowAMovedElementButNotADifferentOne() throws {
        let ref = try ref("a", 1, "clip1")
        world.edit(1, 1) { $0.y = 150 }
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "ref": ref]) } == "")
        #expect(refusal { try engine.call("a", "screen_click", ["window": 2, "ref": ref]) }.contains("not an element you were shown"))
        #expect(refusal { try engine.call("b", "screen_click", ["window": 1, "ref": ref]) }.contains("not an element you were shown"))
        world.edit(1, 1) { $0.label = "other" }
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "ref": ref]) }.contains("something else"))
    }

    @Test func passwordsAndDisabledElementsAreRefused() throws {
        let field = try ref("a", 1, "clip0")
        // Custom views often say "not enabled" although they work.
        world.edit(1, 2) { $0.enabled = false }
        try engine.call("a", "screen_click", ["window": 1, "at": [190, 30]])
        world.edit(1, 1) { $0.kind = "button" }
        let button = try ref("a", 1, "clip1")
        world.edit(1, 0) { $0.secure = true }; world.edit(1, 1) { $0.enabled = false }
        #expect(refusal { try engine.call("a", "screen_type", ["window": 1, "ref": field, "text": "x"]) }.contains("password"))
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [30, 30]]) }.contains("password"))
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "ref": button]) }.contains("disabled"))
        try engine.call("a", "screen_click", ["window": 1, "at": [190, 30]])
        world.focusIsSecure = true
        #expect(refusal { try engine.call("a", "screen_type", ["window": 1, "text": "x"]) }.contains("password"))
        #expect(world.typed.isEmpty)
    }

    @Test func typingWithoutAPlaceIsOnlyForWhoActedLast() throws {
        try engine.call("a", "screen_look", ["window": 1]); try engine.call("b", "screen_look", ["window": 1])
        try engine.call("a", "screen_click", ["window": 1, "at": [30, 30]]); try engine.call("b", "screen_click", ["window": 1, "at": [110, 30]])
        #expect(refusal { try engine.call("a", "screen_type", ["window": 1, "text": "from a"]) }.contains("not the last to act"))
        #expect(refusal { try engine.call("a", "screen_batch", ["steps": [["do": "click", "window": 1, "at": [30, 30]], ["do": "type", "window": 1, "text": "from a"]]]) } == "")
        #expect(world.typed == ["from a"])
    }

    @Test func aTurnKeepsOthersFromActing() throws {
        try engine.call("a", "screen_look", ["window": 1]); try engine.call("b", "screen_look", ["window": 1])
        try engine.call("a", "turn_take", ["app": "One", "window": 1])
        #expect(refusal { try engine.call("b", "screen_click", ["window": 1, "at": [30, 30]]) }.contains("Another agent has the turn"))
        #expect(refusal { try engine.call("b", "screen_menu", ["app": "One", "path": ["Edit", "Undo"]]) }.contains("Another agent has the turn"))
        #expect(refusal { try engine.call("b", "screen_menu", ["app": "Two", "path": ["Edit", "Undo"]]) } == "")
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [30, 30]]) } == "")
    }

    @Test func stoppingHalfwayPutsTheClipBack() throws {
        let ref = try ref("a", 1, "clip0"), message = Box("")
        Thread.detachNewThread { message.change { $0 = refusal { try engine.call("a", "screen_drag", ["window": 1, "ref": ref, "by": [0, 100], "seconds": 5]) } } }
        #expect(eventually { world.at(1, 0).y > 30 })
        engine.arbiter.stop()
        #expect(eventually { message.value.contains("Stopped") })
        #expect(world.at(1, 0).y == 30 && world.dropped.isEmpty)
        engine.arbiter.resume()
        #expect(refusal { try engine.call("a", "screen_drag", ["window": 1, "ref": ref, "by": [0, 100], "seconds": 0.1]) } == "")
    }

    @Test func accessEndedDuringADragStopsIt() throws {
        let ref = try ref("a", 1, "clip0"), message = Box("")
        Thread.detachNewThread { message.change { $0 = refusal { try engine.call("a", "screen_drag", ["window": 1, "ref": ref, "by": [0, 100], "seconds": 5]) } } }
        #expect(eventually { world.at(1, 0).y > 30 })
        engine.isAllowed = { session, _ in session != "a" }
        #expect(eventually { message.value.contains("ended your access") })
        #expect(world.at(1, 0).y == 30)
    }

    @Test func onlyAllowedAppsCanBeSeenOrTouched() throws {
        world.frames[3] = CGRect(x: 0, y: 0, width: 300, height: 300)
        engine.isAllowed = { session, app in app == "test.two" && session == "b" }
        #expect(try !engine.call("b", "screen_apps").contains("Bank"))
        for (agent, window) in [("b", 3), ("b", 1), ("a", 2)] {
            #expect(refusal { try engine.call(agent, "screen_look", ["window": window]) }.contains("may not operate"))
            #expect(refusal { try engine.call(agent, "screen_click", ["window": window, "at": [30, 30]]) }.contains("may not operate"))
        }
        #expect(refusal { try engine.call("b", "screen_menu", ["app": "Bank", "path": ["File", "Pay"]]) }.contains("No running app"))
        #expect(refusal { try engine.call("b", "screen_key", ["window": 2, "keys": "cmd+q"]) }.contains("cannot be quit"))
        #expect(refusal { try engine.call("b", "screen_menu", ["app": "Two", "path": ["Two", "Quit Two"]]) }.contains("cannot be quit"))
    }

    @Test func missingAccessIsExplainedAndLookingStillWorks() throws {
        world.access = false
        #expect(try engine.call("a", "screen_look", ["window": 1]).contains("No element list. no access to One"))
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [30, 30]]) }.contains("no access to One"))
    }

    @Test func withoutPicturesAgentsWorkWithRefsOnly() throws {
        world.canCapture = false
        let seen = try engine.call("a", "screen_look", ["window": 1])
        #expect(seen.contains("No picture. cannot capture") && seen.contains("clip0"))
        #expect(refusal { try engine.call("a", "screen_look", ["window": 1, "elements": false]) }.contains("cannot capture"))
        #expect(refusal { try engine.call("a", "screen_look", ["window": 1, "zoom": [0, 0, 50, 50]]) }.contains("cannot capture"))
        #expect(refusal { try engine.call("a", "screen_click", ["window": 1, "at": [30, 30]]) }.contains("Use a ref"))
        #expect(refusal { try engine.call("a", "screen_drag", ["window": 1, "ref": try ref("a", 1, "clip0"), "to": [30, 90]]) }.contains("Use a ref"))
        #expect(world.dropped.isEmpty)
        #expect(try engine.call("a", "screen_click", ["window": 1, "ref": try ref("a", 1, "clip0")]).contains("unknown"))
        world.access = false
        #expect(refusal { try engine.call("a", "screen_look", ["window": 1]) }.contains("Nothing to see"))
    }

    @Test func reportsWhatWasSeenRatherThanWhatWasSent() throws {
        let ref = try ref("a", 1, "clip0")
        world.ignoresInput = true
        #expect(try engine.call("a", "screen_drag", ["window": 1, "ref": ref, "by": [0, 50]]).contains("none seen"))
        world.canCapture = false
        #expect(try engine.call("a", "screen_drag", ["window": 1, "ref": ref, "by": [0, 50]]).contains("unknown"))
    }

    @Test func aBatchStopsAtItsFirstFailureAndSaysHowFarItGot() throws {
        let ref = try ref("a", 1, "clip0")
        let message = refusal { try engine.call("a", "screen_batch", ["steps": [["do": "drag", "window": 1, "ref": ref, "by": [0, 40], "seconds": 0.1], ["do": "click", "window": 1, "ref": "e99"],
                                                                                   ["do": "drag", "window": 1, "ref": ref, "by": [0, 40]]]]) }
        #expect(message.contains("Step 2 (click) failed") && message.contains("window changed") && message.contains("Steps not tried: 1"))
        #expect(world.dropped == ["clip0"])
    }
}

@Test func menuShortcutsAreReadLikeTheMenuShowsThem() {
    #expect(Shortcut(character: "Z", bits: 1) == Shortcut("z", [.cmd, .shift]))
    #expect(Shortcut(character: "e", bits: 0) == Shortcut("e", [.cmd]))
    #expect(Shortcut(character: " ", bits: 8) == Shortcut("space", []))
    #expect(Shortcut(character: "+", bits: 6) == Shortcut("plus", [.cmd, .alt, .ctrl]))
    #expect(Shortcut(character: "", bits: 0) == nil)
}
