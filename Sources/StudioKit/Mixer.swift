import BridgeCore
import Foundation

/// Turns requests into presses on the virtual mixer, then checks what Logic Pro reports back.
enum Mixer {
    private static let turn = NSLock()

    static func run(_ args: Arguments, on surface: ControlSurface = .shared) throws -> JSON {
        turn.lock(); defer { turn.unlock() }
        try surface.requireConnection()
        guard let action = args.optionalString("action") else { return surface.state }
        let confirmed = try perform(action, args, on: surface)
        var report = surface.state
        report["confirmed_by_logic"] = confirmed
        return report
    }

    /// Returns whether Logic Pro reported the wanted state. Nil means the action has no state to report.
    static func perform(_ action: String, _ args: Arguments, on surface: ControlSurface) throws -> Any {
        let wanted = args.raw["on"] as? Bool ?? true
        /// Presses a button that toggles, but only when its light is not already as wanted.
        func toggle(_ note: UInt8) -> Bool {
            if surface.wait(0, until: { $0.isLit(note) == wanted }) { return true }
            surface.press(note)
            return surface.wait(2) { $0.isLit(note) == wanted }
        }
        func channel(upTo last: Int = 8) throws -> Int {
            let number = Int(try args.double("channel"))
            guard (1...last).contains(number) else { throw BridgeError("channel must be 1 to \(last).") }
            return number - 1
        }
        func tap(_ button: ControlSurface.Button) -> Any { surface.press(button.rawValue); usleep(300_000); return NSNull() }

        switch action {
        case "play": surface.press(ControlSurface.Button.play.rawValue); return surface.wait(2) { $0.isLit(ControlSurface.Button.play.rawValue) }
        case "record": surface.press(ControlSurface.Button.record.rawValue); return surface.wait(2) { $0.isLit(ControlSurface.Button.record.rawValue) }
        case "stop": surface.press(ControlSurface.Button.stop.rawValue); return surface.wait(2) { !$0.isLit(ControlSurface.Button.play.rawValue) }
        case "cycle": return toggle(ControlSurface.Button.cycle.rawValue)
        case "metronome": return toggle(ControlSurface.Button.metronome.rawValue)
        case "rewind": return tap(.rewind)
        case "forward": return tap(.forward)
        case "undo": return tap(.undo)
        case "save": return tap(.save)
        case "next_channels": return tap(.bankRight)
        case "previous_channels": return tap(.bankLeft)
        case "mute": return toggle(ControlSurface.Strip.mute.rawValue + UInt8(try channel()))
        case "solo": return toggle(ControlSurface.Strip.solo.rawValue + UInt8(try channel()))
        case "arm": return toggle(ControlSurface.Strip.arm.rawValue + UInt8(try channel()))
        case "select": return toggle(ControlSurface.Strip.select.rawValue + UInt8(try channel()))
        case "pan": surface.turnKnob(try channel(), steps: Int(try args.double("steps"))); usleep(300_000); return NSNull()
        case "fader":
            let index = try channel(upTo: 9), position = try args.double("position")
            guard (0...1).contains(position) else { throw BridgeError("position must be 0 to 1.") }
            surface.moveFader(index, to: position)
            // Logic Pro rounds to its own steps.
            return surface.wait(2) { abs($0.fader(index) - position) < 0.02 }
        default: throw BridgeError("Unknown action '\(action)'.")
        }
    }
}
