import Foundation
import Testing
@testable import BridgeCore

@Test func everyCraftDomainHasMultipleUniqueRichCards() {
    let ids = CraftLibrary.all.map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(CraftLibrary.all.count >= 25)
    for domain in CraftDomain.allCases {
        let cards = CraftLibrary.cards(in: domain)
        #expect(cards.count >= 4, "domain \(domain.rawValue) should have at least 4 cards")
        for card in cards {
            #expect((1...3).contains(card.priority), "\(card.id) priority")
            #expect(!card.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(card.id) summary")
            #expect(!card.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(card.id) body")
        }
    }
}

@Test func craftContextCatalogStaysCompactAndListsAllDomains() throws {
    let result = try CraftLibrary.tool.call([:])
    let text = result.first?["text"] as? String ?? ""
    for domain in CraftDomain.allCases {
        #expect(text.contains(domain.rawValue), "catalog missing \(domain.rawValue)")
        #expect(text.contains(domain.uri), "catalog missing \(domain.uri)")
    }
    #expect(text.count < 3500, "catalog should stay compact so it never overwhelms context")
}

@Test func craftFilterNarrowsByQuerySynonymsPlatformAppAndTags() throws {
    let igReels = try CraftFilter.run(CraftRequest(query: "ig reel safe zones", platform: "instagram"))
    #expect(igReels.included.first?.id == "instagram-reels-specs")
    #expect(igReels.rendered.contains("1080 × 1920"))
    #expect(igReels.rendered.contains("3:4"))

    let badEditing = try CraftFilter.run(CraftRequest(query: "bad editing mistakes to avoid", app: "fcp"))
    #expect(badEditing.included.contains { $0.id == "bad-editing-antipatterns" })
    #expect(badEditing.rendered.contains("Flash Frames"))

    let blenderPBR = try CraftFilter.run(CraftRequest(query: "blender product bevel pbr", app: "blender"))
    #expect(blenderPBR.included.allSatisfy { $0.apps.contains("blender") })
    #expect(blenderPBR.included.contains { $0.id == "pbr-materials-and-textures" || $0.id == "3d-scale-topology-and-bevels" })

    let lufs = try CraftFilter.run(CraftRequest(tags: ["lufs"]))
    #expect(lufs.included.contains { $0.id == "audio-loudness-lufs-standards" })
    #expect(lufs.rendered.contains("-14 LUFS"))
}

@Test func craftFilterEnforcesBudgetsAndProducesCompactOverflow() throws {
    let tight = try CraftFilter.run(CraftRequest(domain: "editing", maxResults: 2, maxChars: 1200))
    #expect(tight.included.count <= 2)
    #expect(!tight.overflow.isEmpty)
    #expect(tight.rendered.contains("More Matching Cards"))

    let brief = try CraftFilter.run(CraftRequest(domain: "directing", detail: "brief", maxResults: 10))
    #expect(brief.included.count == CraftLibrary.cards(in: .directing).count)
    #expect(brief.rendered.count < 2500)

    let byIDs = try CraftFilter.run(CraftRequest(ids: ["murch-rule-of-six", "instagram-reels-specs"]))
    #expect(byIDs.included.map(\.id) == ["murch-rule-of-six", "instagram-reels-specs"])
}

@Test func craftFilterRejectsInvalidArgumentsClearly() {
    #expect(throws: BridgeError.self) { try CraftFilter.run(CraftRequest(domain: "unknown_domain")) }
    #expect(throws: BridgeError.self) { try CraftFilter.run(CraftRequest(domain: "editing", detail: "mega")) }
    #expect(throws: BridgeError.self) { try CraftFilter.run(CraftRequest(ids: ["no-such-card"])) }
}

@Test func serverExposesCraftResourcesAndTool() throws {
    let server = Server(tools: { [CraftLibrary.tool] }, write: { _ in })
    let hello = server.handle(["id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])?["result"] as? JSON
    #expect((hello?["instructions"] as? String)?.contains("craft_context") == true)

    let list = server.handle(["id": 2, "method": "resources/list"])?["result"] as? JSON
    let resources = try #require(list?["resources"] as? [JSON])
    for domain in CraftDomain.allCases {
        #expect(resources.contains { $0["uri"] as? String == domain.uri }, "missing resource \(domain.uri)")
    }

    let read = server.handle(["id": 3, "method": "resources/read", "params": ["uri": "kurbel://craft/3d"]])?["result"] as? JSON
    let contents = try #require(read?["contents"] as? [JSON])
    #expect((contents.first?["text"] as? String)?.contains("Principled BSDF") == true)

    let call = server.handle(["id": 4, "method": "tools/call", "params": ["name": "craft_context", "arguments": ["query": "instagram reel safe zones", "max_results": 2]]])?["result"] as? JSON
    #expect(call?["isError"] == nil)
    let text = (call?["content"] as? [JSON])?.first?["text"] as? String ?? ""
    #expect(text.contains("instagram-reels-specs"))
}

@Test func craftAnswersNeverExceedTheRequestedSize() throws {
    for query in ["instagram reel", "documentary interview sound", "blender product render", "thumbnail"] {
        for limit in [800, 900, 2000, 7000, 24000] {
            for detail in ["brief", "standard", "full"] {
                let result = try CraftFilter.run(CraftRequest(query: query, detail: detail, maxResults: 15, maxChars: limit))
                #expect(result.rendered.count <= limit, "\(query), \(detail), \(limit)")
                #expect(!result.included.isEmpty)
            }
        }
    }
    #expect(try CraftFilter.run(CraftRequest(query: "instagram reel")).rendered.count <= 7000)
    let small = try CraftFilter.run(CraftRequest(query: "instagram reel safe zones", maxChars: 900))
    #expect(small.included.first?.id == "instagram-reels-specs" && small.rendered.contains("Shortened to fit"))
}
