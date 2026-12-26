import BridgeCore
import Foundation

public enum AffinityTools {
    public static let all: [Tool] = [affinityServers, affinityOpenCopy]

    static let affinityServers = Tool(
        name: "affinity_servers",
        description: "Affinity (v3+) has its own built-in MCP server. Shows whether it is installed, running, listening, and how to connect.",
        schema: Schema.object([:]),
        readOnly: true
    ) { _ in
        textContent(try Affinity.servers())
    }

    static let affinityOpenCopy = Tool(
        name: "affinity_open_copy",
        description: "Open a temporary working copy of an Affinity or image file in Affinity in the background, so the user's original file is never modified.",
        schema: Schema.object(["path": Schema.field("string", "Absolute path to .af, .afdesign, .svg, .pdf, .psd, .png, etc.")], required: ["path"]),
        readOnly: false
    ) { args in
        textContent(try Affinity.openCopy(try args.string("path")))
    }
}
