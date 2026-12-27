import Foundation
import Testing
@testable import BridgeCore

@Suite struct ShareDeskTests {
    private let folder: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.resolvingSymlinksInPath()
    }()

    private func event(_ kind: String, _ id: String, _ parameters: [String: NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: code(kind), eventID: code(id), targetDescriptor: nil, returnID: -1, transactionID: 0)
        for (key, value) in parameters { event.setParam(value, forKeyword: code(key)) }
        return event
    }
    private func record(_ fields: [String: NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        for (key, value) in fields { record.setDescriptor(value, forKeyword: code(key)) }
        return record
    }
    private func announce(_ desk: ShareDesk, _ name: String) -> NSAppleEventDescriptor? {
        desk.answer(event("core", "crel", ["kocl": .init(typeCode: code("aset")), "prdt": record(["pnam": .init(string: name)])]))
    }
    private func location(_ desk: ShareDesk, of asset: NSAppleEventDescriptor) -> (path: String?, base: String?, media: Bool?) {
        let wanted = record(["want": .init(typeCode: code("prop")), "form": .init(enumCode: code("prop")), "seld": .init(typeCode: code("locn")), "from": asset])
        let answer = desk.answer(event("core", "getd", ["----": wanted]))
        return (answer?.forKeyword(code("asfd"))?.fileURLValue?.path, answer?.forKeyword(code("asbn"))?.stringValue, answer?.forKeyword(code("ashm"))?.booleanValue)
    }

    @Test func theMovieGoesWhereTheToolSaid() throws {
        let desk = ShareDesk(usual: folder.appendingPathComponent("usual"))
        // The timeline a movie was made from often has the same name.
        try Data().write(to: folder.appendingPathComponent("Final.fcpxml"))
        try desk.expect(folder: folder, base: "Final", seconds: 5)
        let asset = try #require(announce(desk, "My Project"))
        let place = location(desk, of: asset)
        #expect(place.path == folder.path && place.base == "Final" && place.media == true)
        #expect(desk.finished(base: "Final", folder: folder, within: 0) == nil)
        let movie = folder.appendingPathComponent("Final.mov")
        #expect(desk.answer(event("aevt", "odoc", ["----": .init(fileURL: movie)])) != nil)
        #expect(desk.finished(base: "Final", folder: folder, within: 0)?.files.map(\.lastPathComponent) == ["Final.mov"])
    }

    @Test func withoutAToolItGoesToTheUsualFolderAndNeverOverAFile() throws {
        let desk = ShareDesk(usual: folder)
        try Data().write(to: folder.appendingPathComponent("a-b.mov"))
        let first = try #require(announce(desk, "a/b")), second = try #require(announce(desk, "a/b"))
        #expect(location(desk, of: first).base == "a-b 2" && location(desk, of: second).base == "a-b 3")
        #expect(throws: BridgeError.self) { try desk.expect(folder: folder, base: "A-B", seconds: 5) }
    }

    @Test func strangeEventsChangeNothing() throws {
        let desk = ShareDesk(usual: folder)
        try desk.expect(folder: folder, base: "Mine", seconds: 5)
        _ = announce(desk, "x")
        #expect(desk.answer(event("aevt", "odoc", ["----": .init(fileURL: URL(fileURLWithPath: "/etc/hosts"))])) == nil)
        #expect(desk.finished(base: "Mine", folder: folder, within: 0) == nil)
        #expect(desk.answer(event("core", "getd", ["----": .init(string: "nonsense")])) == nil)
        #expect(desk.answer(event("core", "crel", ["kocl": .init(typeCode: code("docu"))])) == nil)
    }
}
