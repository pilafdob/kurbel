import Foundation
import Testing
@testable import ControlKit

@Suite struct ArbiterCleanupTests {
    @Test(arguments: [false, true])
    func cancellationRemovesQueuedWorkAndFocus(stop: Bool) throws {
        let arbiter = Arbiter(), place = Place(app: "x", window: nil)
        let owner = try arbiter.pass("owner"), guest = try arbiter.pass("guest")
        _ = try arbiter.take(place, owner, seconds: 30, wait: 0)
        arbiter.noteActor(2, guest.session)
        arbiter.noteActor(3, owner.session)
        let done = DispatchGroup()
        try arbiter.hold([1], owner) {
            done.enter()
            Thread.detachNewThread {
                defer { done.leave() }
                let error = refusal { _ = try arbiter.take(place, guest, seconds: 30, wait: 5) }
                #expect(error.contains("Stopped"))
            }
            done.enter()
            Thread.detachNewThread {
                defer { done.leave() }
                let error = refusal { try arbiter.hold([1], guest, timeout: 5) {} }
                #expect(error.contains("Stopped"))
            }
            try #require(eventually { arbiter.queued == 1 && arbiter.currentTurns().first?.waiting == 1 })
            if stop {
                arbiter.stop()
                arbiter.resume()
                #expect(arbiter.currentTurns().isEmpty)
                #expect(arbiter.lastActor(3) == nil)
            } else {
                arbiter.end(guest.session)
                #expect(arbiter.currentTurns().first?.waiting == 0)
                #expect(arbiter.lastActor(3) == owner.session)
                _ = try arbiter.extend(place, owner, seconds: 301)
            }
            #expect(arbiter.queued == 0)
            #expect(arbiter.lastActor(2) == nil)
            #expect(done.wait(timeout: .now() + 2) == .success)
        }
    }

    @Test(arguments: [false, true])
    func cancelledActionKeepsExclusionButLosesFocus(stop: Bool) throws {
        let arbiter = Arbiter(), place = Place(app: "x", window: nil)
        let pass = try arbiter.pass("a")
        _ = try arbiter.take(place, pass, seconds: 30, wait: 0)
        let error = refusal {
            try arbiter.hold([1], pass) {
                try arbiter.whileActing(at: [place], pass) {
                    defer { arbiter.noteActor(1, pass.session) }
                    if stop { arbiter.stop(); arbiter.resume() } else { arbiter.end(pass.session) }
                    #expect(arbiter.currentTurns().isEmpty)
                    let other = try arbiter.pass("b")
                    #expect(throws: (any Error).self) { try arbiter.hold([1], other, timeout: 0) {} }
                    #expect(throws: (any Error).self) { _ = try arbiter.take(place, other, seconds: 30, wait: 0) }
                    try arbiter.check(pass)
                }
            }
        }
        #expect(error.contains("Stopped"))
        #expect(arbiter.lastActor(1) == nil)
        let other = try arbiter.pass("b")
        try arbiter.hold([1], other, timeout: 0) {}
        _ = try arbiter.take(place, other, seconds: 30, wait: 0)
    }
}
