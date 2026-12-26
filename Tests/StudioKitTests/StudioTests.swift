import BridgeCore
import CoreMIDI
import Foundation
import Testing
@testable import StudioKit

@Test func toolNamesAreUnique() { #expect(Set(StudioTools.all.map(\.name)).count == StudioTools.all.count) }

// MARK: MIDI

@Test func midiFileKeepsMusic() throws {
    let data = try MIDIFile.build(Arguments([
        "tempo": 96, "time_signature": "6/8", "markers": [["at": 8, "name": "Refrain ü"]],
        "tracks": [
            ["name": "Piano", "program": 1, "notes": [["pitch": "C3", "at": 0, "duration": 1], ["pitch": "C3", "at": 1, "duration": 300], ["pitch": 67, "at": 0.5, "duration": 0.25, "velocity": 100]],
             "controls": [["controller": 64, "at": 0, "value": 127]]],
            ["name": "Drums", "channel": 10, "notes": [["pitch": 36, "at": 0, "duration": 0.5]]],
        ],
    ]))
    let read = try MIDIFile.inspect(data), tracks = try #require(read["tracks"] as? [JSON])
    #expect((read["tempos"] as? [JSON])?.first?["bpm"] as? Double == 96)
    #expect((read["time_signatures"] as? [JSON])?.first?["value"] as? String == "6/8")
    #expect((read["markers"] as? [JSON])?.first?["name"] as? String == "Refrain ü")
    #expect(tracks.map { $0["name"] as? String } == ["Piano", "Drums"])
    #expect(tracks[0]["notes"] as? Int == 3 && tracks[0]["controls"] as? Int == 1)
    #expect(tracks[0]["pitch_range"] as? [Int] == [60, 67])
    #expect(tracks[0]["ends_at"] as? Double == 301)
    #expect(tracks[1]["channels"] as? [Int] == [10])
}

@Test func repeatedNoteEndsBeforeItRestarts() throws {
    let data = Array(try MIDIFile.build(Arguments(["tracks": [["notes": [["pitch": 60, "at": 1, "duration": 1], ["pitch": 60, "at": 0, "duration": 1]]]]])))
    let off = try #require(data.firstRange(of: [0x80, 60, 0])), second = try #require(data.lastRange(of: [0x90, 60, 80]))
    #expect(off.lowerBound < second.lowerBound)
}

@Test(arguments: [("C3", 60), ("c-2", 0), ("F#2", 54), ("Bb1", 46), ("G8", 127)])
func pitchNames(name: String, number: Int) throws { #expect(try MIDIFile.pitch(name) == number) }

@Test func badMusicIsRefused() {
    for track: JSON in [["notes": [["pitch": "H3", "at": 0, "duration": 1]]], ["notes": [["pitch": 60, "at": -1, "duration": 1]]], ["notes": [["pitch": 60, "at": 0, "duration": 0]]],
                        ["channel": 17], ["program": 0], ["controls": [["controller": 1, "at": 0, "value": 128]]]] {
        #expect(throws: BridgeError.self) { try MIDIFile.build(Arguments(["tracks": [track]])) }
    }
    #expect(throws: BridgeError.self) { try MIDIFile.build(Arguments(["time_signature": "4/5", "tracks": [["name": "x"]]])) }
}

@Test func damagedMIDIIsRefusedWithoutCrashing() throws {
    let whole = try MIDIFile.build(Arguments(["tracks": [["notes": [["pitch": 60, "at": 0, "duration": 1]]]]]))
    for length in 0..<whole.count { #expect(throws: BridgeError.self) { try MIDIFile.inspect(whole.prefix(length)) } }
}

@Test func midiBecomesAudio() throws {
    let temp = try TemporaryDirectory(), midi = temp.url.appendingPathComponent("a.mid"), audio = temp.url.appendingPathComponent("a.wav")
    try MIDIFile.build(Arguments(["tempo": 120, "tracks": [["program": 1, "notes": [["pitch": "C3", "at": 0, "duration": 2]]]]])).write(to: midi)
    let report = try MIDIAudio.render(midi, to: audio)
    #expect(abs((report["seconds"] as! Double) - 2) < 0.1, "one second of music and one to fade")
    #expect(FileManager.default.fileExists(atPath: audio.path))
}

// MARK: Virtual mixer

@Test func mixerReadsWhatLogicSends() {
    let surface = ControlSurface()
    var sent: [[UInt8]] = []
    surface.transmit = { sent.append($0) }
    surface.receive([0xF0, 0, 0, 0x66, 0x14, 0, 0xF7])
    #expect(sent.first?[5] == 1, "a device query gets an answer")

    // Display text in two pieces, with a clock tick in between.
    surface.receive([0xF0, 0, 0, 0x66, 0x14, 0x12, 0] + Array("Piano  Ba".utf8))
    surface.receive([0xF8] + Array("ss   ".utf8) + [0xF7])
    // Running status: two lights with one status byte.
    surface.receive([0x90, 0x5E, 0x7F, 0x11, 0x7F])
    surface.receive([0xE1, 0x7F, 0x7F])
    let state = surface.state, channels = state["channels"] as! [JSON]
    #expect(state["playing"] as? Bool == true)
    #expect(channels[0]["name"] as? String == "Piano" && channels[1]["name"] as? String == "Bass")
    #expect(channels[1]["mute"] as? Bool == true && channels[0]["mute"] as? Bool == false)
    #expect(channels[1]["fader"] as? Double == 1)
}

/// Stands in for Logic Pro: echoes presses as lights and fader moves as positions.
private func echoingSurface() -> (ControlSurface, () -> Int) {
    let surface = ControlSurface()
    var lit = Set<UInt8>(), presses = 0
    surface.transmit = { [unowned surface] message in
        if message[0] == 0x90, message[1] < 0x68, message[2] > 0 {
            presses += 1
            lit.formSymmetricDifference([message[1]])
            surface.receive([0x90, message[1], lit.contains(message[1]) ? 0x7F : 0])
        }
        if message[0] & 0xF0 == 0xE0 { surface.receive(message) }
    }
    return (surface, { presses })
}

@Test func mixerPressesOnlyWhenNeeded() throws {
    let (surface, presses) = echoingSurface()
    let mute = Arguments(["channel": 3, "on": true])
    #expect(try Mixer.perform("mute", mute, on: surface) as? Bool == true)
    #expect(try Mixer.perform("mute", mute, on: surface) as? Bool == true)
    #expect(presses() == 1, "a channel that is already muted is left alone")
    #expect(try Mixer.perform("fader", Arguments(["channel": 1, "position": 0.5]), on: surface) as? Bool == true)
    #expect(throws: BridgeError.self) { try Mixer.perform("mute", Arguments(["channel": 9]), on: surface) }
}

@Test func mixerReportsSilence() throws {
    let surface = ControlSurface()
    #expect(try Mixer.perform("play", Arguments([:]), on: surface) as? Bool == false)
}

/// Through real CoreMIDI ports, playing the part of Logic Pro from a second client.
@Test func mixerPortsCarryMessages() throws {
    let surface = ControlSurface()
    let portName = "Kurbel Test " + UUID().uuidString
    try surface.start(portName: portName)
    defer { withExtendedLifetime(surface) {} }
    func named(_ count: Int, _ get: (Int) -> MIDIEndpointRef) -> MIDIEndpointRef? {
        (0..<count).map(get).first { endpoint in
            var name: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(endpoint, kMIDIPropertyName, &name)
            return name?.takeRetainedValue() as String? == portName
        }
    }
    let input = try #require(named(MIDIGetNumberOfDestinations(), MIDIGetDestination)), output = try #require(named(MIDIGetNumberOfSources(), MIDIGetSource))
    var client = MIDIClientRef(), sender = MIDIPortRef(), listener = MIDIPortRef()
    try #require(MIDIClientCreateWithBlock("test" as CFString, &client, nil) == noErr)
    defer { MIDIClientDispose(client) }
    try #require(MIDIOutputPortCreate(client, "out" as CFString, &sender) == noErr)
    let heard = DispatchSemaphore(value: 0)
    MIDIInputPortCreateWithBlock(client, "in" as CFString, &listener) { packets, _ in
        for packet in packets.unsafeSequence() where Array(packet.bytes()).starts(with: [0xF0, 0, 0, 0x66, 0x14, 1]) { heard.signal() }
    }
    try #require(MIDIPortConnectSource(listener, output, nil) == noErr)
    let query: [UInt8] = [0xF0, 0, 0, 0x66, 0x14, 0, 0xF7]
    var list = MIDIPacketList()
    _ = MIDIPacketListAdd(&list, MemoryLayout<MIDIPacketList>.size, MIDIPacketListInit(&list), 0, query.count, query)
    try #require(MIDISend(sender, input, &list) == noErr)
    #expect(heard.wait(timeout: .now() + 5) == .success, "the answer to a device query comes back through the port")
}

// MARK: Scripting

private func dictionary() throws -> ScriptingDictionary {
    try ScriptingDictionary(XMLDocument(xmlString: """
        <dictionary><suite name="s" code="ssss">
        <enumeration name="blend mode" code="xxxx"><enumerator name="hard light" code="Bmhl"/></enumeration>
        <class name="layer" code="PrLr"><property name="opacity" code="Opct" type="integer"/><property name="blend mode" code="Lrbm" type="blend mode"/></class>
        <class name="text layer" code="PrTx" inherits="layer"><contents name="text content" code="Tact" type="rich text"/></class>
        <command name="crop" code="PProcrop"><parameter name="bounds" code="pbnd"><type type="integer" list="yes"/></parameter></command>
        </suite></dictionary>
        """))
}

@Test func dictionaryFindsInheritedNames() throws {
    let terms = try dictionary()
    #expect(try terms.property("blend_mode", of: "text layer").code == "Lrbm")
    #expect(try terms.property("text_content", of: "text layer").code == "Tact")
    #expect(try terms.value("Hard_Light", in: "blend mode") == "Bmhl")
    #expect(terms.commands["crop"]?.parameters["bounds"]?.types == ["list of integer"])
    #expect(throws: BridgeError.self) { try terms.property("size", of: "layer") }
}

@Test func valuesSurviveTheTrip() throws {
    let app = ScriptedApp.pixelmator
    let text = "\"quoted\" \\ & end tell\ndo shell script \"x\" 🎬"
    #expect(app.decode(NSAppleEventDescriptor(string: text)) as? String == text)
    #expect(try ScriptedApp.channels("#FF8800") == [65535, 34952, 0])
    #expect(try ScriptedApp.channels("#00000080") == [0, 0, 0, 32896])
    #expect("PProcrop".prefix(4) == "PPro" && "ID  ".fourCharCode.text == "ID  ")
}

@Test(.enabled(if: CreatorApp.pixelmator.url != nil)) func pixelmatorStepsExistInTheInstalledApp() throws {
    let terms = try ScriptedApp.pixelmator.dictionary()
    for (step, command) in Pixelmator.commands { #expect(terms.commands[command.name] != nil, "\(step)") }
    #expect(try ScriptedApp.pixelmator.encode("hard_light", as: ["blend mode"], label: "x").enumCodeValue == "Bmhl".fourCharCode)
    for topic in ["effects", "adjust", "style", "text_style", "layers", "steps"] { #expect(!(try Pixelmator.reference(topic) as! JSON).isEmpty) }
}

@Test(.enabled(if: CreatorApp.keynote.url != nil)) func exportFormatsExistInTheInstalledApps() throws {
    for kind in IWork.kinds.values {
        for name in Set(kind.formats.values) { _ = try kind.app.dictionary().value(name, in: "export format") }
    }
    #expect(throws: BridgeError.self) { try ScriptedApp.keynote.record(["movie_codec": "nonsense"], kind: "export options") }
}
