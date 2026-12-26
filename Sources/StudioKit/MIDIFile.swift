import BridgeCore
import Foundation

/// Writes and reads standard MIDI files. Times are in quarter notes ("beats"), which is what Logic shows in 4/4.
enum MIDIFile {
    static let ticksPerBeat = 480

    private struct Event { let tick: Int, order: Int, bytes: [UInt8] }

    // MARK: Writing

    static func build(_ args: Arguments) throws -> Data {
        var conductor: [Event] = []
        for tempo in args.list("tempos").isEmpty ? [Arguments(["at": 0, "bpm": args.optionalDouble("tempo") ?? 120])] : args.list("tempos") {
            let bpm = try tempo.double("bpm")
            guard (5...990).contains(bpm) else { throw BridgeError("Tempo must be 5 to 990 beats per minute, not \(bpm).") }
            conductor.append(Event(tick: try tick(tempo, "at"), order: 0, bytes: [0xFF, 0x51] + [3] + big(Int((60_000_000 / bpm).rounded()), 3)))
        }
        for change in args.list("time_signatures").isEmpty ? [Arguments(["at": 0, "value": args.optionalString("time_signature") ?? "4/4"])] : args.list("time_signatures") {
            let value = try change.string("value"), parts = value.split(separator: "/").compactMap { Int($0) }
            guard parts.count == 2, (1...99).contains(parts[0]), [1, 2, 4, 8, 16, 32].contains(parts[1]) else {
                throw BridgeError("'\(value)' is not a time signature. Use a form such as 6/8.")
            }
            conductor.append(Event(tick: try tick(change, "at"), order: 0, bytes: [0xFF, 0x58, 4, UInt8(parts[0]), UInt8(parts[1].trailingZeroBitCount), 24, 8]))
        }
        for marker in args.list("markers") {
            conductor.append(Event(tick: try tick(marker, "at"), order: 0, bytes: meta(0x06, try marker.string("name"))))
        }

        let tracks = args.list("tracks")
        guard !tracks.isEmpty, tracks.count <= 256 else { throw BridgeError("Give 1 to 256 tracks.") }
        var chunks = [chunk(conductor)]
        for (index, track) in tracks.enumerated() {
            do { chunks.append(chunk(try events(of: track, index: index))) } catch { throw BridgeError("Track \(index + 1): \(error)") }
        }
        var file = Data("MThd".utf8)
        file.append(contentsOf: big(6, 4) + big(1, 2) + big(chunks.count, 2) + big(ticksPerBeat, 2))
        chunks.forEach { file.append($0) }
        return file
    }

    private static func events(of track: Arguments, index: Int) throws -> [Event] {
        // Channel 10 is for drums, so tracks without a channel skip it.
        let free = [1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16]
        let channel = UInt8(try whole(track.optionalDouble("channel") ?? Double(free[index % free.count]), 1...16, "channel") - 1)
        var events = [Event(tick: 0, order: 0, bytes: meta(0x03, track.optionalString("name") ?? "Track \(index + 1)"))]
        if let program = track.optionalDouble("program") {
            events.append(Event(tick: 0, order: 1, bytes: [0xC0 | channel, UInt8(try whole(program, 1...128, "program") - 1)]))
        }
        for control in track.list("controls") {
            let number = try whole(try control.double("controller"), 0...127, "controller"), value = try whole(try control.double("value"), 0...127, "value")
            events.append(Event(tick: try tick(control, "at"), order: 1, bytes: [0xB0 | channel, UInt8(number), UInt8(value)]))
        }
        for note in track.list("notes") {
            let key = UInt8(try pitch(note.raw["pitch"])), start = try tick(note, "at"), length = try note.double("duration")
            guard length > 0, length < 1_000_000 else { throw BridgeError("A note's duration must be above 0.") }
            let velocity = UInt8(try whole(note.optionalDouble("velocity") ?? 80, 1...127, "velocity"))
            events.append(Event(tick: start, order: 3, bytes: [0x90 | channel, key, velocity]))
            events.append(Event(tick: start + max(1, Int((length * Double(ticksPerBeat)).rounded())), order: 2, bytes: [0x80 | channel, key, 0]))
        }
        return events
    }

    /// A MIDI number, or a name in Logic's convention, where C3 is middle C (60).
    static func pitch(_ value: Any?) throws -> Int {
        if let number = value as? NSNumber { return try whole(number.doubleValue, 0...127, "pitch") }
        guard let name = value as? String, let match = name.wholeMatch(of: #/([A-Ga-g])([#b]?)(-?\d)/#), let octave = Int(match.3) else {
            throw BridgeError("A pitch is a number from 0 to 127, or a name such as C3 (middle C, 60), F#2 or Bb1.")
        }
        let steps = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        let accidental = match.2 == "#" ? 1 : match.2 == "b" ? -1 : 0
        return try whole(Double((octave + 2) * 12 + steps[match.1.uppercased()]! + accidental), 0...127, "pitch")
    }

    private static func whole(_ value: Double, _ range: ClosedRange<Int>, _ label: String) throws -> Int {
        guard value >= Double(range.lowerBound), value <= Double(range.upperBound) else {
            throw BridgeError("\(label) must be \(range.lowerBound) to \(range.upperBound), not \(value).")
        }
        return Int(value.rounded())
    }

    private static func tick(_ item: Arguments, _ key: String) throws -> Int {
        let beats = item.optionalDouble(key) ?? 0
        guard beats >= 0, beats < 1_000_000 else { throw BridgeError("'\(key)' must be 0 or more beats.") }
        return Int((beats * Double(ticksPerBeat)).rounded())
    }

    private static func meta(_ kind: UInt8, _ text: String) -> [UInt8] { [0xFF, kind] + variable(text.utf8.count) + Array(text.utf8) }

    /// Sorts events and writes each with the time since the previous one. Notes end before new ones start.
    private static func chunk(_ events: [Event]) -> Data {
        let sorted = events.enumerated().sorted { ($0.element.tick, $0.element.order, $0.offset) < ($1.element.tick, $1.element.order, $1.offset) }
        var body: [UInt8] = [], now = 0
        for event in sorted.map(\.element) {
            body += variable(event.tick - now) + event.bytes
            now = event.tick
        }
        body += [0, 0xFF, 0x2F, 0]
        return Data("MTrk".utf8) + Data(big(body.count, 4)) + Data(body)
    }

    private static func big(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).reversed().map { UInt8(value >> ($0 * 8) & 0xFF) } }

    private static func variable(_ value: Int) -> [UInt8] {
        var bytes = [UInt8(value & 0x7F)], rest = value >> 7
        while rest > 0 { bytes.insert(UInt8(rest & 0x7F) | 0x80, at: 0); rest >>= 7 }
        return bytes
    }

    // MARK: Reading

    /// Summary of a MIDI file: tempo, signatures, markers and what each track holds.
    static func inspect(_ data: Data) throws -> JSON {
        var reader = Reader(bytes: Array(data))
        guard try reader.text(4) == "MThd", try reader.number(4) == 6 else { throw BridgeError("This is not a standard MIDI file.") }
        let format = try reader.number(2), count = try reader.number(2), division = try reader.number(2)
        guard division & 0x8000 == 0, division > 0 else { throw BridgeError("MIDI files timed in SMPTE frames are not supported.") }
        func beats(_ tick: Int) -> Double { (Double(tick) / Double(division) * 1000).rounded() / 1000 }

        var tempos: [JSON] = [], signatures: [JSON] = [], markers: [JSON] = [], tracks: [JSON] = []
        for _ in 0..<count {
            let kind = try reader.text(4), length = try reader.number(4), end = reader.position + length
            guard end <= reader.bytes.count else { throw BridgeError("The MIDI file is cut off.") }
            guard kind == "MTrk" else { reader.position = end; continue }
            var now = 0, status = 0, notes = 0, controls = 0, last = 0, low = 128, high = -1
            var name: String?, channels = Set<Int>(), programs = Set<Int>()
            while reader.position < end {
                now += try reader.variable()
                if try reader.peek() >= 0x80 { status = try reader.number(1) }
                if status == 0xFF {
                    let type = try reader.number(1), size = try reader.variable(), body = try reader.take(size)
                    let text = String(decoding: body, as: UTF8.self)
                    switch type {
                    case 0x03: name = text
                    case 0x06: markers.append(["at": beats(now), "name": text])
                    case 0x51 where size == 3:
                        let micros = body.reduce(0) { $0 << 8 + Int($1) }
                        if micros > 0 { tempos.append(["at": beats(now), "bpm": (60_000_000_000 / Double(micros)).rounded() / 1000]) }
                    case 0x58 where size == 4: signatures.append(["at": beats(now), "value": "\(body[0])/\(1 << Int(min(body[1], 7)))"])
                    default: break
                    }
                } else if status == 0xF0 || status == 0xF7 {
                    let size = try reader.variable()
                    _ = try reader.take(size)
                } else {
                    guard status >= 0x80 else { throw BridgeError("The MIDI file is damaged.") }
                    let first = try reader.number(1), second = [0xC0, 0xD0].contains(status & 0xF0) ? 0 : try reader.number(1)
                    switch status & 0xF0 {
                    case 0x90 where second > 0: notes += 1; low = min(low, first); high = max(high, first)
                    case 0xB0: controls += 1
                    case 0xC0: programs.insert(first + 1)
                    default: break
                    }
                    channels.insert(status & 0x0F + 1)
                    last = now
                }
            }
            reader.position = end
            guard name != nil || last > 0 || notes > 0 else { continue }
            var track: JSON = ["name": name ?? "", "notes": notes, "controls": controls, "channels": channels.sorted(), "programs": programs.sorted(), "ends_at": beats(last)]
            if notes > 0 { track["pitch_range"] = [low, high] }
            tracks.append(track)
        }
        return ["format": format, "tempos": tempos, "time_signatures": signatures, "markers": markers, "tracks": tracks]
    }

    private struct Reader {
        let bytes: [UInt8]
        var position = 0

        func peek() throws -> UInt8 {
            guard position < bytes.count else { throw BridgeError("The MIDI file is cut off.") }
            return bytes[position]
        }
        mutating func take(_ count: Int) throws -> [UInt8] {
            guard count >= 0, position + count <= bytes.count else { throw BridgeError("The MIDI file is cut off.") }
            defer { position += count }
            return Array(bytes[position..<position + count])
        }
        mutating func number(_ count: Int) throws -> Int { try take(count).reduce(0) { $0 << 8 + Int($1) } }
        mutating func text(_ count: Int) throws -> String { String(decoding: try take(count), as: UTF8.self) }
        mutating func variable() throws -> Int {
            var value = 0
            for _ in 0..<4 {
                let byte = try number(1)
                value = value << 7 | byte & 0x7F
                if byte < 0x80 { return value }
            }
            throw BridgeError("The MIDI file is damaged.")
        }
    }
}
