import Foundation
import Testing
@testable import BridgeCore

@Test func everyCreatorAppHasAGuidePlusWorkflowsAndXcode() {
    let ids = AppGuides.all.map(\.id)
    let uris = AppGuides.all.map(\.uri)
    #expect(AppGuides.all.count == CreatorApp.allCases.count + 2)
    #expect(Set(ids).count == ids.count)
    #expect(Set(uris).count == uris.count)
    #expect(uris.allSatisfy { $0.hasPrefix("kurbel://guides/") })

    let coveredApps = Set(AppGuides.all.compactMap(\.app))
    #expect(coveredApps == Set(CreatorApp.allCases))
    #expect(AppGuides.find("workflows") != nil)
    #expect(AppGuides.find("blender") != nil)
    #expect(AppGuides.find("affinity") != nil)
    #expect(AppGuides.find("xcode") != nil)
}

@Test func everyGuideHasAllStandardSectionsAndOfficialSources() {
    let officialPrefixes = [
        "https://support.apple.com",
        "https://developer.apple.com",
        "https://www.apple.com",
        "https://docs.blender.org",
        "https://www.affinity.studio",
        "https://affin.co",
    ]
    for guide in AppGuides.all {
        #expect(guide.sections.map(\.id) == AppGuide.standardSectionIDs, "\(guide.id) section order")
        for section in guide.sections {
            #expect(!section.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(guide.id).\(section.id)")
        }
        let sources = guide.section("sources") ?? ""
        #expect(officialPrefixes.contains { sources.contains($0) }, "\(guide.id) missing official source URL")
    }
}

@Test func guideLookupHandlesIDsTitlesBundleIDsURIsAndAliases() {
    let expected: [(String, String)] = [
        ("fcp", "final_cut"),
        ("Final Cut Pro", "final_cut"),
        (CreatorApp.finalCut.rawValue, "final_cut"),
        ("kurbel://guides/final-cut-pro", "final_cut"),
        ("motion", "motion"),
        ("compressor", "compressor"),
        ("pixelmator pro", "pixelmator"),
        ("logic pro", "logic"),
        ("keynote", "keynote"),
        ("pages", "pages"),
        ("numbers", "numbers"),
        ("workflows", "workflows"),
        ("blender", "blender"),
        ("org.blenderfoundation.blender", "blender"),
        ("kurbel://guides/blender", "blender"),
        ("affinity", "affinity"),
        ("com.canva.affinity", "affinity"),
        ("kurbel://guides/affinity", "affinity"),
        ("xcode", "xcode"),
        ("com.apple.dt.xcode", "xcode"),
        ("kurbel://guides/xcode", "xcode"),
    ]
    for (query, id) in expected {
        #expect(AppGuides.find(query)?.id == id, "query '\(query)' should resolve to '\(id)'")
    }
    #expect(AppGuides.find("nonexistent-app") == nil)
}

@Test func appGuideToolReturnsIndexGuidesSectionsAndErrors() throws {
    let index = try AppGuides.tool.call([:])
    let indexText = index.first?["text"] as? String ?? ""
    for guide in AppGuides.all {
        #expect(indexText.contains(guide.title), "index missing \(guide.title)")
    }

    let fcp = try AppGuides.tool.call(["app": "fcp"])
    let fcpText = fcp.first?["text"] as? String ?? ""
    #expect(fcpText.contains("Magnetic Timeline"))
    #expect(fcpText.contains("fcp_build_timeline"))

    let logicShortcuts = try AppGuides.tool.call(["app": "logic", "section": "shortcuts"])
    let shortcutsText = logicShortcuts.first?["text"] as? String ?? ""
    #expect(shortcutsText.contains("Cmd+B"))
    #expect(shortcutsText.contains("Piano Roll"))

    let logicPitfalls = try AppGuides.tool.call(["app": "logic", "section": "pitfalls"])
    let pitfallsText = logicPitfalls.first?["text"] as? String ?? ""
    #expect(pitfallsText.contains("C3"))

    let blender = try AppGuides.tool.call(["app": "blender"])
    let blenderText = blender.first?["text"] as? String ?? ""
    #expect(blenderText.contains("--python-exit-code 1"))
    #expect(blenderText.contains("bpy.data"))

    let affinity = try AppGuides.tool.call(["app": "affinity"])
    let affinityText = affinity.first?["text"] as? String ?? ""
    #expect(affinityText.contains("localhost:6767/sse"))
    #expect(affinityText.contains("JSLib"))

    let pixelmatorTools = try AppGuides.tool.call(["app": "pixelmator", "section": "tools"])
    let pixelmatorText = pixelmatorTools.first?["text"] as? String ?? ""
    #expect(pixelmatorText.contains("detect_face"))
    #expect(pixelmatorText.contains("detect_qr_code"))

    let xcode = try AppGuides.tool.call(["app": "xcode"])
    let xcodeText = xcode.first?["text"] as? String ?? ""
    #expect(xcodeText.contains("xcodebuild"))
    #expect(xcodeText.contains("mcpbridge"))

    #expect(throws: BridgeError.self) { try AppGuides.tool.call(["app": "photoshop"]) }
    #expect(throws: BridgeError.self) { try AppGuides.tool.call(["app": "motion", "section": "bogus"]) }
}

@Test func serverAdvertisesAndServesGuideResources() throws {
    let server = Server(tools: { [AppGuides.tool] }, write: { _ in })

    let hello = server.handle(["id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])?["result"] as? JSON
    let capabilities = hello?["capabilities"] as? JSON
    #expect(capabilities?["resources"] != nil)
    #expect((hello?["instructions"] as? String)?.contains("app_guide") == true)

    let listResult = server.handle(["id": 2, "method": "resources/list"])?["result"] as? JSON
    let resources = try #require(listResult?["resources"] as? [JSON])
    #expect(resources.count == AppGuides.all.count + CraftLibrary.domainResourceDefinitions.count)
    #expect(JSONSerialization.isValidJSONObject(resources))
    #expect(resources.allSatisfy { $0["mimeType"] as? String == "text/markdown" })

    let readResult = server.handle(["id": 3, "method": "resources/read", "params": ["uri": "kurbel://guides/motion"]])?["result"] as? JSON
    let contents = try #require(readResult?["contents"] as? [JSON])
    #expect(contents.first?["uri"] as? String == "kurbel://guides/motion")
    #expect((contents.first?["text"] as? String)?.contains("OZML") == true)

    let blenderRead = server.handle(["id": 6, "method": "resources/read", "params": ["uri": "kurbel://guides/blender"]])?["result"] as? JSON
    let blenderContents = try #require(blenderRead?["contents"] as? [JSON])
    #expect((blenderContents.first?["text"] as? String)?.contains("--python-exit-code 1") == true)
    #expect((blenderContents.first?["text"] as? String)?.contains("bpy.data") == true)

    let affinityRead = server.handle(["id": 7, "method": "resources/read", "params": ["uri": "kurbel://guides/affinity"]])?["result"] as? JSON
    let affinityContents = try #require(affinityRead?["contents"] as? [JSON])
    #expect((affinityContents.first?["text"] as? String)?.contains("localhost:6767/sse") == true)
    #expect((affinityContents.first?["text"] as? String)?.contains("JSLib") == true)

    let xcodeRead = server.handle(["id": 8, "method": "resources/read", "params": ["uri": "kurbel://guides/xcode"]])?["result"] as? JSON
    let xcodeContents = try #require(xcodeRead?["contents"] as? [JSON])
    #expect((xcodeContents.first?["text"] as? String)?.contains("xcodebuild") == true)
    #expect((xcodeContents.first?["text"] as? String)?.contains("mcpbridge") == true)

    let missing = server.handle(["id": 4, "method": "resources/read", "params": ["uri": "kurbel://guides/nope"]])?["error"] as? JSON
    #expect(missing?["code"] as? Int == -32602)

    let toolCall = server.handle(["id": 5, "method": "tools/call", "params": ["name": "app_guide", "arguments": ["app": "numbers", "section": "tools"]]])?["result"] as? JSON
    #expect(toolCall?["isError"] == nil)
    let toolText = (toolCall?["content"] as? [JSON])?.first?["text"] as? String ?? ""
    #expect(toolText.contains("numbers_export"))
}
