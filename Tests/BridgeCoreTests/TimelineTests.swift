import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import BridgeCore

private let noProbe: (URL) throws -> MediaInfo = { _ in
    var info = MediaInfo()
    info.duration = 10; info.width = 1920; info.height = 1080; info.fps = 30; info.audioChannels = 2; info.audioRate = 48000
    return info
}

/// Three clips of 2 s from a 10 s file: A (in 1), B (in 4, with a title and a marker), C (in 7).
private let sample = """
<fcpxml version="1.15"><resources><format id="r1" frameDuration="100/3000s" width="1920" height="1080"/>
<asset id="r2" name="film" start="3600s" duration="10s" hasVideo="1" hasAudio="1" format="r1" audioChannels="2"><media-rep kind="original-media" src="file:///x/film.mov"/></asset>
<effect id="r3" name="Basic Title" uid="T"/><effect id="r4" name="Unused" uid="U"/></resources>
<library><event name="E"><project name="P" uid="KEEP-OUT"><sequence format="r1" duration="6s" tcStart="0s" tcFormat="NDF"><spine>
<asset-clip ref="r2" name="A" offset="0s" start="3601s" duration="2s"/>
<asset-clip ref="r2" name="B" offset="2s" start="3604s" duration="2s"><title ref="r3" name="Hello" lane="1" offset="3605s" start="3600s" duration="1s"><text><text-style ref="ts1">Hel</text-style><text-style ref="ts1">lo</text-style></text><text-style-def id="ts1"><text-style font="Futura" fontSize="40"/></text-style-def></title>
<marker start="3604s" duration="1/30s" value="M"/><future-thing secret="1"/></asset-clip>
<asset-clip ref="r2" name="C" offset="4s" start="3607s" duration="2s"/>
</spine></sequence></project></event><event name="Other"/></library></fcpxml>
"""

private final class Editing {
    let timeline: TimelineDocument, editor: TimelineEditor
    init(_ xml: String = sample) throws {
        timeline = try TimelineDocument(XMLDocument(xmlString: xml, options: .nodePreserveAll))
        editor = TimelineEditor(timeline, probe: noProbe)
    }
    func id(_ name: String) -> String { timeline.byID.first { $0.value.value("name") == name }!.key }
    func item(_ name: String) -> XMLElement { timeline.byID.values.first { $0.value("name") == name }! }
    func edit(_ edits: JSON...) throws { try editor.apply(edits.map { Arguments($0) }) }
    /// "name@start+duration" of the main story, in order.
    var story: [String] { TimelineDocument.items(timeline.spine).map { "\($0.value("name")!)@\(Time($0.value("offset"))!.shown)+\(Time($0.value("duration"))!.shown)" } }
}

@Test func timesStayExact() {
    #expect(Time("10803000/3000s") == Time(3601))
    #expect(Time("1001/30000s")! + Time("1001/30000s")! == Time(2002, 30000))
    #expect("\(Time(1, 2) - Time(1))" == "-1/2s")
    #expect(Time("5") == nil)
    // Final Cut Pro sometimes writes huge time scales; adding them must not overflow.
    #expect(abs((Time(3_600_000_000_001, 1_000_000_000) + Time(1, 999_999_937)).seconds - 3600) < 0.001)
    #expect(Time(3_600_000_000_001, 1_000_000_000) > Time(107_892_107_892, 29_970_030))
}

@Test func summariesUseTimelineAndSourceTimes() throws {
    let editing = try Editing()
    let lines = editing.timeline.summary().split(separator: "\n")
    #expect(lines.count == 5)
    #expect(lines[2].contains("\"at\": 2") && lines[2].contains("\"in\": 4") && lines[2].contains("film.mov"))
    #expect(lines[3].hasPrefix("  {") && lines[3].contains("\"text\": \"Hello\"") && lines[3].contains("\"at\": 3"))
}

@Test func movingKeepsIdsAndTakesConnectedClipsAlong() throws {
    let editing = try Editing(), title = editing.id("Hello")
    try editing.edit(["do": "move", "clip": editing.id("B"), "after": editing.id("C")])
    #expect(editing.story == ["A@0+2", "C@2+2", "B@4+2"].map { $0.replacingOccurrences(of: "+", with: ".0+").replacingOccurrences(of: "+2", with: "+2.0") })
    #expect(editing.editor.start(of: editing.item("Hello")).shown == 5)
    let again = try TimelineDocument(XMLDocument(data: editing.editor.result(name: nil).data(type: "fcpxml", options: .nodePreserveAll)))
    #expect(again.byID[title]?.value("name") == "Hello")
}

@Test func trimmingRipplesAndProtectsWhatIsConnected() throws {
    let editing = try Editing()
    try editing.edit(["do": "trim", "clip": editing.id("B"), "duration": 1], ["do": "trim", "clip": editing.id("A"), "in": 1.5])
    #expect(editing.story == ["A@0.0+1.5", "B@1.5+1.0", "C@2.5+2.0"])
    #expect(editing.item("A").value("start") == "7203/2s")
    #expect(editing.editor.notes.contains { $0.contains("Hello") })
    #expect(editing.editor.start(of: editing.item("Hello")) < Time(5, 2))
    #expect(throws: BridgeError.self) { try editing.edit(["do": "trim", "clip": editing.id("C"), "duration": 4]) }
}

@Test func deletingSaysWhatWentWithIt() throws {
    let gone = try Editing()
    try gone.edit(["do": "delete", "clip": gone.id("B")])
    #expect(gone.story == ["A@0.0+2.0", "C@2.0+2.0"])
    #expect(gone.editor.notes.contains { $0.contains("Hello") })

    let kept = try Editing()
    try kept.edit(["do": "delete", "clip": kept.id("B"), "keep_connected": true])
    #expect(kept.editor.start(of: kept.item("Hello")).shown == 3)

    let gap = try Editing()
    try gap.edit(["do": "delete", "clip": gap.id("B"), "leave_gap": true])
    #expect(gap.story == ["A@0.0+2.0", "Gap@2.0+2.0", "C@4.0+2.0"])
    #expect(gap.editor.start(of: gap.item("Hello")).shown == 3)
}

@Test func splittingAndInsertingInTheMiddle() throws {
    let (directory, path) = try emptyFile("new.mov"); defer { _ = directory }
    let editing = try Editing()
    try editing.edit(["do": "insert", "at": 2.5, "path": path, "in": 1, "duration": 3, "new_id": "n"], ["do": "change", "clip": "n", "volume_db": -6])
    #expect(editing.story == ["A@0.0+2.0", "B@2.0+0.5", "new@2.5+3.0", "B@5.5+1.5", "C@7.0+2.0"])
    // The title sat one second into B, so it belongs to the second half; the marker stays with the first.
    #expect(editing.editor.start(of: editing.item("Hello")).shown == 6)
    #expect(try editing.timeline.document.nodes(forXPath: "//marker").count == 1)
    #expect(try editing.timeline.document.nodes(forXPath: "//asset-clip[@name='new']/adjust-volume/@amount").first?.stringValue == "-6dB")
}

@Test func movingOutOfTheStoryConnects() throws {
    let editing = try Editing()
    try editing.edit(["do": "move", "clip": editing.id("B"), "at": 1], ["do": "move", "clip": editing.id("Hello"), "at": 1.5])
    #expect(editing.story == ["A@0.0+2.0", "C@2.0+2.0"])
    #expect(editing.item("B").value("lane") == "1" && editing.item("Hello").value("lane") == "2")
    try editing.edit(["do": "move", "clip": editing.id("B"), "before": editing.id("A")])
    #expect(editing.item("B").value("lane") == nil)
    #expect(editing.story.first == "B@0.0+2.0")
}

@Test func transitionsNeedFootageAndLeaveWithTheirCut() throws {
    let editing = try Editing()
    try editing.edit(["do": "transition", "after": editing.id("A"), "duration": 1, "new_id": "x"])
    #expect(editing.story[1] == "Cross Dissolve@1.5+1.0")
    #expect(throws: BridgeError.self) { try Editing().transitionTooLong() }
    try editing.edit(["do": "move", "clip": editing.id("C"), "before": editing.id("B")])
    #expect(!editing.story.contains { $0.hasPrefix("Cross") })
    #expect(editing.editor.notes.contains { $0.contains("Cross Dissolve") })
}
extension Editing {
    /// C ends one second before its file does, so there is no room for a transition of 2.4 s after it.
    fileprivate func transitionTooLong() throws {
        try edit(["do": "move", "clip": id("C"), "before": id("B")], ["do": "transition", "after": id("C"), "duration": 2.4])
    }
}

@Test func speedKeepsTheFootageAndMovesWhatIsAttached() throws {
    let editing = try Editing()
    try editing.edit(["do": "change", "clip": editing.id("B"), "speed": 2])
    #expect(editing.story == ["A@0.0+2.0", "B@2.0+1.0", "C@3.0+2.0"])
    #expect(editing.item("B").value("start") == "3602s")
    #expect(editing.editor.start(of: editing.item("Hello")).shown == 2.5)
    #expect(TimelineDocument.mediaTime(editing.item("B"), at: Time(3602)) == 3604)
    try editing.edit(["do": "change", "clip": editing.id("B"), "speed": -1])
    #expect(TimelineDocument.mediaTime(editing.item("B"), at: Time(editing.item("B").value("start"))!) == 3606)
    try editing.edit(["do": "change", "clip": editing.id("B"), "speed": 1])
    #expect(editing.item("B").value("start") == "3604s" && editing.item("B").value("duration") == "2s")
    #expect(editing.editor.start(of: editing.item("Hello")).shown == 3)
}

@Test func looksFollowTheOrderOfTheDTD() throws {
    let editing = try Editing()
    try editing.edit(["do": "change", "clip": editing.id("B"), "volume_db": -3, "opacity": 0.5, "fade_in": 0.5, "fade_out": 0.5, "scale": 0.5, "crop": ["left": 10],
                      "effects": [["effect": "Color Adjustments", "parameters": ["Exposure": 20]]], "keyframes": ["position": [["at": 0, "value": [0, 0]], ["at": 1, "value": [10, 5]]]]])
    let clip = editing.item("B")
    #expect(clip.elements.map(\.tag) == ["adjust-crop", "adjust-transform", "adjust-blend", "adjust-volume", "title", "marker", "filter-video", "future-thing"])
    #expect(clip.first("adjust-blend")?.first("param")?.elements.map(\.tag) == ["fadeIn", "fadeOut"])
    #expect(clip.first("adjust-transform")?.descendants.filter { $0.tag == "keyframe" }.map { $0.value("time") } == ["3604s", "3605s"])
    #expect(clip.first("filter-video")?.elements.map { $0.value("value") } == ["0", "20"])
    #expect(throws: BridgeError.self) { try editing.edit(["do": "change", "clip": editing.id("B"), "effects": [["effect": "Color Adjustments", "parameters": ["Nope": 1]]]]) }
    #expect(throws: BridgeError.self) { try editing.edit(["do": "change", "clip": editing.id("Hello"), "volume_db": 1]) }
}

@Test func textChangesKeepTheLookAndReplacingKeepsTheEdit() throws {
    let (directory, path) = try emptyFile("other.mov"); defer { _ = directory }
    let editing = try Editing()
    try editing.edit(["do": "change", "clip": editing.id("Hello"), "text": "Bye & <so on>", "size": 50], ["do": "replace", "clip": editing.id("B"), "path": path, "in": 2, "new_id": "n"])
    let title = try #require(try editing.timeline.document.nodes(forXPath: "//title").first as? XMLElement)
    #expect(TimelineDocument.text(title) == ["Bye & <so on>"])
    #expect(title.first("text-style-def")?.first("text-style")?.value("font") == "Futura")
    #expect(title.first("text-style-def")?.first("text-style")?.value("fontSize") == "50.0")
    #expect(editing.story[1] == "other@2.0+2.0")
    #expect(editing.editor.start(of: title).shown == 3)
}

@Test func resultHoldsOnlyTheEditedProjectAndKeepsTheUnknown() throws {
    let editing = try Editing()
    try editing.edit(["do": "compound", "clips": [editing.id("A"), editing.id("B")], "name": "Pair"])
    #expect(editing.story == ["Pair@0.0+4.0", "C@4.0+2.0"])
    let result = editing.editor.result(name: nil)
    #expect(try result.nodes(forXPath: "//future-thing/@secret").first?.stringValue == "1")
    #expect(try result.nodes(forXPath: "//project/@name").first?.stringValue == "P edited")
    #expect(try result.nodes(forXPath: "//event").count == 1)
    #expect(try result.nodes(forXPath: "//effect[@uid='U'] | //project/@uid").isEmpty)
    #expect(try result.nodes(forXPath: "//media/sequence/spine/asset-clip").count == 2)
}

@Test func startTimecodesAreNotPartOfTheTimeline() throws {
    let xml = sample.replacingOccurrences(of: "tcStart=\"0s\"", with: "tcStart=\"3600s\"")
        .replacingOccurrences(of: "offset=\"0s\"", with: "offset=\"3600s\"").replacingOccurrences(of: "offset=\"2s\"", with: "offset=\"3602s\"").replacingOccurrences(of: "offset=\"4s\"", with: "offset=\"3604s\"")
    let editing = try Editing(xml)
    #expect(editing.timeline.summary().contains("\"at\": 4"))
    try editing.edit(["do": "marker", "at": 4.5, "text": "here", "kind": "chapter"])
    #expect(editing.item("C").value("offset") == "3604s")
    #expect(editing.item("C").first("chapter-marker")?.value("start") == "7215/2s")
}

private func emptyFile(_ name: String) throws -> (TemporaryDirectory, String) {
    let directory = try TemporaryDirectory(), url = directory.url.appendingPathComponent(name)
    FileManager.default.createFile(atPath: url.path, contents: nil)
    return (directory, url.path)
}

@Test(.enabled(if: CreatorApp.finalCut.url != nil)) func resultsAreValidForFinalCutPro() throws {
    let editing = try Editing(sample.replacingOccurrences(of: "<future-thing secret=\"1\"/>", with: ""))
    try editing.edit(["do": "change", "clip": editing.id("B"), "speed": 2, "fade_in": 0.2, "crop": ["left": 5, "fill": true], "effects": [["effect": "Color Adjustments", "parameters": ["Exposure": 5]]]],
                     ["do": "transition", "after": editing.id("A"), "duration": 0.4], ["do": "connect", "at": 1, "caption": "Hi", "duration": 1], ["do": "marker", "at": 0.5, "text": "m", "kind": "to-do"])
    let folder = try TemporaryDirectory(), good = folder.url.appendingPathComponent("good.fcpxml"), bad = folder.url.appendingPathComponent("bad.fcpxml")
    let xml = FCPXML.data(editing.editor.result(name: nil), tidy: false)
    try xml.write(to: good)
    try FinalCut.requireValid(good)
    try Data(String(decoding: xml, as: UTF8.self).replacingOccurrences(of: "<marker", with: "<maker").utf8).write(to: bad)
    #expect(throws: BridgeError.self) { try FinalCut.requireValid(bad) }
}

@Test func previewsPlaceAndFadePictures() throws {
    let folder = try TemporaryDirectory()
    func picture(_ name: String, _ color: CGColor) throws -> String {
        let context = CGContext(data: nil, width: 160, height: 90, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color); context.fill(CGRect(x: 0, y: 0, width: 160, height: 90))
        let url = folder.url.appendingPathComponent(name), sink = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(sink, context.makeImage()!, nil); CGImageDestinationFinalize(sink)
        return url.path
    }
    let red = try picture("red.png", CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)), blue = try picture("blue.png", CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
    let (xml, _) = try TimelineBuilder.build(Arguments(["name": "P", "clips": [["path": red, "duration": 2], ["path": blue, "duration": 2, "fade_out": 1]],
                                                        "connected": [["path": blue, "at": 0, "duration": 1, "scale": 0.25, "position": [40, 25]]]]))
    let preview = TimelinePreview(try TimelineDocument(XMLDocument(xmlString: xml)))
    /// Red and blue at a point given in fractions of the frame, from the top left.
    func look(_ time: Double, _ x: Double, _ y: Double) throws -> (red: Int, blue: Int) {
        let image = try preview.frame(at: time), data = image.dataProvider!.data! as Data
        let at = Int(y * Double(image.height)) * image.bytesPerRow + Int(x * Double(image.width)) * 4
        return (Int(data[at]), Int(data[at + 2]))
    }
    // The small picture sits right of the centre and above it: 40 % of the height is 22.5 % of the width.
    #expect(try look(0.5, 0.725, 0.25).blue > 200 && look(0.5, 0.5, 0.5).red > 200)
    #expect(try look(1.5, 0.725, 0.25).red > 200)
    #expect(try look(2.5, 0.5, 0.5).blue > 200)
    #expect((90...170).contains(try look(3.5, 0.5, 0.5).blue))
    #expect(preview.omitted.isEmpty)
}

@Test(.enabled(if: CreatorApp.finalCut.url != nil)) func handedOverFilesNameTheirLibrary() throws {
    let folder = try TemporaryDirectory(), file = folder.url.appendingPathComponent("a.fcpxml")
    try Data(sample.replacingOccurrences(of: "<future-thing secret=\"1\"/>", with: "").utf8).write(to: file)
    let copy = try FinalCut.addressed(file, to: URL(fileURLWithPath: "/tmp/My Films.fcpbundle"))
    defer { try? FileManager.default.removeItem(at: copy) }
    let options = try FCPXML.load(copy).nodes(forXPath: "/fcpxml/*[1]/option/@value").compactMap(\.stringValue)
    #expect(options == ["file:///tmp/My%20Films.fcpbundle", "0"])
}

@Test func openLibrariesAreFoundInTheListOfOpenFiles() {
    let list = "p12\nfcwd\nn/\nn/Users/a/My Films.fcpbundle/CurrentVersion.flexolibrary\nn/Users/a/My Films.fcpbundle/E/CurrentVersion.fcpevent\nn/Users/a/x.mov\n"
    #expect(FinalCut.libraries(inOpenFiles: list) == ["/Users/a/My Films.fcpbundle"])
}

@Test func auditionsKeepTheirPlace() throws {
    let editing = try Editing(sample.replacingOccurrences(of: "<asset-clip ref=\"r2\" name=\"C\"", with: "<audition offset=\"4s\"><asset-clip ref=\"r2\" name=\"C\" start=\"3601s\" duration=\"2s\"/></audition><asset-clip ref=\"r2\" name=\"C\"").replacingOccurrences(of: "offset=\"4s\" start", with: "offset=\"6s\" start"))
    let audition = editing.timeline.byID.first { $0.value.tag == "audition" }!
    try editing.edit(["do": "delete", "clip": editing.id("A")])
    #expect(audition.value.value("offset") == "2s" && audition.value.value("duration") == nil)
    #expect(editing.timeline.sequence.value("duration") == "6s")
    #expect(throws: BridgeError.self) { try editing.edit(["do": "trim", "clip": audition.key, "duration": 1]) }
}

@Test func valuesOutsideAParametersRangeAreRefused() throws {
    let slider = Effect.Parameter(name: "Amount", key: "1", range: "0 to 1")
    #expect(try Effects.value(0.3 as NSNumber, for: slider) == "0.3")
    #expect(try Effects.value(true as NSNumber, for: slider) == "1")
    let error = #expect(throws: BridgeError.self) { try Effects.value(30 as NSNumber, for: slider) }
    #expect(error?.description.contains("use 0.3") == true)
    let warmth = Effect.Parameter(name: "Temperature", key: "2", range: "kelvin, 2500 to 10000")
    #expect(try Effects.value(5000 as NSNumber, for: warmth) == "5000")
    #expect(throws: BridgeError.self) { try Effects.value(500 as NSNumber, for: warmth) }
    let balance = Effect.Parameter(name: "Tint", key: "3", range: "-100 to 100")
    #expect(try Effects.value(-40 as NSNumber, for: balance) == "-40")
    #expect(try Effects.value(400 as NSNumber, for: Effect.Parameter(name: "Free", key: "4")) == "400")
}

// MARK: Vertical video, and what is found before an export

private func vertical(_ clip: JSON, titles: [JSON] = []) throws -> TimelineDocument {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vertical-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("wide.mov").path
    FileManager.default.createFile(atPath: file, contents: nil)
    var all = clip; all["path"] = file; all["duration"] = 2
    let xml = try TimelineBuilder.build(Arguments(["name": "V", "width": 1080, "height": 1920, "clips": [all], "titles": titles]), probe: { _ in
        var info = MediaInfo(); info.duration = 10; info.width = 1920; info.height = 1080; info.fps = 30; return info
    }).0
    return try TimelineDocument(try XMLDocument(xmlString: xml))
}

@Test func fillingBecomesAScaleBecauseFinalCutIgnoresTheSetting() throws {
    let clip = try #require(TimelineDocument.items(try vertical(["fit": "fill", "scale": 1.5]).spine).first)
    let scale = try #require(clip.first("adjust-transform")?.value("scale")?.split(separator: " ").first.flatMap { Double($0) })
    #expect(abs(scale - 1920.0 / 607.5 * 1.5) < 0.001 && clip.first("adjust-conform") == nil)
    let moving = try #require(TimelineDocument.items(try vertical(["fit": "fill", "keyframes": ["scale": [["at": 0, "value": 1], ["at": 1, "value": 2]]]]).spine).first)
    let keys = moving.descendants.filter { $0.tag == "keyframe" }.compactMap { $0.value("value") }
    #expect(keys.first?.hasPrefix("3.16") == true && keys.last?.hasPrefix("6.32") == true)
}

@Test func warnsAboutBlackAreasAndWideTitles() throws {
    #expect(TimelineCheck.warnings(try vertical([:])).contains { $0.contains("68 percent of the picture black") && $0.contains("fit: fill") })
    #expect(TimelineCheck.warnings(try vertical(["fit": "fill"])).isEmpty)
    #expect(TimelineCheck.warnings(try vertical(["fit": "fill", "position": [-59, 0]])).isEmpty)
    #expect(TimelineCheck.warnings(try vertical(["fit": "fill", "position": [-80, 0]])).contains { $0.contains("up to 60 to the side") })
    let title: JSON = ["text": "This forest is underwater", "at": 0, "duration": 1, "size": 96]
    #expect(TimelineCheck.warnings(try vertical(["fit": "fill"], titles: [title])).contains { $0.contains("wrap") })
    #expect(TimelineCheck.warnings(try vertical(["fit": "fill"], titles: [title.merging(["size": 40]) { $1 }])).isEmpty)
}

@Test func findsThePausesInARecording() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("pauses-\(UUID().uuidString).wav")
    // One second of tone, one of near silence, one of tone, as 16 bit mono at 48 kHz.
    var sound = Data("RIFF".utf8)
    func add<T>(_ value: T) { withUnsafeBytes(of: value) { sound.append(contentsOf: $0) } }
    let count = 48_000 * 3
    add(UInt32(36 + count * 2)); sound.append(Data("WAVEfmt ".utf8)); add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(48_000)); add(UInt32(96_000)); add(UInt16(2)); add(UInt16(16))
    sound.append(Data("data".utf8)); add(UInt32(count * 2))
    for index in 0..<count {
        let quiet = (48_000..<96_000).contains(index)
        add(Int16(sin(Double(index) * 2 * .pi * 997 / 48_000) * (quiet ? 8 : 16_384)))
    }
    try sound.write(to: file)
    let found = try Loudness.measure(file)
    #expect(found.quiet.count == 1 && abs(found.quiet[0].from - 1) < 0.05 && abs(found.quiet[0].to - 2) < 0.05)
    // A tone at half the full scale, as one channel: -6.0 dB peak and -9.0 LUFS.
    let tone = try Loudness.measure(file, from: 0, to: 1)
    #expect(abs(tone.peak + 6.02) < 0.05 && abs((tone.integrated ?? 0) + 9.03) < 0.1, "\(tone)")
    let part = try Loudness.measure(file, from: 1.5, to: 2.5)
    #expect(part.quiet.first.map { abs($0.from - 1.5) < 0.05 && abs($0.to - 2) < 0.05 } == true)
}

@Test func aSoundFadeLeavesThePictureAlone() throws {
    let xml = try TimelineBuilder.build(Arguments(["name": "S", "clips": [["path": "/dev/null", "duration": 2, "sound_fade_out": 0.2]]]), probe: { _ in
        var info = MediaInfo(); info.duration = 10; info.width = 1920; info.height = 1080; info.fps = 30; info.audioChannels = 2; info.audioRate = 48_000; return info
    }).0
    #expect(xml.contains("adjust-volume") && xml.contains("fadeOut") && !xml.contains("adjust-blend"))
}
