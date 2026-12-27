import BridgeCore
import CoreMIDI
import Foundation

/// A virtual Mackie Control. Logic Pro treats it as a hardware mixer: it reports the transport and eight channels, and
/// obeys the buttons and faders. The user adds it once in Logic Pro; `Mixer` says how when it is missing.
final class ControlSurface {
    static let portName = "Kurbel Control"
    static let shared = ControlSurface()

    enum Button: UInt8 {
        case bankLeft = 0x2E, bankRight = 0x2F, cycle = 0x56, metronome = 0x59, rewind = 0x5B, forward = 0x5C, stop = 0x5D, play = 0x5E, record = 0x5F
        case read = 0x4A, write = 0x4B, touch = 0x4D, latch = 0x4E, save = 0x50, undo = 0x51
    }
    /// The first of eight neighbouring notes, one per channel.
    enum Strip: UInt8 { case arm = 0x00, solo = 0x08, mute = 0x10, select = 0x18 }

    private let lock = NSCondition()
    private var client = MIDIClientRef(), source = MIDIEndpointRef(), destination = MIDIEndpointRef()
    private var display = [UInt8](repeating: 0x20, count: 112)
    private var clock = [UInt8](repeating: 0x20, count: 10)
    private var lights: [UInt8: Bool] = [:]
    private var faders = [Int](repeating: 0, count: 9)
    private var lastHeard: Date?
    private var partial: [UInt8] = []
    /// Where outgoing messages go. Tests replace it.
    var transmit: ([UInt8]) -> Void = { _ in }

    // MARK: Ports

    deinit {
        if client != 0 { MIDIClientDispose(client) }
    }

    func start(portName: String = ControlSurface.portName) throws {
        lock.lock(); defer { lock.unlock() }
        guard client == 0 else { return }
        func check(_ status: OSStatus) throws { if status != noErr { throw BridgeError("Could not create the MIDI ports (error \(status)).") } }
        do {
            try check(MIDIClientCreateWithBlock("Kurbel" as CFString, &client, nil))
            try check(MIDISourceCreate(client, portName as CFString, &source))
            try check(MIDIDestinationCreateWithBlock(client, portName as CFString, &destination) { [weak self] packets, _ in
                for packet in packets.unsafeSequence() { self?.receive(Array(packet.bytes())) }
            })
        } catch {
            MIDIClientDispose(client); client = 0
            throw error
        }
        // Temporary test ports must never claim the installed app's IDs.
        if portName == Self.portName {
            MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, 0x4B52424C)
            MIDIObjectSetIntegerProperty(destination, kMIDIPropertyUniqueID, 0x4B52424D)
        }
        transmit = { [source] bytes in
            var list = MIDIPacketList()
            _ = MIDIPacketListAdd(&list, MemoryLayout<MIDIPacketList>.size, MIDIPacketListInit(&list), 0, bytes.count, bytes)
            MIDIReceived(source, &list)
        }
    }

    // MARK: What Logic Pro says

    /// Splits incoming bytes into messages. A long message may arrive in several pieces.
    func receive(_ bytes: [UInt8]) {
        var replies: [[UInt8]] = []
        lock.lock()
        for byte in bytes where byte < 0xF8 {
            if byte >= 0x80, byte != 0xF7 { partial = [byte] } else if !partial.isEmpty { partial.append(byte) }
            if partial.first == 0xF0 {
                if byte == 0xF7 { replies += systemMessage(partial); partial = [] }
            } else if let status = partial.first, partial.count == ([0xC0, 0xD0].contains(status & 0xF0) ? 2 : 3) {
                channelMessage(partial)
                partial = [status]
            }
        }
        lastHeard = Date()
        lock.broadcast()
        lock.unlock()
        replies.forEach(transmit)
    }

    private func channelMessage(_ message: [UInt8]) {
        guard message.count == 3 else { return }
        switch message[0] & 0xF0 {
        case 0x90: lights[message[1]] = message[2] > 0
        case 0x80: lights[message[1]] = false
        case 0xE0 where message[0] & 0x0F < 9: faders[Int(message[0] & 0x0F)] = Int(message[2]) << 7 | Int(message[1])
        case 0xB0 where (0x40...0x49).contains(message[1]): clock[9 - Int(message[1] - 0x40)] = message[2]
        default: break
        }
    }

    /// Answers the question "who are you?" and stores display text.
    private func systemMessage(_ message: [UInt8]) -> [[UInt8]] {
        let header: [UInt8] = [0xF0, 0x00, 0x00, 0x66, 0x14], serial = Array("KURBEL1".utf8)
        guard message.starts(with: header), message.count >= 7 else { return [] }
        switch message[5] {
        case 0x00: return [header + [0x01] + serial + [1, 2, 3, 4, 0xF7]]
        case 0x02: return [header + [0x03] + serial + [0xF7]]
        case 0x12:
            for (index, byte) in message.dropFirst(7).dropLast().enumerated() where Int(message[6]) + index < display.count { display[Int(message[6]) + index] = byte }
        default: break
        }
        return []
    }

    // MARK: What we ask

    func press(_ note: UInt8) { transmit([0x90, note, 0x7F]); transmit([0x90, note, 0x00]) }

    /// Channels 0 to 7, and 8 for the master fader.
    func moveFader(_ channel: Int, to position: Double) {
        let value = Int((min(max(position, 0), 1) * 16383).rounded())
        // Touching the fader first tells Logic Pro that a hand, not automation, moves it.
        transmit([0x90, 0x68 + UInt8(channel), 0x7F])
        transmit([0xE0 | UInt8(channel), UInt8(value & 0x7F), UInt8(value >> 7)])
        transmit([0x90, 0x68 + UInt8(channel), 0x00])
    }

    /// Turns the knob above a channel, which is pan unless the user changed it. Positive steps turn right.
    func turnKnob(_ channel: Int, steps: Int) {
        for _ in 0..<min(abs(steps), 64) { transmit([0xB0, 0x10 + UInt8(channel), steps < 0 ? 0x41 : 0x01]) }
    }

    /// Waits until a condition on the reported state holds. False means it did not in time.
    func wait(_ seconds: TimeInterval, until test: (ControlSurface) -> Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let end = Date().addingTimeInterval(seconds)
        while !test(self) { if !lock.wait(until: end) { return test(self) } }
        return true
    }

    /// These read the state directly, so use them only inside `wait` or `state`.
    func isLit(_ note: UInt8) -> Bool { lights[note] ?? false }
    func fader(_ channel: Int) -> Double { Double(faders[channel]) / 16383 }

    func requireConnection() throws {
        guard CreatorApp.logic.isRunning else { throw BridgeError("Logic Pro is not open.") }
        try start()
        guard wait(3, until: { $0.lastHeard != nil }) else {
            throw BridgeError("Logic Pro is not connected to Kurbel's virtual mixer. The user sets this up once: in Logic Pro choose Control Surfaces > Setup, then New > Install, add Mackie Control, and set both its output and input port to '\(Self.portName)'.")
        }
    }

    var state: JSON {
        lock.lock(); defer { lock.unlock() }
        func text(_ start: Int) -> String { String(decoding: display[start..<start + 7], as: UTF8.self).trimmingCharacters(in: .whitespaces) }
        func light(_ button: Button) -> Bool { isLit(button.rawValue) }
        func position(_ channel: Int) -> Double { (fader(channel) * 1000).rounded() / 1000 }
        let channels = (0..<8).map { index -> JSON in
            let note = UInt8(index)
            return ["channel": index + 1, "name": text(index * 7), "value": text(56 + index * 7), "fader": position(index),
                    "mute": isLit(Strip.mute.rawValue + note), "solo": isLit(Strip.solo.rawValue + note),
                    "armed": isLit(Strip.arm.rawValue + note), "selected": isLit(Strip.select.rawValue + note)]
        }
        return ["playing": light(.play), "recording": light(.record), "cycle": light(.cycle), "metronome": light(.metronome),
                "position": Self.digits(clock), "channels": channels, "master_fader": position(8)]
    }

    /// The clock display gets one character per digit; bit 6 adds a dot after it.
    static func digits(_ bytes: [UInt8]) -> String {
        bytes.map { byte in
            let low = byte & 0x3F, character = low == 0 ? 0x20 : low < 0x20 ? low + 0x40 : low
            return String(UnicodeScalar(character)) + (byte & 0x40 != 0 ? "." : "")
        }.joined().trimmingCharacters(in: .whitespaces)
    }
}
