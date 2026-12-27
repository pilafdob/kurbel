import Foundation

/// Kurbel's side of a share destination in Final Cut Pro. Final Cut Pro announces a movie, asks where it should go, writes it
/// there and then hands over the finished files. Apple describes this as "Receiving Media and Data Through a Custom Share Destination":
/// https://developer.apple.com/documentation/professional-video-applications/responding-to-apple-events-from-final-cut-pro
///
/// Any app may send these events, so they can only name a movie and never choose a place: that comes from a tool call, or is the
/// usual folder. Nothing here opens, changes or deletes a file.
public final class ShareDesk {
    public static let shared = ShareDesk()

    public struct Delivery {
        public let id: String, name: String, folder: URL, base: String, asked: Date
        public var files: [URL] = [], finished: Date?
    }

    private let lock = NSCondition()
    private var expected: (folder: URL, base: String, until: Date)?
    private var deliveries: [Delivery] = []
    private let usual: URL

    init(usual: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Kurbel Exports")) { self.usual = usual }

    // MARK: For the tool

    /// The next movie Final Cut Pro announces goes here. Its extension follows from the format.
    public func expect(folder: URL, base: String, seconds: Double) throws {
        guard try Self.taken(base, in: folder) == nil else { throw BridgeError("There is already a file called \(base) in \(folder.path). Existing files are never overwritten, so choose another name.") }
        lock.withLock { expected = (folder, base, Date().addingTimeInterval(seconds)) }
    }
    public func cancelExpected() { lock.withLock { expected = nil } }

    /// Waits until Final Cut Pro has announced the movie for this place, or time is up.
    public func announced(base: String, folder: URL, within seconds: Double) -> Delivery? { wait(seconds) { $0.base == base && $0.folder == folder } }
    /// Waits until the movie is finished, or time is up.
    public func finished(base: String, folder: URL, within seconds: Double) -> Delivery? { wait(seconds) { $0.base == base && $0.folder == folder && $0.finished != nil } }

    private func wait(_ seconds: Double, _ matches: (Delivery) -> Bool) -> Delivery? {
        let end = Date().addingTimeInterval(seconds)
        lock.lock(); defer { lock.unlock() }
        while true {
            if let found = deliveries.last(where: matches) { return found }
            guard lock.wait(until: end) else { return deliveries.last(where: matches) }
        }
    }

    /// A movie or sound with this name. The extension follows from the format, which only Final Cut Pro knows at this point.
    private static let written: Set = ["mov", "mp4", "m4v", "mxf", "m4a", "wav", "aif", "aiff", "caf", "mp3", "ac3"]
    private static func taken(_ base: String, in folder: URL) throws -> String? {
        guard FileManager.default.fileExists(atPath: folder.path) else { return nil }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path).first {
            let name = $0 as NSString
            return written.contains(name.pathExtension.lowercased()) && name.deletingPathExtension.lowercased() == base.lowercased()
        }
    }

    // MARK: Apple events

    /// The answer to one event, or nil when it isn't part of this protocol.
    public func answer(_ event: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        switch (event.eventClass, event.eventID) {
        case (code("core"), code("crel")): return make(event)
        case (code("core"), code("getd")): return get(event)
        case (code("aevt"), code("odoc")): return open(event)
        default: return nil
        }
    }

    private func make(_ event: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard event.paramDescriptor(forKeyword: code("kocl"))?.typeCodeValue == code("aset") else { return nil }
        let given = event.paramDescriptor(forKeyword: code("prdt"))?.forKeyword(code("pnam"))?.stringValue ?? "Movie"
        // It becomes a file name.
        let name = String(given.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)).joined(separator: "-").prefix(200))
        let delivery: Delivery = lock.withLock {
            var place = (folder: usual, base: name)
            if let expected, expected.until > Date() { place = (expected.folder, expected.base) } else {
                var number = 2
                while (try? Self.taken(place.base, in: usual)) != .some(nil) || deliveries.contains(where: { $0.finished == nil && $0.base == place.base && $0.folder == usual }), number < 1000 {
                    place.base = "\(name) \(number)"; number += 1
                }
            }
            expected = nil
            let new = Delivery(id: UUID().uuidString, name: name, folder: place.folder, base: place.base, asked: Date())
            deliveries = Array((deliveries + [new]).suffix(50))
            lock.broadcast()
            return new
        }
        try? FileManager.default.createDirectory(at: delivery.folder, withIntermediateDirectories: true)
        Log.write("share: Final Cut Pro announced \"\(delivery.name)\" for \(delivery.folder.path)/\(delivery.base)")
        return specifier(delivery.id)
    }

    /// Final Cut Pro asks for one property of the movie it announced: `get location info of asset id "…"`.
    private func get(_ event: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard let wanted = event.paramDescriptor(forKeyword: code("----")), let property = wanted.forKeyword(code("seld"))?.typeCodeValue,
              let id = wanted.forKeyword(code("from"))?.forKeyword(code("seld"))?.stringValue,
              let delivery = lock.withLock({ deliveries.first { $0.id == id } }) else { return nil }
        switch property {
        case code("locn"):
            return record("aslc", ["asfd": .init(fileURL: delivery.folder), "asbn": .init(string: delivery.base), "ashm": .init(boolean: true), "ashd": .init(boolean: false)])
        case code("lbry"):
            return record("lblc", ["lbfd": .init(fileURL: delivery.folder), "lbbn": .init(string: delivery.base), "lbha": .init(boolean: false), "lbhd": .init(boolean: false)])
        case code("meta"), code("dopt"): return userRecord([:])
        case code("pnam"): return .init(string: delivery.name)
        case code("ID  "): return .init(string: delivery.id)
        default: return nil
        }
    }

    private func open(_ event: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard let list = event.paramDescriptor(forKeyword: code("----")) else { return nil }
        let given = list.descriptorType == code("list") ? (0..<list.numberOfItems).compactMap { list.atIndex($0 + 1) } : [list]
        let files = given.compactMap { $0.coerce(toDescriptorType: code("furl"))?.fileURLValue ?? $0.fileURLValue }
        return lock.withLock {
            // Only files in the place that was agreed on count. Separate roles come as "name-role".
            guard let index = deliveries.lastIndex(where: { delivery in
                delivery.finished == nil && files.contains { $0.deletingLastPathComponent().standardizedFileURL.path == delivery.folder.standardizedFileURL.path && $0.lastPathComponent.hasPrefix(delivery.base) }
            }) else {
                Log.write("share: files that belong to no announced movie: \(files.map(\.lastPathComponent))")
                return nil
            }
            deliveries[index].files = files
            deliveries[index].finished = Date()
            lock.broadcast()
            Log.write("share: finished \(files.map(\.path))")
            return specifier(deliveries[index].id)
        }
    }

    // MARK: Building descriptors

    private func specifier(_ id: String) -> NSAppleEventDescriptor {
        record("obj ", ["want": .init(typeCode: code("aset")), "form": .init(enumCode: code("ID  ")), "seld": .init(string: id), "from": .null()])
    }
    private func record(_ type: String, _ fields: [String: NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        for (key, value) in fields { record.setDescriptor(value, forKeyword: code(key)) }
        return record.coerce(toDescriptorType: code(type)) ?? record
    }
    /// AppleScript keeps records with free names as one list of names and values.
    private func userRecord(_ values: [String: String]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (key, value) in values { list.insert(.init(string: key), at: 0); list.insert(.init(string: value), at: 0) }
        return record("reco", ["usrf": list])
    }
}

/// A four-character code.
func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 + FourCharCode($1) } }
