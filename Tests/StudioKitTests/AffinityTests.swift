import BridgeCore
import Foundation
import Testing
@testable import StudioKit

@Test func affinityToolNamesAreUniqueAndPrefixed() {
    let names = AffinityTools.all.map(\.name)
    #expect(Set(names).count == names.count)
    #expect(names.allSatisfy { $0.hasPrefix("affinity_") })
}

@Test func affinityPreservesLoopbackFamilyAndPrefersDefaultPort() {
    let sample = """
    p12345
    n[::1]:7777
    n127.0.0.1:6767
    n[::1]:7777
    """
    #expect(Affinity.listenerURLs(sample, ownsPID: { $0 == 12345 }) == [
        "http://127.0.0.1:6767/sse", "http://[::1]:7777/sse",
    ])
}

@Test func affinityRejectsUnownedNonlocalAndMalformedListeners() {
    let sample = """
    n127.0.0.1:6767
    p1
    n*:6767
    n0.0.0.0:6767
    n[::]:6767
    n192.168.1.1:6767
    n127.0.0.1:0
    n[::1]:65536
    n127.0.0.1:80->127.0.0.1:6767
    p2
    n127.0.0.1:6767
    """
    #expect(Affinity.listenerURLs(sample, ownsPID: { $0 == 1 }).isEmpty)
}

@Test func affinityRequiresCompleteMCPEndpointEvent() {
    let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\n\r\n"
    let event = "event: endpoint\ndata: /messages?sessionId=123\n\n"
    #expect(Affinity.isMCPStream(head + event))
    #expect(!Affinity.isMCPStream(head + "event: ping\ndata: /ping\n\n"))
    #expect(!Affinity.isMCPStream(head + event.dropLast()))
    #expect(!Affinity.isMCPStream(head.replacingOccurrences(of: "200", with: "404") + event))
    #expect(!Affinity.isMCPStream(head.replacingOccurrences(of: "text/event-stream", with: "text/plain") + event))
}

@Test func affinityOpenCopyRejectsUnsupportedExtension() throws {
    let temp = try TemporaryDirectory()
    let bad = temp.url.appendingPathComponent("notes.txt")
    try Data("hello".utf8).write(to: bad)
    #expect(throws: BridgeError.self) {
        _ = try Affinity.openCopy(bad.path)
    }
}

@Test func affinityRejectsLinksBeforeOpeningACopy() throws {
    let temp = try TemporaryDirectory()
    let original = temp.url.appendingPathComponent("original.png")
    let link = temp.url.appendingPathComponent("link.png")
    try Data("original".utf8).write(to: original)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
    let copy = temp.url.appendingPathComponent("copy.png")
    #expect(throws: BridgeError.self) { try WorkingCopy.create(from: link, to: copy) }
    #expect(!FileManager.default.fileExists(atPath: copy.path))
    try WorkingCopy.create(from: original, to: copy)
    try Data("edited".utf8).write(to: copy)
    #expect(try Data(contentsOf: original) == Data("original".utf8))
}
