import AppKit
import BridgeCore
import Foundation

/// A Creator Studio app controlled through Apple events, without bringing it to the front.
///
/// Events are built as data. No script source is ever written, so text from a user or a file cannot become code.
/// Each event has a time limit, and calls to one app take turns.
final class ScriptedApp {
    /// Points at something in the app, such as a layer, and remembers its class so properties can be looked up.
    struct Reference { let descriptor: NSAppleEventDescriptor, kind: String }
    enum Selector { case id(String), index(Int), all }

    static let pixelmator = ScriptedApp(.pixelmator)
    static let keynote = ScriptedApp(.keynote), pages = ScriptedApp(.pages), numbers = ScriptedApp(.numbers)

    let app: CreatorApp
    private var loaded: ScriptingDictionary?
    private let turn = NSLock()
    private var deadline = Date()
    private var permission: DispatchSemaphore?

    init(_ app: CreatorApp) { self.app = app }

    func dictionary() throws -> ScriptingDictionary {
        if let loaded { return loaded }
        let read = try ScriptingDictionary(app: try app.require())
        loaded = read
        return read
    }

    // MARK: Taking turns

    /// Runs several events as one uninterrupted block. Launches the app in the background if needed.
    func session<T>(seconds: TimeInterval = 50, _ body: () throws -> T) throws -> T {
        let end = Date().addingTimeInterval(seconds)
        guard turn.lock(before: min(end, Date().addingTimeInterval(40))) else {
            throw BridgeError("\(name) is still busy with another agent's request. Try again shortly.")
        }
        defer { turn.unlock() }
        deadline = end
        try launch()
        return try body()
    }

    var name: String { "\(app)".capitalized }

    private func launch() throws {
        let url = try app.require()
        if !app.isRunning {
            _ = try Command.run("/usr/bin/open", ["-g", url.path], timeout: 20)
            Log.write("launched \(url.lastPathComponent)")
        }
        // A starting app is not reachable at first.
        while true {
            switch try consent(ask: false) {
            case noErr: return
            case OSStatus(errAEEventWouldRequireUserConsent): return try askForPermission()
            case OSStatus(errAEEventNotPermitted): throw denied
            case OSStatus(procNotFound) where Date() < deadline: usleep(300_000)
            case let status: throw BridgeError("\(name) cannot be reached (error \(status)). It may still be starting; try again.")
            }
        }
    }

    private var denied: BridgeError {
        BridgeError("macOS does not allow Kurbel to control \(name). The user can allow it in System Settings > Privacy & Security > Automation.")
    }

    private func target() throws -> NSAppleEventDescriptor {
        guard let id = Bundle(url: try app.require())?.bundleIdentifier else { throw BridgeError("\(name) is damaged.") }
        return NSAppleEventDescriptor(bundleIdentifier: id)
    }

    private func consent(ask: Bool) throws -> OSStatus {
        try withExtendedLifetime(target()) { AEDeterminePermissionToAutomateTarget($0.aeDesc, typeWildCard, typeWildCard, ask) }
    }

    /// Shows macOS's question once and waits a while for the user. Only the user answers it.
    private func askForPermission() throws {
        let answered: DispatchSemaphore
        if let permission { answered = permission } else {
            answered = DispatchSemaphore(value: 0)
            permission = answered
            Thread.detachNewThread { [self] in
                _ = try? consent(ask: true)
                answered.signal()
            }
        }
        guard answered.wait(timeout: .now() + max(1, min(40, deadline.timeIntervalSinceNow))) == .success else {
            throw BridgeError("macOS is asking the user whether Kurbel may control \(name). Ask them to answer that question, then try again.")
        }
        permission = nil
        guard try consent(ask: false) == noErr else { throw denied }
    }

    // MARK: Pointing at things

    let root = Reference(descriptor: .null(), kind: "application")

    func element(_ kind: String, _ selector: Selector, of owner: Reference) throws -> Reference {
        guard let code = try dictionary().classes[kind]?.code else { throw BridgeError("\(name) has no '\(kind)'.") }
        let form: String, data: NSAppleEventDescriptor
        switch selector {
        case .id(let id): (form, data) = ("ID  ", NSAppleEventDescriptor(string: id))
        case .index(let index): (form, data) = ("indx", NSAppleEventDescriptor(int32: Int32(index)))
        case .all: (form, data) = ("indx", .absolute("all "))
        }
        return try specifier(want: code, form: form, data: data, owner: owner, kind: kind)
    }

    func property(_ name: String, of owner: Reference) throws -> Reference {
        let term = try dictionary().property(name, of: owner.kind)
        return try specifier(want: "prop", form: "prop", data: NSAppleEventDescriptor(typeCode: term.code.fourCharCode),
                             owner: owner, kind: term.types.first ?? "any")
    }

    private func specifier(want: String, form: String, data: NSAppleEventDescriptor, owner: Reference, kind: String) throws -> Reference {
        let record = NSAppleEventDescriptor.record()
        record["want"] = NSAppleEventDescriptor(typeCode: want.fourCharCode)
        record["from"] = owner.descriptor
        record["form"] = NSAppleEventDescriptor(enumCode: form.fourCharCode)
        record["seld"] = data
        guard let descriptor = record.coerce(toDescriptorType: typeObjectSpecifier) else { throw BridgeError("Could not address a \(kind).") }
        return Reference(descriptor: descriptor, kind: kind)
    }

    // MARK: Events

    func get(_ reference: Reference) throws -> Any { decode(try send("coregetd", direct: reference.descriptor)) }

    /// Everything about an object, or about each object when the reference means several.
    func properties(of reference: Reference) throws -> Any { try get(property("properties", of: reference)) }

    func set(_ property: String, of owner: Reference, to value: Any) throws {
        let term = try dictionary().property(property, of: owner.kind)
        try send("coresetd", direct: self.property(property, of: owner).descriptor, ["data": encode(value, as: term.types, label: property)])
    }

    /// Creates an object at the front or back of a container. Returns a reference to it.
    func make(_ kind: String, in owner: Reference, atFront: Bool = true, properties: JSON = [:]) throws -> Reference {
        guard let code = try dictionary().classes[kind]?.code else { throw BridgeError("\(name) cannot make a '\(kind)'.") }
        var parameters = ["kocl": NSAppleEventDescriptor(typeCode: code.fourCharCode)]
        if owner.kind != "application" { parameters["insh"] = try location(in: owner, atFront: atFront) }
        if !properties.isEmpty { parameters["prdt"] = try record(properties, kind: kind) }
        return Reference(descriptor: try send("corecrel", direct: nil, parameters), kind: kind)
    }

    func location(in owner: Reference, atFront: Bool) throws -> NSAppleEventDescriptor {
        try location(atFront ? "bgng" : "end ", owner)
    }

    /// `position` is bgng, end, befo or afte.
    func location(_ position: String, _ object: Reference) throws -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record["kobj"] = object.descriptor
        record["kpos"] = NSAppleEventDescriptor(enumCode: position.fourCharCode)
        guard let location = record.coerce(toDescriptorType: typeInsertionLoc) else { throw BridgeError("Could not address a place in the document.") }
        return location
    }

    func move(_ object: Reference, to location: NSAppleEventDescriptor) throws { try send("coremove", direct: object.descriptor, ["insh": location]) }

    /// Runs a command from the app's dictionary.
    @discardableResult
    func call(_ command: String, on object: Reference?, _ arguments: JSON = [:]) throws -> Any {
        guard let entry = try dictionary().commands[command] else { throw BridgeError("\(name) has no command '\(command)'.") }
        var parameters: [String: NSAppleEventDescriptor] = [:]
        for (key, value) in arguments {
            guard let term = entry.parameters[ScriptingDictionary.spaced(key)] else {
                throw BridgeError("'\(command)' does not take '\(key)'. It takes \(entry.parameters.keys.sorted().map(ScriptingDictionary.underscored).joined(separator: ", ")).")
            }
            parameters[term.code] = try encode(value, as: term.types, label: key)
        }
        return decode(try send(entry.code, direct: object?.descriptor, parameters))
    }

    @discardableResult
    private func send(_ code: String, direct: NSAppleEventDescriptor?, _ parameters: [String: NSAppleEventDescriptor] = [:]) throws -> NSAppleEventDescriptor {
        let left = deadline.timeIntervalSinceNow
        guard left > 0.5 else { throw BridgeError("Out of time. Split the work into smaller calls.") }
        let event = NSAppleEventDescriptor(eventClass: String(code.prefix(4)).fourCharCode, eventID: String(code.suffix(4)).fourCharCode,
                                           targetDescriptor: try target(), returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let direct { event.setParam(direct, forKeyword: keyDirectObject) }
        for (key, value) in parameters { event.setParam(value, forKeyword: key.fourCharCode) }
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: left)
        } catch {
            throw problem((error as NSError).code, nil)
        }
        if let number = reply.paramDescriptor(forKeyword: "errn".fourCharCode)?.int32Value, number != 0 {
            throw problem(Int(number), reply.paramDescriptor(forKeyword: "errs".fourCharCode)?.stringValue)
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
    }

    private func problem(_ code: Int, _ message: String?) -> BridgeError {
        switch code {
        case Int(errAETimeout): BridgeError("\(name) did not answer in time. It may still be working, or a dialog may be open in it. Look at the app before trying again.")
        case Int(errAEEventNotPermitted): denied
        case Int(procNotFound), Int(connectionInvalid): BridgeError("\(name) quit or crashed. Try again to reopen it.")
        case Int(errAENoSuchObject), Int(errAEIllegalIndex): BridgeError("\(name) could not find that object. It may have been deleted or its document closed. \(message ?? "")")
        default: BridgeError("\(name): \(message ?? "the command failed") (error \(code)).")
        }
    }

    // MARK: Values

    func record(_ values: JSON, kind: String) throws -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        for (key, value) in values {
            let term = try dictionary().property(key, of: kind)
            record[term.code] = try encode(value, as: term.types, label: key)
        }
        return record
    }

    /// Converts a JSON value to the type the dictionary asks for.
    func encode(_ value: Any, as types: [String], label: String) throws -> NSAppleEventDescriptor {
        if let reference = value as? Reference { return reference.descriptor }
        if let descriptor = value as? NSAppleEventDescriptor { return descriptor }
        let type = types.first { $0 != "missing value" } ?? "any"
        func wrong(_ expected: String) -> BridgeError { BridgeError("'\(label)' must be \(expected).") }

        if try dictionary().values[type] != nil {
            guard let text = value as? String else { throw wrong("a \(type)") }
            return NSAppleEventDescriptor(enumCode: try dictionary().value(text, in: type).fourCharCode)
        }
        if let nested = value as? JSON, try dictionary().classes[type] != nil { return try record(nested, kind: type) }
        // Colours travel as 16-bit channels. Some properties call them "list of integer".
        if let hex = value as? String, type == "color" || type == "list of integer" { return .list(try Self.channels(hex).map { .init(int32: $0) }) }
        if type.hasPrefix("list of "), let items = value as? [Any] {
            return .list(try items.map { try encode($0, as: [String(type.dropFirst(8))], label: label) })
        }
        switch type {
        case "color": throw wrong("a colour such as #FF8800")
        case "integer":
            guard let number = value as? NSNumber, abs(number.doubleValue) < 2e9 else { throw wrong("a number") }
            return NSAppleEventDescriptor(int32: Int32(number.doubleValue.rounded()))
        case "real", "number":
            guard let number = value as? NSNumber else { throw wrong("a number") }
            return NSAppleEventDescriptor(double: number.doubleValue)
        case "boolean":
            guard let number = value as? NSNumber else { throw wrong("true or false") }
            return NSAppleEventDescriptor(boolean: number.boolValue)
        case "point":
            guard let point = value as? [NSNumber], point.count == 2 else { throw wrong("[x, y]") }
            return .list(point.map { NSAppleEventDescriptor(double: $0.doubleValue) })
        case "file":
            if let url = value as? URL { return NSAppleEventDescriptor(fileURL: url) }
            guard let path = value as? String else { throw wrong("a file path") }
            return NSAppleEventDescriptor(fileURL: try Paths.existing(path))
        case "text", "rich text", "any":
            if let text = value as? String { return NSAppleEventDescriptor(string: text) }
            throw wrong("text")
        default:
            throw BridgeError("'\(label)' needs a \(type), which is not supported.")
        }
    }

    /// #RRGGBB or #RRGGBBAA to 16-bit channels.
    static func channels(_ hex: String) throws -> [Int32] {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard [6, 8].contains(digits.count), let value = UInt32(digits, radix: 16) else { throw BridgeError("'\(hex)' is not a colour. Use #RRGGBB, such as #FF8800.") }
        return stride(from: digits.count * 4 - 8, through: 0, by: -8).map { Int32((value >> UInt32($0)) & 0xFF) * 257 }
    }

    /// Converts an answer to JSON values. References to objects become their id where they have one.
    func decode(_ value: NSAppleEventDescriptor) -> Any {
        let code = value.descriptorType.text
        switch code {
        case "null": return NSNull()
        case "true", "fals", "bool": return value.booleanValue
        case "long", "shor", "magn", "ushr": return Int(value.int32Value)
        case "comp", "ucom": return Int(value.coerce(toDescriptorType: typeIEEE64BitFloatingPoint)?.doubleValue ?? 0)
        case "doub", "sing", "ldbl": return (value.doubleValue * 1000).rounded() / 1000
        case "furl", "bmrk", "alis": return value.coerce(toDescriptorType: typeFileURL)?.fileURLValue?.path ?? NSNull()
        case "type":
            let name = value.typeCodeValue.text
            return name == "msng" ? NSNull() : loaded?.className(code: name) ?? name
        case "enum": return loaded?.valueName(code: value.enumCodeValue.text) ?? value.enumCodeValue.text
        case "list": return (0..<value.numberOfItems).map { decode(value.atIndex($0 + 1)!) }
        case "reco": return decodeRecord(value)
        case "obj ":
            if value["form"]?.enumCodeValue.text == "ID  ", let id = value["seld"] { return decode(id) }
            return "object"
        default: return value.stringValue ?? code
        }
    }

    private func decodeRecord(_ value: NSAppleEventDescriptor) -> JSON {
        let kind = value["pcls"].flatMap { loaded?.className(code: $0.typeCodeValue.text) }
        let terms = kind.flatMap { loaded?.properties(of: $0).values } .map(Array.init) ?? []
        let names = Dictionary(terms.map { ($0.code, $0.name) }) { first, _ in first }
        var result: JSON = [:]
        for index in 0..<value.numberOfItems {
            let code = value.keywordForDescriptor(at: index + 1).text
            // "usrf" holds keys that are plain text instead of codes: name, value, name, value.
            if code == "usrf", let pairs = value.atIndex(index + 1) {
                for pair in stride(from: 1, to: pairs.numberOfItems, by: 2) {
                    if let key = pairs.atIndex(pair)?.stringValue, let item = pairs.atIndex(pair + 1) { result[ScriptingDictionary.underscored(key)] = decode(item) }
                }
            } else if let item = value.atIndex(index + 1) {
                result[ScriptingDictionary.underscored(names[code] ?? (code == "pcls" ? "class" : code))] = decode(item)
            }
        }
        return result
    }
}

extension String {
    /// "docu" as the number Apple events use. Shorter codes are padded with spaces.
    var fourCharCode: FourCharCode { padding(toLength: 4, withPad: " ", startingAt: 0).utf16.reduce(0) { $0 << 8 + FourCharCode($1 & 0xFF) } }
}

extension FourCharCode {
    var text: String { String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: self >> $0) }, as: UTF8.self) }
}

extension NSAppleEventDescriptor {
    subscript(_ key: String) -> NSAppleEventDescriptor? {
        get { forKeyword(key.fourCharCode) }
        set { if let newValue { setDescriptor(newValue, forKeyword: key.fourCharCode) } }
    }

    static func list(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for item in items { list.insert(item, at: 0) }
        return list
    }

    /// "Every" and similar, for picking more than one element.
    static func absolute(_ ordinal: String) -> NSAppleEventDescriptor {
        var code = ordinal.fourCharCode
        return NSAppleEventDescriptor(descriptorType: "abso".fourCharCode, bytes: &code, length: 4)!
    }
}

extension ScriptedApp {
    /// A file given as the main object of a command, such as open.
    func fileReference(_ url: URL) -> Reference { Reference(descriptor: NSAppleEventDescriptor(fileURL: url), kind: "file") }
}
