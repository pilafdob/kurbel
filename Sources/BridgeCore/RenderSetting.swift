import CryptoKit
import Foundation

/// What Compressor should make. Kurbel writes these settings itself, from two that ship with Compressor, because the
/// shipped files with the obvious names are traps: the YouTube one shrinks everything to 720p, and the ones named after
/// ProRes codecs are placeholders for Final Cut Pro that never start from the command line.
struct RenderSetting {
    static let presets = ["h264", "prores422", "prores422hq", "prores4444", "proresproxy"]
    private static let codecs = ["prores422": "apcn", "prores422hq": "apch", "prores4444": "ap4h", "proresproxy": "apco"]

    let file: URL
    /// Compressor picks the file type from the setting, whatever the output is called.
    let fileExtension: String

    /// A preset name, or the path of the user's own setting.
    static func find(_ name: String, for source: URL) throws -> RenderSetting {
        if name.hasPrefix("/") || name.hasPrefix("~") {
            let file = try Paths.existing(name)
            guard let root = try? XMLDocument(contentsOf: file, options: .nodeLoadExternalEntitiesNever).rootElement(), root.name == "setting" else {
                throw BridgeError("Not a Compressor setting file: \(file.path)")
            }
            let kind = try root.nodes(forXPath: "encoder/file-extension").first?.stringValue ?? "mov"
            return RenderSetting(file: file, fileExtension: kind.lowercased())
        }
        guard presets.contains(name) else {
            throw BridgeError("Unknown preset '\(name)'. Use \(presets.joined(separator: ", ")), or the path of a Compressor setting file.")
        }
        let document = try make(name, bytesPerSecond: try name == "h264" ? dataRate(of: source) : 0)
        let data = document.xmlData, hash = SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/Kurbel/settings")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name)-\(hash).setting")
        if !FileManager.default.fileExists(atPath: file.path) { try data.write(to: file, options: .atomic) }
        return RenderSetting(file: file, fileExtension: "mov")
    }

    /// Both shipped files keep the size and frame rate of the source.
    static func make(_ name: String, bytesPerSecond: Int) throws -> XMLDocument {
        let movie = try shipped("Original.setting")
        guard let codec = codecs[name] else {
            try set("encoder/video-encode/data-rate", "\(bytesPerSecond)", in: movie)
            return movie
        }
        let proRes = try shipped("proRes422Name.setting")
        try set("encoder/video-encode/codec-type", codec, in: proRes)
        if name == "prores4444" { (try node("encoder/video-encode/spatial", in: proRes)).set("pixelDepth", "32") }
        // It describes plain ProRes 422 and doesn't fit the others.
        if name != "prores422" { try node("encoder/video-encode/customCodecData", in: proRes).detach() }
        // The shipped file drops the sound.
        let silent = try node("encoder/audio-encode", in: proRes), sound = try node("encoder/audio-encode", in: movie)
        sound.detach()
        guard let encoder = silent.parent as? XMLElement else { throw changed }
        encoder.replaceChild(at: silent.index, with: sound)
        return proRes
    }

    /// About 12 megabits a second for 1080p at 30 frames, and in proportion for other sizes.
    private static func dataRate(of source: URL) -> Int {
        var size = (width: 1920.0, height: 1080.0, fps: 30.0)
        if source.pathExtension == "motn", let scene = try? MotionDocument(url: source).outline()["scene"] as? JSON {
            func number(_ key: String) -> Double? { (scene[key] as? String).flatMap(Double.init) ?? (scene[key] as? NSNumber)?.doubleValue }
            size = (number("width") ?? size.width, number("height") ?? size.height, number("frameRate") ?? size.fps)
        } else if let info = try? MediaInfo.probe(source), info.hasVideo {
            size = (Double(info.width), Double(info.height), info.fps > 0 ? info.fps : size.fps)
        }
        return max(500_000, Int(size.width * size.height * size.fps * 0.2 / 8))
    }

    private static let changed = BridgeError("This version of Compressor has different setting files than Kurbel knows. Give the path of a Compressor setting file as preset.")

    private static func shipped(_ name: String) throws -> XMLDocument {
        let folder = "Contents/PlugIns/Compressor/CompressorKit.bundle/Contents/Frameworks/Compressor.framework/Versions/A/Frameworks/CompressorKit.framework/Versions/A/Resources/Settings"
        let file = try CreatorApp.compressor.require().appendingPathComponent(folder).appendingPathComponent(name)
        guard let document = try? XMLDocument(contentsOf: file, options: .nodeLoadExternalEntitiesNever) else { throw changed }
        return document
    }

    private static func node(_ path: String, in document: XMLDocument) throws -> XMLElement {
        guard let found = try document.rootElement()?.nodes(forXPath: path).first as? XMLElement else { throw changed }
        return found
    }
    private static func set(_ path: String, _ value: String, in document: XMLDocument) throws { try node(path, in: document).stringValue = value }
}
