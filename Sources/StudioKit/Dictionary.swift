import BridgeCore
import Foundation

/// An app's scripting dictionary (.sdef), read from the installed app. It turns names such as "blend mode" into the
/// four-letter codes Apple events use, so the rest of the code never contains codes and follows app updates.
struct ScriptingDictionary {
    struct Term { let name: String, code: String, types: [String], about: String }
    struct Class { var name: String, code: String, parent: String?, properties: [String: Term] = [:] }
    struct Command { let code: String, parameters: [String: Term] }

    private(set) var classes: [String: Class] = [:]
    private(set) var commands: [String: Command] = [:]
    /// Enumeration name to value name to code.
    private(set) var values: [String: [String: String]] = [:]
    private var classNames: [String: String] = [:]
    private var valueNames: [String: String] = [:]

    init(app: URL) throws {
        let resources = app.appendingPathComponent("Contents/Resources")
        let files = (try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        guard let file = files.first(where: { $0.pathExtension == "sdef" }) else {
            throw BridgeError("\(app.lastPathComponent) has no scripting dictionary, so it cannot be controlled in the background.")
        }
        try self.init(XMLDocument(contentsOf: file, options: .documentXInclude))
    }

    init(_ document: XMLDocument) throws {
        for suite in document.rootElement()?.elements(forName: "suite") ?? [] {
            for item in suite.children?.compactMap({ $0 as? XMLElement }) ?? [] { read(item) }
        }
        guard !classes.isEmpty else { throw BridgeError("The app's scripting dictionary could not be read.") }
    }

    private mutating func read(_ item: XMLElement) {
        let name = item["name"] ?? item["extends"] ?? "", code = item["code"] ?? ""
        switch item.name {
        case "class", "class-extension", "record-type":
            var entry = classes[name] ?? Class(name: name, code: code, parent: nil)
            if !code.isEmpty { entry.code = code; classNames[code] = classNames[code] ?? name }
            // Pixelmator Pro's document "inherits" the standard document of the same name; both are merged here.
            if let parent = item["inherits"], parent != name { entry.parent = parent }
            for property in item.elements(forName: "property") + item.elements(forName: "contents") {
                let term = Self.term(property)
                entry.properties[term.name] = term
            }
            classes[name] = entry
        case "command":
            var parameters: [String: Term] = [:]
            for parameter in item.elements(forName: "parameter") {
                let term = Self.term(parameter)
                parameters[term.name] = term
            }
            // Two commands may share a name, such as "flatten". The first one wins.
            if commands[name] == nil { commands[name] = Command(code: code, parameters: parameters) }
        case "enumeration":
            for value in item.elements(forName: "enumerator") {
                guard let label = value["name"], let code = value["code"] else { continue }
                values[name, default: [:]][label] = code
                valueNames[code] = valueNames[code] ?? label
            }
        default: break
        }
    }

    private static func term(_ element: XMLElement) -> Term {
        var types = element.elements(forName: "type").compactMap { type in
            type["type"].map { type["list"] == "yes" ? "list of \($0)" : $0 }
        }
        if let type = element["type"] { types.append(type) }
        return Term(name: element["name"] ?? "", code: element["code"] ?? "", types: types, about: element["description"] ?? "")
    }

    func className(code: String) -> String? { classNames[code] }
    func valueName(code: String) -> String? { valueNames[code] }

    /// All properties of a class, including inherited ones.
    func properties(of name: String) -> [String: Term] {
        guard let entry = classes[name] else { return [:] }
        let inherited = entry.parent.map(properties(of:)) ?? [:]
        return inherited.merging(entry.properties) { _, own in own }
    }

    func isKind(_ name: String, of ancestor: String) -> Bool {
        name == ancestor || classes[name]?.parent.map { isKind($0, of: ancestor) } == true
    }

    func subclasses(of name: String) -> [String] { classes.keys.filter { $0 != name && isKind($0, of: name) }.sorted() }

    func property(_ name: String, of owner: String) throws -> Term {
        let all = properties(of: owner), wanted = Self.spaced(name)
        guard let term = all[wanted] else {
            let known = all.keys.filter { !["class", "properties"].contains($0) }.sorted().map(Self.underscored)
            throw BridgeError("A \(owner) has no property '\(name)'. It has \(known.joined(separator: ", ")).")
        }
        return term
    }

    func value(_ name: String, in enumeration: String) throws -> String {
        let options = values[enumeration] ?? [:], wanted = Self.spaced(name).lowercased()
        guard let match = options.first(where: { $0.key.lowercased() == wanted }) else {
            throw BridgeError("'\(name)' is not a \(enumeration). Use \(options.keys.sorted().map(Self.underscored).joined(separator: ", ")).")
        }
        return match.value
    }

    /// Tools write names the JSON way, "blend_mode"; dictionaries write "blend mode".
    static func spaced(_ name: String) -> String { name.replacingOccurrences(of: "_", with: " ") }
    static func underscored(_ name: String) -> String { name.replacingOccurrences(of: " ", with: "_") }
}

extension XMLElement {
    fileprivate subscript(_ name: String) -> String? { attribute(forName: name)?.stringValue }
}
