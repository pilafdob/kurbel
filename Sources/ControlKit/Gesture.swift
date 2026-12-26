import BridgeCore
import CoreGraphics
import Foundation

/// The small steps that make up a click or a drag. Kept apart from how they are sent, so that the development tests run
/// exactly the sequence the real mechanism uses.
enum Gesture {
    enum Phase: String { case down, move, up }
    struct Step { let phase: Phase, button: Button, point: CGPoint, count: Int, modifiers: Set<Modifier> }

    static func click(at point: CGPoint, _ button: Button, count: Int, _ modifiers: Set<Modifier>, send: (Step) throws -> Void) throws {
        for number in 1...count {
            for phase in [Phase.down, .up] {
                try send(Step(phase: phase, button: button, point: point, count: number, modifiers: modifiers))
                usleep(20_000)
            }
        }
    }

    static func drag(_ corners: [CGPoint], _ modifiers: Set<Modifier>, holdStart: Double, holdEnd: Double, seconds: Double,
                     check: () throws -> Void, send: (Step) throws -> Void) throws {
        func step(_ phase: Phase, _ point: CGPoint) -> Step { Step(phase: phase, button: .left, point: point, count: 1, modifiers: modifiers) }
        func rest(_ seconds: Double) throws {
            let end = Date().addingTimeInterval(seconds)
            repeat { try check(); usleep(20_000) } while Date() < end
        }
        let points = DragPath.points(corners, seconds: seconds)
        try send(step(.down, points[0]))
        do {
            try rest(holdStart)
            for point in points.dropFirst() {
                try check()
                try send(step(.move, point))
                usleep(DragPath.interval)
            }
            try rest(holdEnd)
        } catch {
            // Stopped halfway. Go back to the start and let go there, so nothing ends up moved or stuck to a pressed button.
            try? send(step(.move, points[0]))
            try? send(step(.up, points[0]))
            throw error
        }
        try send(step(.up, points.last!))
    }
}

/// Turns a few points into the small steps a hand would make. Apps ignore or misread a drag that jumps.
enum DragPath {
    static let interval: UInt32 = 12_000

    static func points(_ corners: [CGPoint], seconds: Double) -> [CGPoint] {
        guard corners.count > 1 else { return corners }
        let steps = max(4, Int(seconds * 1_000_000 / Double(interval))), lengths = zip(corners, corners.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        let total = max(1, lengths.reduce(0, +))
        var points = [corners[0]]
        for (index, length) in lengths.enumerated() {
            let count = max(1, Int((Double(steps) * length / total).rounded())), from = corners[index], to = corners[index + 1]
            for step in 1...count {
                let part = CGFloat(step) / CGFloat(count)
                points.append(step == count ? to : CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            }
        }
        return points
    }
}
