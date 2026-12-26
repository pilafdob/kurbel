import AudioToolbox
import Foundation

/// The effects, transitions, titles and generators a Final Cut Pro timeline can use, with the uids FCPXML needs.
///
/// Most are Motion templates on disk, so their published parameters can be read from the template. Final Cut Pro finds a
/// parameter only by its key, a path of object ids; how those paths are built was found by importing candidates with
/// fcptool and seeing which ones it accepted (see docs/research.md).
struct Effect {
    enum Kind: String, CaseIterable { case effect, transition, title, generator, audio }
    struct Parameter {
        var name: String, key: String, type = "number", value: String? = nil, choices: [(name: String, tag: Int)] = [], range: String? = nil
        var json: JSON {
            var out: JSON = ["name": name, "type": type]
            if let value { out["default"] = value }
            if !choices.isEmpty { out["choices"] = choices.map(\.name); out["default"] = choices.first { "\($0.tag)" == value }?.name }
            if let range { out["range"] = range }
            return out
        }
    }

    let kind: Kind, name: String, category: String, uid: String
    var file: URL?
    var builtIn: [Parameter] = []

    var json: JSON { ["kind": kind.rawValue, "name": name, "category": category, "uid": uid] }

    func parameters() throws -> [Parameter] {
        guard let file else { return builtIn }
        return try MotionDocument(url: file).published()
    }
}

enum Effects {
    // MARK: Catalogue

    /// Scanning about 1,100 folders takes a moment, so the shipped ones are read once. The user's own are read every time.
    private static let shipped: [Effect] = builtIn + audioBundles + folders(shippedRoots, prefix: "...") + audioUnits
    static var all: [Effect] { folders([MotionTemplates.userFolder], prefix: "~") + shipped }

    private static var shippedRoots: [URL] {
        let app = CreatorApp.finalCut.url?.appendingPathComponent("Contents/PlugIns/MediaProviders/MotionEffect.fxp/Contents/Resources")
        return ["METemplates", "PETemplates", "Templates"].compactMap { app?.appendingPathComponent("\($0).localized") }
            + [URL(fileURLWithPath: "/Library/Application Support/Final Cut Pro/Templates.localized")]
    }

    private static func folders(_ roots: [URL], prefix: String) -> [Effect] {
        let kinds: [String: Effect.Kind] = ["moef": .effect, "motr": .transition, "moti": .title, "motn": .generator]
        var out: [Effect] = [], seen: Set<String> = []
        for root in roots {
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            while let url = files?.nextObject() as? URL {
                guard let kind = kinds[url.pathExtension] else { continue }
                let path = String(url.path.dropFirst(root.path.count + 1)), parts = path.components(separatedBy: "/")
                // Old iMovie templates stay on disk for old projects but Final Cut Pro does not offer them.
                guard ["Titles", "Effects", "Transitions", "Generators"].contains(plain(parts[0])), parts.count > 2,
                      !path.contains("QCReplacements"), !path.contains("iMovie"), seen.insert(path).inserted else { continue }
                out.append(Effect(kind: kind, name: url.deletingPathExtension().lastPathComponent,
                                  category: parts.dropFirst().dropLast(2).map(plain).joined(separator: "/"), uid: "\(prefix)/\(path)", file: url))
            }
        }
        return out.sorted { ($0.kind.rawValue, $0.category, $0.name) < ($1.kind.rawValue, $1.category, $1.name) }
    }

    private static func plain(_ folder: String) -> String { folder.replacingOccurrences(of: ".localized", with: "") }

    private static func plugIn(_ id: String) -> String { "FxPlug:\(id)" }
    static let crossDissolve = plugIn("4731E73A-8DAC-4113-9A30-AE85B1761265")
    static let colorAdjustments = plugIn("7E2022A5-202B-4EEB-A311-AC2B585D01B0")

    /// Effects compiled into Final Cut Pro. Names and keys are from its own export; the list was tested with fcptool.
    private static let builtIn: [Effect] = {
        func numbers(_ list: [(String, String)], range: String) -> [Effect.Parameter] {
            list.map { .init(name: $0.0, key: $0.1, value: "0", range: range) }
        }
        let color = numbers([("Exposure", "3"), ("Contrast", "17"), ("Brightness", "2"), ("Highlights", "7"), ("Black Point", "1"), ("Shadows", "4"),
                             ("Saturation", "16"), ("Highlights Warmth", "10"), ("Highlights Tint", "11"), ("Midtones Warmth", "12"),
                             ("Midtones Tint", "13"), ("Shadows Warmth", "14"), ("Shadows Tint", "15")], range: "-100 to 100")
        let wheels: [Effect.Parameter] = [.init(name: "Temperature", key: "8890", value: "5000", range: "kelvin, 2500 to 10000"),
                                          .init(name: "Tint", key: "8891", value: "0"), .init(name: "Hue", key: "8892", value: "0", range: "degrees")]
        let dissolve: [Effect.Parameter] = [.init(name: "Amount", key: "2", value: "50"), .init(name: "Ease Amount", key: "51", value: "0")]
        let fade: [Effect.Parameter] = [.init(name: "Midpoint", key: "1", value: "50"), .init(name: "Hold", key: "2", value: "25")]
        let filters = [Effect(kind: .effect, name: "Color Adjustments", category: "Color", uid: colorAdjustments, builtIn: color),
                       Effect(kind: .effect, name: "Color Wheels", category: "Color", uid: plugIn("52A68C6D-B49C-41AA-B3EA-03945D0C8EB4"), builtIn: wheels),
                       Effect(kind: .effect, name: "Noise Reduction", category: "Basics", uid: "HENoiseReduction")]
        let transitions: [(String, String, String, [Effect.Parameter])] = [
            ("Cross Dissolve", "Dissolves", "4731E73A-8DAC-4113-9A30-AE85B1761265", dissolve), ("Fade To Color", "Dissolves", "F779C565-486D-4633-8035-0374B4DB8F5C", fade),
            ("Wipe", "Wipes", "857E2FBA-98DB-411B-A88C-CE6ABC1F65D8", [.init(name: "Angle", key: "3", value: "0")]),
            ("Chevron", "Wipes", "75E22682-425A-4B5A-A056-0ABC59B7B821", []), ("Circle", "Wipes", "1C52AC71-7116-4248-B51F-5F5641EA9EDD", []),
            ("Band", "Wipes", "8AD995CC-8DD6-4652-A3D2-B1468DCC6203", []), ("Center", "Wipes", "539C8A29-BBED-4670-B774-338109A7DB68", []),
            ("Checker", "Wipes", "BD9D0933-6EB1-4E58-A8E7-3B49B552ED0C", []), ("Inset Wipe", "Wipes", "5F0E1FA2-C172-4AFF-88CB-64B0F08195E4", []),
            ("Clock", "Wipes", "B2C3F87B-2A21-4E13-8173-46ED4FEBC57A", []), ("Letter X", "Wipes", "743DCA2A-B49F-4B19-8A52-B9575D631139", []),
            ("Star", "Wipes", "F92E8AA4-FEB7-4746-B049-287D956E1716", []), ("Slide", "Movements", "6AAB0D54-FCD8-4EBD-A62D-D352A5ED1648", []),
            ("Spin", "Movements", "196B9DB2-28FD-420F-9BA1-3F0E9EEBBAAA", []), ("Ripple", "Movements", "D386C0D5-5BD3-4A0D-86FC-6B9878C76451", []),
            ("Puzzle", "Movements", "8473FF7F-38B9-43D4-AD3B-AFE0F75F8757", []), ("Swap", "Movements", "ED30AF7F-E5F2-4E1D-9ED8-74F6F055887F", []),
            ("Mosaic", "Movements", "66B87635-119C-40B2-BF6E-537A3165FB95", []), ("Page Curl", "Movements", "21B9D89C-4162-43FF-BA07-B019989E4940", []),
            ("Cube", "Objects", "653CCCCD-6CB1-4602-B9B3-181B1C53E069", []), ("Doorway", "Objects", "ED6B803E-CAF7-46CE-85A4-0811D457749F", []),
            ("Zoom & Pan", "Blurs", "662A1077-43A0-4340-BBA9-5580BA4C729C", []), ("Simple", "Blurs", "D1486D23-5E52-449A-B5ED-CB3E80650041", []),
        ]
        return filters + transitions.map { Effect(kind: .transition, name: $0.0, category: $0.1, uid: plugIn($0.2), builtIn: $0.3) }
    }()

    /// Final Cut Pro's own audio presets, such as Cathedral or Telephone. The file name is the uid.
    private static let audioBundles: [Effect] = {
        guard let folder = CreatorApp.finalCut.url?.appendingPathComponent("Contents/Frameworks/Flexo.framework/Versions/A/Resources/Effect Bundles") else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().filter { $0.hasSuffix(".audio.effectBundle") }.map { file in
            let parts = file.components(separatedBy: ".")
            return Effect(kind: .audio, name: parts[0], category: parts.count > 3 ? parts[1] : "Audio", uid: file)
        }
    }()

    private static let audioUnits: [Effect] = {
        var out: [Effect] = []
        var wanted = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: 0, componentManufacturer: 0, componentFlags: 0, componentFlagsMask: 0)
        var next = AudioComponentFindNext(nil, &wanted)
        while let component = next {
            var found = AudioComponentDescription(), name: Unmanaged<CFString>?
            AudioComponentGetDescription(component, &found)
            AudioComponentCopyName(component, &name)
            let uid = String(format: "AudioUnit: 0x%08x%08x%08x", found.componentType, found.componentSubType, found.componentManufacturer)
            out.append(Effect(kind: .audio, name: (name?.takeRetainedValue() as String?) ?? uid, category: "Audio Units", uid: uid))
            next = AudioComponentFindNext(component, &wanted)
        }
        return out
    }()

    // MARK: Lookup

    static func search(_ query: String?, kind: Effect.Kind?) -> [Effect] {
        let words = (query ?? "").lowercased().split(separator: " ")
        return all.filter { effect in
            let text = "\(effect.name) \(effect.category) \(effect.kind.rawValue)".lowercased()
            return (kind == nil || effect.kind == kind) && words.allSatisfy(text.contains)
        }
    }

    /// Accepts a uid or an exact name, so Claude can write "Gaussian" and is told when that is ambiguous.
    static func find(_ text: String, kinds: [Effect.Kind]) throws -> Effect {
        let candidates = all.filter { kinds.contains($0.kind) }
        if let exact = candidates.first(where: { $0.uid == text }) { return exact }
        // Final Cut Pro calls its newer audio presets "Cathedral 2" and so on.
        let named = candidates.filter { effect in
            [text, text + " 2"].contains { effect.name.caseInsensitiveCompare($0) == .orderedSame && ($0 == text || effect.kind == .audio) }
        }
        if named.count == 1 { return named[0] }
        let what = kinds.map(\.rawValue).joined(separator: " or ")
        guard named.isEmpty else {
            throw BridgeError("'\(text)' names \(named.count) \(what)s. Use the uid of one: \(named.map(\.uid).joined(separator: ", ")).")
        }
        let near = candidates.filter { $0.name.localizedCaseInsensitiveContains(text) }.prefix(5).map(\.name)
        throw BridgeError("No \(what) is called '\(text)'. \(near.isEmpty ? "" : "Similar: \(near.joined(separator: ", ")). ")Search with fcp_effects.")
    }

    /// Final Cut Pro silently cuts a value off at the end of its range, so refuse it instead. Many sliders are stored as
    /// 0 to 1 but shown as 0 to 100, which is an easy mistake to make.
    private static func check(_ numbers: [Double], for parameter: Effect.Parameter) throws {
        guard let match = parameter.range?.firstMatch(of: #/(-?[0-9.]+) to (-?[0-9.]+)/#),
              let low = Double(match.1), let high = Double(match.2), let wrong = numbers.first(where: { $0 < low || $0 > high }) else { return }
        let shown = String(format: "%g", wrong), scaled = String(format: "%g", wrong / 100)
        let hint = low == 0 && high == 1 && wrong > 1 && wrong <= 100 ? " If you mean \(shown) on a slider from 0 to 100, use \(scaled)." : ""
        throw BridgeError("'\(parameter.name)' goes from \(match.1) to \(match.2), so \(shown) is not possible.\(hint)")
    }

    /// FCPXML text for a parameter value: numbers, true or false, "#RRGGBB" colours, [x, y] points, or one of the choices.
    static func value(_ raw: Any, for parameter: Effect.Parameter) throws -> String {
        guard parameter.type != "media" else { throw BridgeError("'\(parameter.name)' is a drop zone. Fill it in the template with motion_edit (media), or in Final Cut Pro.") }
        if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { try check([number.doubleValue], for: parameter) }
        if let number = raw as? NSNumber { return number === kCFBooleanTrue ? "1" : number === kCFBooleanFalse ? "0" : number.stringValue }
        if let list = raw as? [NSNumber] { try check(list.map(\.doubleValue), for: parameter); return list.map(\.stringValue).joined(separator: " ") }
        guard let text = raw as? String else { throw BridgeError("'\(parameter.name)' needs a number, text or a list of numbers.") }
        if parameter.type == "color" { return try Color(hex: text).components.map { String(format: "%.4g", $0) }.joined(separator: " ") }
        if let choice = parameter.choices.first(where: { $0.name.caseInsensitiveCompare(text) == .orderedSame }) { return "\(choice.tag)" }
        if !parameter.choices.isEmpty { throw BridgeError("'\(parameter.name)' takes one of: \(parameter.choices.map(\.name).joined(separator: ", ")).") }
        return text
    }
}
