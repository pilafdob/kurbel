import Foundation
import Testing
@testable import BridgeCore

private let movie: (URL) throws -> MediaInfo = { url in
    var info = MediaInfo()
    if url.pathExtension == "png" { info.width = 800; info.height = 600; info.isStill = true; return info }
    info.duration = 10; info.audioChannels = 2; info.audioRate = 48000
    if url.pathExtension == "mov" { info.width = 1920; info.height = 1080; info.fps = 30 }
    if url.lastPathComponent.hasPrefix("tc") { info.startTimecode = 3600 }
    return info
}

/// Files must exist for path checks; their contents are never read because probing is stubbed.
private func files(_ names: String...) throws -> (TemporaryDirectory, [String]) {
    let directory = try TemporaryDirectory()
    return (directory, names.map { name in
        let url = directory.url.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return url.path
    })
}

private func build(_ spec: JSON) throws -> XMLDocument {
    try XMLDocument(xmlString: TimelineBuilder.build(Arguments(spec), probe: movie).xml)
}

private func attribute(_ document: XMLDocument, _ path: String) throws -> String? { try document.nodes(forXPath: path).first?.stringValue }

@Test func timesAreExactFrames() {
    let ntsc = FrameRate.nearest(to: 29.97)!
    #expect(ntsc.time(ntsc.frames(1)) == "30030/30000s")
    #expect(FrameRate.nearest(to: 30)!.time(45) == "4500/3000s")
    #expect(FrameRate.nearest(to: 12) == nil)
}

@Test func titlesAttachToTheClipUnderThem() throws {
    let (directory, paths) = try files("a.mov", "b.mov"); defer { _ = directory }
    let document = try build(["name": "T", "clips": [["path": paths[0], "in": 2, "duration": 3], ["path": paths[1], "duration": 4]],
                              "titles": [["text": "A & <B>", "at": 4, "duration": 2], ["text": "Two", "at": 5, "duration": 2]]])
    // 4 s is one second into the second clip.
    #expect(try attribute(document, "//asset-clip[@name='b']/title[1]/@offset") == "1s")
    #expect(try attribute(document, "//asset-clip[@name='b']/title[2]/@lane") == "2")
    #expect(try attribute(document, "//title[1]/text/text-style") == "A & <B>")
    #expect(try attribute(document, "//sequence/@duration") == "7s")
}

@Test func clipTimesCountFromTheMediaTimecode() throws {
    let (directory, paths) = try files("tc.mov"); defer { _ = directory }
    let document = try build(["name": "T", "clips": [["path": paths[0], "in": 1, "duration": 2]]])
    #expect(try attribute(document, "//asset-clip/@start") == "3601s")
    #expect(try attribute(document, "//asset/@start") == "3600s")
}

@Test func musicStopsWithThePicture() throws {
    let (directory, paths) = try files("a.mov", "song.wav"); defer { _ = directory }
    let document = try build(["name": "T", "clips": [["path": paths[0], "duration": 3]], "audio": [["path": paths[1], "volume_db": -18]]])
    #expect(try attribute(document, "//asset-clip[@lane='-1']/@duration") == "3s")
    #expect(try attribute(document, "//adjust-volume/@amount") == "-18dB")
}

@Test func badTimelinesAreExplained() throws {
    let (directory, paths) = try files("a.mov", "still.png"); defer { _ = directory }
    let clip: JSON = ["path": paths[0]]
    let bad: [JSON] = [
        ["name": "T", "clips": [JSON]()], ["name": "T", "clips": [["path": paths[0], "duration": 11]]],
        ["name": "T", "clips": [["path": paths[0], "in": 10]]], ["name": "T", "clips": [["path": paths[1]]]],
        ["name": "T", "clips": [clip], "titles": [["text": "x", "at": 10, "duration": 1]]], ["name": "T", "fps": 12, "clips": [clip]],
        ["name": "T", "clips": [["path": "/nope.mov"]]],
    ]
    for spec in bad { #expect(throws: BridgeError.self) { try build(spec) } }
}

private let oldText = """
<ozml version="4.0"><factory id="1" uuid="x"><description>Text</description></factory><scene>
<scenenode name="Title" id="7" factoryID="1"><style name="S" id="9"/><styleRun style="8" offset="0" length="1"/><styleRun style="9" offset="1" length="3"/>\
<text>Name</text><object value="78"/><object value="97"/><object value="109"/><object value="101"/><override>0</override>\
<parameter name="Properties"><parameter name="X" value="1"/><parameter name="Moving" value="0"><curve><keypoint/><keypoint/></curve></parameter></parameter>
</scenenode></scene></ozml>
"""
private let newText = """
<ozml version="5.13"><scene><layer name="G" id="1"><scenenode name="T" id="7"><styleRun style="9" offset="0" length="2"/>\
<parameter name="Object"><parameter name="Text"><text>Hi</text></parameter></parameter></scenenode></layer></scene></ozml>
"""

@Test func textEditsKeepBothMotionFormatsConsistent() throws {
    let old = try MotionDocument(data: Data(oldText.utf8))
    try old.setText("Hey", of: "7")
    #expect(try old.document.nodes(forXPath: "//object/@value").map(\.stringValue) == ["72", "101", "121"])
    #expect(try old.document.nodes(forXPath: "//styleRun").count == 1)
    #expect(try attribute(old.document, "//styleRun/@style") == "9")
    #expect(try attribute(old.document, "//text/following-sibling::*[4]/text()") == "0")

    let new = try MotionDocument(data: Data(newText.utf8))
    try new.setText("Hello", of: "7")
    #expect(try attribute(new.document, "//text") == "Hello")
    #expect(try attribute(new.document, "//styleRun/@length") == "5")
    #expect(try new.document.nodes(forXPath: "//object").isEmpty)
}

@Test func missingParametersAreRefused() throws {
    let document = try MotionDocument(data: Data(oldText.utf8))
    try document.setParameter("Properties/X", of: "7", to: "5")
    #expect(try document.parameters(of: "7", matching: "X").first?["value"] as? String == "5")
    #expect(throws: BridgeError.self) { try document.setParameter("Properties/Nope", of: "7", to: "5") }
    #expect(throws: BridgeError.self) { try document.setText("x", of: "404") }
}

@Test func existingFilesAreNeverOverwritten() throws {
    let (directory, paths) = try files("a.mov"); defer { _ = directory }
    #expect(throws: BridgeError.self) { try Paths.newFile(paths[0], extensions: ["mov"]) }
    #expect(throws: BridgeError.self) { try Compressor.checkOutput(URL(fileURLWithPath: "/tmp/x.mov")) }
}

@Test func serverSpeaksMCP() throws {
    let server = Server(tools: { VideoTools.all }, write: { _ in })
    let hello = server.handle(["id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])?["result"] as? JSON
    #expect(hello?["protocolVersion"] as? String == "2025-06-18")
    let tools = (server.handle(["id": 2, "method": "tools/list"])?["result"] as? JSON)?["tools"] as? [JSON]
    #expect(tools?.count == VideoTools.all.count)
    #expect(JSONSerialization.isValidJSONObject(tools ?? []))
    #expect(Set(tools?.compactMap { $0["name"] as? String } ?? []).count == tools?.count)
    let failed = server.handle(["id": 3, "method": "tools/call", "params": ["name": "media_probe", "arguments": ["oops": 1]]])?["result"] as? JSON
    #expect(failed?["isError"] as? Bool == true)
    #expect(server.handle(["method": "notifications/initialized"]) == nil)
}

@Test func renderProgressIsReadFromFiles() throws {
    let directory = try TemporaryDirectory()
    let movie = directory.url.appendingPathComponent("a.mov"), working = directory.url.appendingPathComponent("a.mov.sb-1-x")
    #expect(Compressor.status(movie).state == "Not found")
    try Data().write(to: movie)
    #expect(Compressor.status(movie).state == "Queued")
    try Data(count: 50).write(to: working)
    #expect(Compressor.status(movie) == ("Rendering", 50))
    for url in [movie, working] { try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -600)], ofItemAtPath: url.path) }
    #expect(Compressor.status(movie).state == "Stalled")
    try FileManager.default.removeItem(at: working)
    try Data(count: 9).write(to: movie)
    #expect(Compressor.status(movie) == ("Rendering", 9), "still being copied")
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -5)], ofItemAtPath: movie.path)
    #expect(Compressor.status(movie) == ("Successful", 9))
    #expect(Compressor.wait(movie, seconds: 0)["status"] as? String == "Rendering", "nine bytes are not a movie")
}

@Test func testsLeaveTheUsersLogAlone() {
    #expect(!Log.url.path.contains("/Library/Logs/"))
}
