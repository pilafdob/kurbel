import BridgeCore
import Foundation
import Testing
@testable import StudioKit

struct PixelmatorRegressionTests {
    @Test(.enabled(if: CreatorApp.pixelmator.url != nil))
    func shapeInsertion() throws {
        let app = Pixelmator.app
        let document = try Pixelmator.document("test")
        let group = try app.element("layer", .id("group"), of: document)
        for owner in [document, group] {
            let layers = try app.element("layer", .all, of: owner)
            for type in ["rectangle", "rounded_rectangle", "ellipse", "polygon", "star", "line"] {
                let plan = try Pixelmator.layerCreation(type, in: owner)
                #expect(plan.kind == ScriptingDictionary.spaced(type) + " shape layer")
                let location = try app.location(in: plan.container, atFront: true)
                #expect(location["kpos"]?.enumCodeValue == "bgng".fourCharCode)
                #expect(location["kobj"]?.data == layers.descriptor.data)
            }
            for type in ["image", "text"] {
                let plan = try Pixelmator.layerCreation(type, in: owner)
                #expect(plan.container.descriptor === owner.descriptor)
            }
        }
        let rectangle = try Pixelmator.layerCreation("rectangle_shape_layer", in: document)
        let record = try app.record(["width": 800, "height": 120, "position": [100, 500]], kind: rectangle.kind)
        #expect(record["widD"]?.doubleValue == 800)
        #expect(record["Hgth"]?.doubleValue == 120)
        #expect(record["posn"]?.numberOfItems == 2)
    }

    @Test func documentCommands() throws {
        for name in ["detect face", "detect QR code", "auto levels contrast", "auto levels color",
                     "auto curves contrast", "auto curves color"] {
            let action = name.lowercased().replacingOccurrences(of: " ", with: "_")
            let command = try #require(Pixelmator.commands[action])
            #expect(command.name == name)
            #expect(!command.onLayer)
            if action.hasPrefix("auto_") {
                #expect(Pixelmator.documentResult(action, answer: NSNull()).isEmpty)
            }
        }
    }

    @Test func detectionRecords() throws {
        let bounds = [10, 20, 80, 40]
        for action in ["detect_face", "detect_qr_code"] {
            var record: JSON = ["pbnd": bounds, "ptsz": [80, 40], "posn": "opaque"]
            if action == "detect_qr_code" { record["mesS"] = "hello" }
            let result = Pixelmator.documentResult(action, answer: record)
            let found = try #require(result["found"] as? JSON)
            #expect(found["bounds"] as? [Int] == bounds)
            #expect(found["size"] as? [Int] == [80, 40])
            #expect(found["message"] as? String == record["mesS"] as? String)
            #expect(found["posn"] == nil)
        }
    }
}
