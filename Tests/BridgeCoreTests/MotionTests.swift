import Foundation
import Testing
@testable import BridgeCore

/// A group from 1 s to 3 s at 30 fps holding an image and a title with a filter, plus the image's media and a rig.
private let sample = """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE ozxmlscene>
<ozml version="5.13"><factory id="1"><description>Text</description></factory><factory id="2"><description>Image</description></factory>
<factory id="3"><description>Rig</description></factory><factory id="4"><description>Widget</description></factory>
<scene><sceneSettings><frameRate>30</frameRate><NTSC>0</NTSC></sceneSettings>
<publishSettings><version>2</version><target object="50004" channel="./2" name="Blur"/><target object="50006" channel="./2/100" name="Style"/></publishSettings>
<scenenode name="Rig" id="50005" factoryID="3"><scenenode name="Style" id="50006" factoryID="4"><parameter name="Object" id="2"><parameter name="Style" id="100" value="3"><entry name="A" tag="3"/><entry name="B" tag="1"/></parameter></parameter></scenenode></scenenode>
<layer name="Group" id="50001"><timing in="30000 30000 1 0" out="89000 30000 1 0" offset="30000 30000 1 0"/>
<scenenode name="Well" id="50002" factoryID="2"><timing in="30000 30000 1 0" out="89000 30000 1 0" offset="30000 30000 1 0"/><parameter name="Properties" id="1"><parameter name="Media" id="324"><parameter name="Source Media" id="300" value="50010"/></parameter></parameter></scenenode>
<scenenode name="Title" id="50003" factoryID="1"><timing in="30000 30000 1 0" out="89000 30000 1 0" offset="30000 30000 1 0"/><text>Hi</text><parameter name="Properties" id="1"/>
<parameter name="Object" id="2"><parameter name="Moving" id="9"><curve type="1" default="0" value="4"><numberOfKeypoints>2</numberOfKeypoints><keypoint><time>0 1 1 0</time><value>4</value></keypoint><keypoint><time>30000 30000 1 0</time><value>8</value></keypoint></curve></parameter></parameter>
<filter name="Blur" id="50004"><timing in="30000 30000 1 0" out="89000 30000 1 0" offset="30000 30000 1 0"/><parameter name="Amount" id="2" value="5"/></filter></scenenode></layer>
<footage name="Media" id="50009"><clip name="Old" id="50010"><relativeURL>Media/Old.png</relativeURL><missingWidth>1</missingWidth><timing in="0 1 1 0" out="0 30000 1 0" offset="0 1 1 0"/></clip></footage></scene></ozml>
"""
private func document() throws -> MotionDocument { try MotionDocument(data: Data(sample.utf8)) }
private func text(_ document: MotionDocument, _ path: String) throws -> [String] { try document.document.nodes(forXPath: path).compactMap(\.stringValue) }

@Test func documentsCanBeSavedAgainAndAgain() throws {
    var data = Data(sample.utf8)
    for _ in 0..<3 { data = try MotionDocument(data: data).data() }
    #expect(String(decoding: data, as: UTF8.self).contains("<!DOCTYPE ozxmlscene>\n<ozml"))
}

@Test func keyframesUseProjectTime() throws {
    let motion = try document()
    let moving = try motion.parameters(of: "50003", matching: "Moving").first
    #expect((moving?["keyframes"] as? [JSON])?.compactMap { $0["at"] as? Double } == [1, 2])
    try motion.setKeyframes("Object/Moving", of: "50003", [(at: 2.5, value: 9), (at: 1.5, value: 7)])
    #expect(try text(motion, "//keypoint/time") == ["60000 120000 1 0", "180000 120000 1 0"])
    #expect(try text(motion, "//curve/@value") == ["7"])
    try motion.setParameter("Object/Moving", of: "50003", to: "3")
    #expect(try motion.document.nodes(forXPath: "//curve").isEmpty)
}

@Test func leftOutPositionsCanBeSet() throws {
    let motion = try document()
    #expect(try motion.parameters(of: "50003", matching: "Opacity").first?["value"] as? String == "1")
    try motion.setParameter("Properties/Transform/Position/Y", of: "50003", to: "20")
    try motion.setParameter("Properties/Transform/Position/X", of: "50003", to: "10")
    #expect(try text(motion, "//scenenode[@id='50003']//parameter[@name='Position']/parameter/@value") == ["10", "20"])
    #expect(try text(motion, "//parameter[@name='Position']/@id") == ["101"])
    #expect(throws: BridgeError.self) { try motion.setParameter("Properties/Transform/Position/X", of: "50006", to: "1") }
}

@Test func movingInTimeTakesTheContentsAlong() throws {
    let motion = try document()
    try motion.setTiming(of: "50001", start: 0, end: 1)
    #expect(try text(motion, "//layer/timing/@in | //layer//timing/@in") == Array(repeating: "0 120000 1 0", count: 4))
    #expect(try text(motion, "//layer/timing/@out") == ["116000 120000 1 0"])
    #expect(try text(motion, "//clip/timing/@out") == ["0 30000 1 0"])
}

@Test func dropZonesShowOtherFiles() throws {
    let motion = try document()
    var info = MediaInfo(); info.width = 800; info.height = 600; info.isStill = true
    try motion.setMedia(URL(fileURLWithPath: "/tmp/new one.png"), of: "50002", info: info)
    #expect(try text(motion, "//clip/pathURL") == ["file:///tmp/new%20one.png"])
    #expect(try text(motion, "//clip/missingWidth") == ["800"])
    #expect(throws: BridgeError.self) { try motion.setMedia(URL(fileURLWithPath: "/tmp/x.png"), of: "50003", info: info) }
}

@Test func copiesGetTheirOwnIdsAndUsedObjectsStay() throws {
    let motion = try document(), copy = try motion.duplicate("50001", name: "Second")
    #expect(copy == "50011")
    let ids = try text(motion, "//*[not(self::parameter)][not(self::factory)]/@id")
    #expect(Set(ids).count == ids.count)
    #expect(try text(motion, "//layer[@name='Second']//parameter[@name='Source Media']/@value") == ["50010"])
    #expect(throws: BridgeError.self) { try motion.remove("50010") }
    try motion.remove("50001")
    #expect(try text(motion, "//target/@name") == ["Style"])
}

@Test func publishedParametersKnowTheirKeys() throws {
    let motion = try document()
    #expect(try motion.published().map(\.key) == ["9999/50001/50003/3/50004/2", "9999/50005/100/50006/2/100"])
    try motion.setPublished("Style", to: "b")
    try motion.publish("Object/Moving", of: "50003", as: "Move")
    #expect(try text(motion, "//parameter[@name='Style']/@value") == ["1"])
    #expect(try motion.published().last?.key == "9999/50001/50003/2/9")
}

@Test func installedTemplatesBringTheirMedia() throws {
    let source = try TemporaryDirectory(), templates = try TemporaryDirectory()
    try FileManager.default.createDirectory(at: source.url.appendingPathComponent("Media"), withIntermediateDirectories: true)
    try Data([1]).write(to: source.url.appendingPathComponent("Media/Old.png"))
    let motion = try document(), file = source.url.appendingPathComponent("a.moti")
    let installed = try MotionTemplates.install(motion, name: "Mine", from: file, in: templates.url)
    #expect(installed.uid == "~/Titles.localized/Kurbel/Mine/Mine.moti")
    #expect(FileManager.default.fileExists(atPath: installed.file.deletingLastPathComponent().appendingPathComponent("Media/Old.png").path))
    #expect(try text(motion, "//clip/relativeURL") == ["Media/Old.png"])
    #expect(throws: BridgeError.self) { try MotionTemplates.install(motion, name: "Mine", from: file, in: templates.url) }
    #expect(throws: BridgeError.self) { try MotionTemplates.install(motion, name: "../x", from: file, in: templates.url) }
}

@Test(.enabled(if: CreatorApp.compressor.url != nil)) func renderSettingsKeepSizeAndSound() throws {
    for name in RenderSetting.presets {
        let root = try #require(try RenderSetting.make(name, bytesPerSecond: 1_500_000).rootElement())
        let size = try #require(try root.nodes(forXPath: "encoder/video-encode/automatic").first as? XMLElement)
        #expect(size.value("width") == "-100" && size.value("height") == "-100", "\(name)")
        #expect(try root.nodes(forXPath: "encoder/audio-encode/@isEnabled").first?.stringValue == "yes", "\(name)")
        #expect(try root.nodes(forXPath: "encoder/@name").first?.stringValue == "QT", "\(name)")
    }
}

@Test func aFolderWithOneMotionDocumentCounts() throws {
    let temp = try TemporaryDirectory(), folder = temp.url.appendingPathComponent("Poster.motn")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #expect(throws: BridgeError.self) { try MotionDocument.file(folder) }
    try Data().write(to: folder.appendingPathComponent("Poster.motn"))
    #expect(try MotionDocument.file(folder).path.hasSuffix("Poster.motn/Poster.motn"))
    #expect(try MotionDocument.file(URL(fileURLWithPath: "/x/clip.mov")).path == "/x/clip.mov")
}
