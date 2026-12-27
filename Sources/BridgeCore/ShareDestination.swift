import Foundation

/// The entry "Kurbel Movie" in Final Cut Pro's Share menu, as a file that Final Cut Pro adds when it is opened. It is the
/// app's own "Export File" (picture and sound, ProRes 422), read from the copy on this Mac, with Kurbel as the receiving app.
/// The format was worked out from that copy (13.0.1): an archive of one destination, which takes its name from the file.
public enum ShareDestination {
    public static let name = "Kurbel Movie"
    private static let id = "4B757262-656C-4D6F-8001-4D6F76696502"

    /// Writes the file into a temporary folder. `receiver` is the app that Final Cut Pro asks for the place.
    public static func write(receiver: URL) throws -> URL {
        let defaults = try CreatorApp.finalCut.require().appendingPathComponent("Contents/Resources/DefaultDestinations.plist")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("kurbel-destination-\(UUID().uuidString)/\(name).fcpxdest")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try archive(from: try Data(contentsOf: defaults), receiver: receiver.path).write(to: file)
        return file
    }

    static func archive(from defaults: Data, receiver: String) throws -> Data {
        let changed = BridgeError("This version of Final Cut Pro keeps its share destinations differently, so Kurbel can't add its own. Ask the user to export with File > Share.")
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let outer = try PropertyListSerialization.propertyList(from: defaults, format: nil) as? JSON, let data = outer["FFShareDestinationsKey"] as? Data,
              let archive = try PropertyListSerialization.propertyList(from: data, options: .mutableContainers, format: &format) as? NSMutableDictionary,
              let objects = archive["$objects"] as? NSMutableArray, let top = archive["$top"] as? NSMutableDictionary else { throw changed }

        /// References are an opaque type whose number only shows in its description, "{value = 12}".
        func index(_ reference: Any?) -> Int? {
            guard let text = reference.map({ "\($0)" }), let start = text.range(of: "value = ") else { return nil }
            return Int(text[start.upperBound...].prefix { $0.isNumber })
        }
        func object(_ reference: Any?) -> NSMutableDictionary? { index(reference).flatMap { $0 < objects.count ? objects[$0] as? NSMutableDictionary : nil } }

        guard let first = (object(top["root"])?["NS.objects"] as? [Any])?.first, let destination = object(first),
              let nameAt = index(destination["name"]), let idAt = index(destination["uuid"]),
              let job = object(object(object(destination["setting"])?["action"])?["jobAction"]), let actionAt = index(job["jobAction"]),
              (objects[actionAt] as? String)?.contains("jobAction kind=\"open\"") == true else { throw changed }
        let path = receiver.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        objects[nameAt] = name
        objects[idAt] = id
        objects[actionAt] = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><jobAction kind=\"open\" name=\"NONE\" flags=\"1\" job-count=\"1\" default-title=\"\" appName=\"\(path)\"/>"
        destination["jobActionUsesHelperApp"] = true
        top["root"] = first
        return try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
    }
}
