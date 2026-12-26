import Foundation

/// An exact time in seconds, as FCPXML writes it: "5s" or "1001/30000s".
struct Time: Comparable, Hashable, CustomStringConvertible {
    let num: Int, den: Int
    static let zero = Time(0)

    init(_ num: Int, _ den: Int = 1) {
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        let shared = max(1, gcd(abs(num), abs(den))), sign = den < 0 ? -1 : 1
        self.num = sign * num / shared; self.den = sign * den / shared
    }

    init?(_ text: String?) {
        guard let text, text.hasSuffix("s") else { return nil }
        let parts = text.dropLast().split(separator: "/")
        if parts.count == 2, let num = Int(parts[0]), let den = Int(parts[1]), den > 0 { self.init(num, den) }
        else if parts.count == 1, let whole = Int(parts[0]) { self.init(whole) }
        else if parts.count == 1, let value = Double(parts[0]) { self.init(Int((value * 720_000).rounded()), 720_000) }
        else { return nil }
    }

    var seconds: Double { Double(num) / Double(den) }
    /// Rounded for people and for Claude.
    var shown: Double { (seconds * 1000).rounded() / 1000 }
    var description: String { den == 1 ? "\(num)s" : "\(num)/\(den)s" }

    static func + (a: Time, b: Time) -> Time {
        if a.den == b.den { return Time(a.num + b.num, a.den) }
        let (x, one) = a.num.multipliedReportingOverflow(by: b.den), (y, two) = b.num.multipliedReportingOverflow(by: a.den), (den, three) = a.den.multipliedReportingOverflow(by: b.den)
        // Two odd time scales can be too large to combine exactly. A 720,000th of a second is still far below a frame.
        return one || two || three ? Time(Int(((a.seconds + b.seconds) * 720_000).rounded()), 720_000) : Time(x + y, den)
    }
    static func - (a: Time, b: Time) -> Time { a + Time(-b.num, b.den) }
    static func < (a: Time, b: Time) -> Bool { (a - b).num < 0 }
}

extension FrameRate {
    var frame: Time { Time(numerator, denominator) }
    /// The nearest whole frame.
    func snap(_ seconds: Double) -> Time { Time(frames(seconds) * numerator, denominator) }
    func snap(_ time: Time) -> Time { snap(time.seconds) }

    init?(frameDuration: Time) {
        guard frameDuration > .zero else { return nil }
        self.init(numerator: frameDuration.num, denominator: frameDuration.den, label: "")
    }
}

extension XMLElement {
    convenience init(_ name: String, _ attributes: [String: String] = [:], children: [XMLElement] = []) {
        self.init(name: name)
        for key in attributes.keys.sorted() { set(key, attributes[key]!) }
        children.forEach(addChild)
    }
    func set(_ name: String, _ value: String?) {
        removeAttribute(forName: name)
        if let value { addAttribute(XMLNode.attribute(withName: name, stringValue: value) as! XMLNode) }
    }
    func value(_ name: String) -> String? { attribute(forName: name)?.stringValue }
    func time(_ name: String) -> Time? { Time(value(name)) }
    var tag: String { name ?? "" }
    var elements: [XMLElement] { (children ?? []).compactMap { $0 as? XMLElement } }
    func first(_ name: String) -> XMLElement? { elements(forName: name).first }
    var descendants: [XMLElement] { elements.flatMap { [$0] + $0.descendants } }

    /// FCPXML's DTD fixes the order of a clip's children. This puts a new child after everything that must precede it.
    func insertInOrder(_ child: XMLElement) {
        let rank = FCPXML.rank(child.tag)
        let next = (children ?? []).firstIndex { ($0 as? XMLElement).map { FCPXML.rank($0.tag) > rank } ?? false }
        if let next { insertChild(child, at: next) } else { addChild(child) }
    }
}

/// What the FCPXML 1.13 to 1.15 DTDs say about clips, written once for building, reading and editing.
enum FCPXML {
    static let anchored: Set = ["audio", "video", "clip", "title", "caption", "mc-clip", "ref-clip", "sync-clip", "asset-clip", "audition", "spine", "live-drawing"]
    static let markers: Set = ["marker", "chapter-marker", "rating", "keyword", "analysis-marker", "hidden-clip-marker"]
    /// Everything that can sit in a storyline.
    static let story = anchored.union(["gap", "transition"]).subtracting(["spine", "caption"])

    private static let order: [Set<String>] = [
        ["data"], ["param"], ["text"], ["text-style-def"], ["note"], ["conform-rate"], ["timeMap"], ["object-tracker"], ["adjust-crop"], ["adjust-corners"],
        ["adjust-conform"], ["adjust-transform"], ["adjust-blend"], ["adjust-stabilization"], ["adjust-rollingShutter"], ["adjust-360-transform"],
        ["adjust-reorient"], ["adjust-orientation"], ["adjust-cinematic"], ["adjust-colorConform"], ["adjust-stereo-3D"], ["adjust-natural-motion-blur"],
        ["adjust-volume"], ["adjust-panner"], ["mc-source"], anchored.union(["gap"]), markers,
        ["audio-channel-source", "audio-role-source", "sync-source"], ["filter-video", "filter-video-mask"], ["filter-audio"], ["metadata"], ["reserved"],
    ]
    static func rank(_ tag: String) -> Int { order.firstIndex { $0.contains(tag) } ?? order.count }

    static let pictured: Set = ["asset-clip", "clip", "ref-clip", "sync-clip", "video", "title", "live-drawing"]
    static let sounding: Set = ["asset-clip", "clip", "ref-clip", "sync-clip", "mc-clip", "audio"]

    /// Reads .fcpxml files and .fcpxmld packages.
    static func load(_ url: URL) throws -> XMLDocument {
        let file = url.pathExtension == "fcpxmld" ? url.appendingPathComponent("Info.fcpxml") : url
        let document: XMLDocument
        do { document = try XMLDocument(contentsOf: file, options: [.nodePreserveAll, .nodeLoadExternalEntitiesNever]) }
        catch { throw BridgeError("Could not read \(url.path) as FCPXML: \(error.localizedDescription)") }
        guard document.rootElement()?.name == "fcpxml" else { throw BridgeError("\(url.path) is not an FCPXML document.") }
        return document
    }

    /// `tidy` indents a document made here. One that was loaded keeps its own layout, because spaces inside titles count.
    static func data(_ document: XMLDocument, tidy: Bool) -> Data { document.data(type: "fcpxml", options: tidy ? .nodePrettyPrint : .nodePreserveAll) }
}

extension XMLDocument {
    /// Writes the first lines itself: XMLDocument drops the ">" of a DOCTYPE that has no line break after it, which its
    /// own output does not, so a file saved twice could no longer be opened.
    func data(type: String, options: XMLNode.Options) -> Data {
        let body = rootElement()?.xmlString(options: options) ?? ""
        return Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE \(type)>\n\(body)\n".utf8)
    }
}
