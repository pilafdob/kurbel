import BridgeCore
import Foundation

/// Logic Pro has no scripting dictionary. Projects are read from their property lists, and music goes in as files.
enum Logic {
    static let openable = ["logicx", "mid", "midi", "aif", "aiff", "wav", "caf", "mp3", "m4a", "band"]

    static func open(_ url: URL) throws -> JSON {
        guard openable.contains(url.pathExtension.lowercased()) else { throw BridgeError("Logic Pro opens \(openable.joined(separator: ", ")).") }
        let wasRunning = CreatorApp.logic.isRunning
        let result = try Command.run("/usr/bin/open", ["-g", "-a", try CreatorApp.logic.require().path, url.path], timeout: 30)
        guard result.status == 0 else { throw BridgeError("Logic Pro did not accept the file: \(result.usefulStderr)") }
        return ["sent_to_logic": url.path, "logic_was_running": wasRunning,
                "note": "Logic Pro opens it in the background behind other windows. If nothing appears, it may be asking the user something, such as to download sounds."]
    }

    /// Reads the property lists inside a project. The music itself is in Apple's private ProjectData format, which is left alone.
    static func inspect(_ package: URL) throws -> JSON {
        func plist(_ url: URL) -> JSON? {
            (try? Data(contentsOf: url)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? JSON }
        }
        guard let project = plist(package.appendingPathComponent("Resources/ProjectInformation.plist")) else {
            throw BridgeError("\(package.lastPathComponent) is not a Logic Pro project in the current format. If it is a folder, give the .logicx inside it.")
        }
        let names = project["VariantNames"] as? [String: String] ?? [:]
        let folder = package.appendingPathComponent("Alternatives")
        let wanted = ["BeatsPerMinute": "tempo", "NumberOfTracks": "tracks", "SampleRate": "sample_rate", "SongKey": "key", "SongGenderKey": "scale",
                      "AudioFiles": "audio_files", "UnusedAudioFiles": "unused_audio_files", "SamplerInstrumentsFiles": "sampler_instruments"]
        let alternatives = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().compactMap { number -> JSON? in
            guard let data = plist(folder.appendingPathComponent("\(number)/MetaData.plist")) else { return nil }
            var report: JSON = ["name": names[String(Int(number) ?? 0)] ?? number]
            for (key, name) in wanted { if let value = data[key], (value as? [Any])?.isEmpty != true { report[name] = value } }
            if let top = data["SongSignatureNumerator"], let bottom = data["SongSignatureDenominator"] { report["time_signature"] = "\(top)/\(bottom)" }
            return report
        }
        return ["saved_from": project["LastSavedFrom"] ?? "unknown", "alternatives": alternatives,
                "note": "This is the last saved state. Regions, plug-ins and mixer settings are not readable from the file."]
    }
}
