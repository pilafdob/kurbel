import Foundation
import Testing
@testable import BridgeCore

/// Uses the copy of Final Cut Pro on this Mac, because its format isn't documented and may change with any update.
@Test(.enabled(if: CreatorApp.finalCut.url != nil)) func theDestinationNamesKurbelAsReceiver() throws {
    let defaults = try CreatorApp.finalCut.require().appendingPathComponent("Contents/Resources/DefaultDestinations.plist")
    let data = try ShareDestination.archive(from: try Data(contentsOf: defaults), receiver: "/Users/you/A & B/Kurbel.app")
    let text = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? JSON)
    let strings = (text["$objects"] as? [Any])?.compactMap { $0 as? String } ?? []
    #expect(strings.contains(ShareDestination.name) && strings.contains { $0.contains("appName=\"/Users/you/A &amp; B/Kurbel.app\"") })
    #expect(!strings.contains("FFMaster File") || strings.contains(ShareDestination.name))
}

@Test func anUnknownFormatIsRefused() throws {
    let other = try PropertyListSerialization.data(fromPropertyList: ["something": "else"], format: .binary, options: 0)
    #expect(throws: BridgeError.self) { try ShareDestination.archive(from: other, receiver: "/x") }
}
