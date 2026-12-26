import Foundation
import Testing
@testable import BridgeCore

@Test func blenderToolNamesAreUniqueAndPrefixed() {
    let names = BlenderTools.all.map(\.name)
    #expect(Set(names).count == names.count)
    #expect(names.allSatisfy { $0.hasPrefix("blender_") })
}

@Test func blenderRejectsUnknownArguments() {
    let tool = BlenderTools.all.first { $0.name == "blender_status" }!
    #expect(throws: BridgeError.self) {
        try tool.call(["bogus": true])
    }
}

@Test func blenderExportRefusesExistingFile() throws {
    let temp = try TemporaryDirectory()
    let existing = temp.url.appendingPathComponent("model.glb")
    try Data("stub".utf8).write(to: existing)
    let tool = BlenderTools.all.first { $0.name == "blender_export" }!
    #expect(throws: BridgeError.self) {
        try tool.call(["output": existing.path])
    }
}

@Test func blenderEditRequiresStepsAndRefusesExistingOutput() throws {
    let tool = BlenderTools.all.first { $0.name == "blender_edit" }!
    #expect(throws: BridgeError.self) {
        try tool.call(["steps": []])
    }
    let temp = try TemporaryDirectory()
    let existing = temp.url.appendingPathComponent("scene.blend")
    try Data("stub".utf8).write(to: existing)
    #expect(throws: BridgeError.self) {
        try tool.call(["output": existing.path, "steps": [["do": "add", "type": "cube"]]])
    }
}

@Test func blenderCopyRejectsNonBlendFiles() throws {
    let temp = try TemporaryDirectory()
    let wrong = temp.url.appendingPathComponent("not-a-blend.txt")
    try Data("hi".utf8).write(to: wrong)
    #expect(throws: BridgeError.self) {
        _ = try Blender.withCopy(of: wrong) { $0 }
    }
}

@Test func blenderToolsDoNotCollideWithVideoTools() {
    let all = (VideoTools.all + BlenderTools.all).map(\.name)
    #expect(Set(all).count == all.count)
}

@Test(.enabled(if: CreatorApp.blender.url != nil)) func blenderHeadlessEditInspectAndExportLive() throws {
    let temp = try TemporaryDirectory()
    let blend = temp.url.appendingPathComponent("smoke.blend")
    let glb = temp.url.appendingPathComponent("smoke.glb")

    let editTool = BlenderTools.all.first { $0.name == "blender_edit" }!
    let editOut = try editTool.call([
        "output": blend.path,
        "steps": [
            ["do": "add", "type": "sphere", "name": "KurbelSphere", "properties": ["location": [1, 2, 3]]],
            ["do": "material", "object": "KurbelSphere", "name": "Gold", "properties": ["color": [1.0, 0.8, 0.2, 1.0], "metallic": 0.9, "roughness": 0.2]],
        ],
    ])
    let editText = editOut.first?["text"] as? String ?? ""
    #expect(FileManager.default.fileExists(atPath: blend.path))
    #expect(editText.contains("KurbelSphere"))

    let inspectTool = BlenderTools.all.first { $0.name == "blender_inspect" }!
    let inspectOut = try inspectTool.call(["path": blend.path, "object": "KurbelSphere"])
    let inspectText = inspectOut.first?["text"] as? String ?? ""
    #expect(inspectText.contains("KurbelSphere"))
    #expect(inspectText.contains("MESH"))

    let exportTool = BlenderTools.all.first { $0.name == "blender_export" }!
    let exportOut = try exportTool.call(["path": blend.path, "output": glb.path])
    let exportText = exportOut.first?["text"] as? String ?? ""
    #expect(FileManager.default.fileExists(atPath: glb.path))
    #expect(exportText.contains("smoke.glb"))
}

@Test func liveEditsRequireConsentAndRejectFileArgumentsBeforeConnecting() throws {
    let tool = try #require(BlenderTools.all.first { $0.name == "blender_edit" })
    for extra: JSON in [[:], ["user_document": true, "path": "scene.blend"], ["user_document": true, "output": "new.blend"]] {
        var args: JSON = ["live": true, "steps": [["do": "invalid_test_action"]]]
        args.merge(extra) { _, value in value }
        do {
            _ = try tool.call(args)
            Issue.record("Invalid live edit accepted")
        } catch {
            #expect(String(describing: error).contains(extra.isEmpty ? "Ask before" : "Omit path"))
        }
    }
}
