import Foundation

/// One MCP tool. Any module can define tools; the host decides which ones an agent sees.
public struct Tool {
    public let name: String, description: String, schema: JSON, readOnly: Bool
    /// Returns MCP content blocks.
    public let run: (Arguments) throws -> [JSON]

    public init(name: String, description: String, schema: JSON, readOnly: Bool, run: @escaping (Arguments) throws -> [JSON]) {
        self.name = name; self.description = description; self.schema = schema; self.readOnly = readOnly; self.run = run
    }

    public var definition: JSON {
        ["name": name, "description": description, "inputSchema": schema,
         "annotations": ["readOnlyHint": readOnly, "destructiveHint": false, "openWorldHint": false]]
    }

    /// Checks argument names before running, so a typo is explained instead of ignored.
    public func call(_ arguments: JSON, session: String = "local") throws -> [JSON] {
        let allowed = Set((schema["properties"] as? JSON ?? [:]).keys)
        let unknown = Set(arguments.keys).subtracting(allowed)
        guard unknown.isEmpty else {
            throw BridgeError("Unknown argument: \(unknown.sorted().joined(separator: ", ")). \(name) takes \(allowed.sorted().joined(separator: ", ")).")
        }
        return try run(Arguments(arguments, session: session))
    }
}

/// Short helpers for writing tool schemas and results.
public enum Schema {
    public static func field(_ type: String, _ about: String) -> JSON { ["type": type, "description": about] }
    public static func object(_ properties: JSON, required: [String] = []) -> JSON {
        ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
    }
    public static func array(_ item: JSON, _ about: String) -> JSON { ["type": "array", "items": item, "description": about] }
}

public func textContent(_ value: Any) -> [JSON] { [["type": "text", "text": value as? String ?? jsonText(value)]] }
public func imageContent(jpeg: Data) -> JSON { ["type": "image", "mimeType": "image/jpeg", "data": jpeg.base64EncodedString()] }

