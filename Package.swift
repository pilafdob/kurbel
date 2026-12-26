// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "creator-bridge",
    platforms: [.macOS(.v15)],
    targets: [
        // MCP server, transport, and the video tools (Final Cut Pro, Motion, Compressor).
        .target(name: "BridgeCore"),
        // Background tools for the other apps (Pixelmator Pro, Logic Pro, Keynote and so on).
        .target(name: "StudioKit", dependencies: ["BridgeCore"]),
        // Shared screen control: seeing and operating app windows, for several agents at once.
        .target(name: "ControlKit", dependencies: ["BridgeCore"]),
        // The menu bar app. It holds the macOS permissions and hosts every connected agent.
        .executableTarget(name: "BridgeApp", dependencies: ["BridgeCore", "BridgeHost", "StudioKit", "ControlKit"]),
        // The app without its windows: connections, the screen control gate, and who is asking.
        .target(name: "BridgeHost", dependencies: ["BridgeCore", "ControlKit"]),
        // What Claude starts. Forwards to the app.
        .executableTarget(name: "creator-bridge", dependencies: ["BridgeCore"]),
        // A small app for testing screen control: it logs every event it receives.
        .executableTarget(name: "ControlFixture", dependencies: ["BridgeCore", "FixtureLink"]),
        // Development only: runs the real engine against that test app, which acts on itself. Never part of the app.
        .executableTarget(name: "ControlTestHost", dependencies: ["BridgeCore", "ControlKit", "FixtureLink"]),
        .target(name: "FixtureLink", dependencies: ["BridgeCore"]),
        .testTarget(name: "BridgeCoreTests", dependencies: ["BridgeCore"]),
        .testTarget(name: "StudioKitTests", dependencies: ["StudioKit"]),
        .testTarget(name: "ControlKitTests", dependencies: ["ControlKit"]),
        .testTarget(name: "BridgeAppTests", dependencies: ["BridgeCore", "BridgeHost", "StudioKit"]),
    ],
    swiftLanguageModes: [.v5]
)
