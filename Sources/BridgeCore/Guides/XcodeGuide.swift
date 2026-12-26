extension AppGuides {
    static let xcode = AppGuide(
        id: "xcode",
        uri: "kurbel://guides/xcode",
        app: nil,
        title: "Xcode",
        aliases: ["com.apple.dt.xcode", "xcode 27", "xcodebuild", "simctl", "xcrun", "swiftpm", "instruments", "swift testing", "mcpbridge"],
        summary: "Xcode 27.x IDE, xcodebuild & simctl CLI, SwiftPM, Swift Testing, Instruments profiling, native xcrun mcpbridge MCP server, and macOS developer workflows.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Features",
                body: #"""
                Installed on this Mac: **Xcode 27.3 (`Build 27C47`)** at `/Applications/Xcode.app` (Swift 6.4.4, macOS 27.4).

                Core Xcode concepts:
                - **Workspaces (`.xcworkspace`) & Projects (`.xcodeproj`)**: containers organizing source files, targets, resources, and build settings.
                - **Targets & Schemes**: a target builds one product (app, helper CLI, framework, or test bundle); a scheme selects which targets run for Build, Run, Test, Profile, Analyze, and Archive, along with configuration (`Debug`/`Release`), arguments, and environment variables.
                - **Swift Package Manager (SwiftPM)**: declarative `Package.swift` manifests with pinned dependency resolution in `Package.resolved`.
                - **Swift Testing** (alongside XCTest): macro-based testing (`@Test`, `#expect`, `#require`, parameterized tests, parallel execution) integrated into Xcode's Test Navigator and `xcodebuild`.
                - **Instruments**: profiling suite (`Time Profiler`, `Leaks`, `Allocations`, `SwiftUI` / `Animation Hitches`).
                - **Xcode 26/27 Coding Intelligence & MCP**: built-in coding assistant and agents pane, plus native Model Context Protocol support via **`xcrun mcpbridge`** so external agents can read project structure, run builds/tests, query asset catalogs, and interact with simulators.
                """#
            ),
            .init(
                id: "tools",
                title: "Xcode CLI Tools & Native MCP Bridge",
                body: #"""
                Kurbel does not wrap Xcode as a `CreatorApp` target. Use Xcode's own official command-line tools and built-in MCP server directly:

                - **`xcrun mcpbridge`** — Xcode's native MCP server bridging external AI agents into an open Xcode workspace (project structure, builds, tests, asset catalogs, simulator interaction).
                - **`xcodebuild`** — headless build, test (`xcodebuild test -project App.xcodeproj -scheme App -destination ...`), `test-without-building`, and `archive`.
                - **`xcrun simctl`** — manage simulator runtimes and devices (`list runtimes`, `boot <UUID>`, `install booted <App.app>`, `launch booted <bundle-id>`).
                - **`swift build` / `swift test` / `swift package resolve|update`** — SwiftPM CLI (use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if `xcode-select -p` still points to `/Library/Developer/CommandLineTools`).
                - **`codesign` & `security find-identity -v -p codesigning`** — sign macOS bundles (`scripts/app.sh` signs `Kurbel.app` with the same Apple Development certificate each rebuild so macOS retains TCC permissions).
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### 1. SwiftPM Build & Swift Testing (Kurbel's Loop)
                1. Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` (or `--filter <SuiteOrTest>` for targeted runs).
                2. For full live-app validation on Kurbel: quit Compressor, then run `scripts/check.sh`.

                ### 2. Xcode Project & Simulator CI
                1. Inspect available runtimes/devices with `xcrun simctl list runtimes` and `xcrun simctl list devices available`.
                2. Run tests via `xcodebuild test -project MyApp.xcodeproj -scheme MyApp -destination "platform=iOS Simulator,name=iPhone 17 Pro"`.
                3. Reuse compiled products with `xcodebuild test-without-building` when iterating on test runs.

                ### 3. Build, Sign & Install the macOS Menu Bar App
                1. Use `scripts/app.sh` (runs `swift build -c release` for `BridgeApp` and `creator-bridge`, copies `App/Info.plist`, signs helper + `.app` with `--options runtime` and `App/App.entitlements`, verifies with `codesign --verify --strict --deep`, and installs to `~/Applications`).

                ### 4. Performance & Memory Profiling
                - Open **Product > Profile** in Xcode and select **Time Profiler** (CPU hotspots), **Leaks** / **Allocations** (memory growth/retain cycles), or **SwiftUI / Animation Hitches** (dropped frames).

                ### 5. Connect Xcode's Native MCP Server
                - Register `xcrun mcpbridge` in your MCP client when actively working inside an open Xcode workspace or project.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Xcode keyboard shortcuts:
                - `Cmd+B` — Build active scheme
                - `Cmd+R` — Build and Run
                - `Cmd+U` — Run Tests
                - `Cmd+.` — Stop running build, app, or test
                - `Shift+Cmd+K` (`Option+Shift+Cmd+K` for prompt) — Clean Build Folder
                - `Cmd+Shift+O` — Open Quickly
                - `Cmd+Shift+F` — Find in Workspace
                - `Cmd+Shift+Y` — Show/Hide Debug Area
                - `Cmd+0` — Toggle Navigator / Coding Assistant panel
                - `Cmd+<` or `Option+Cmd+R` — Edit Scheme / Run options

                Key menu paths:
                - **Product > Archive** — prepare app bundle for distribution
                - **Product > Profile** — launch Instruments
                - **Xcode > Settings > Key Bindings** — inspect or customize shortcuts
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Check `xcode-select -p`**: even when `/Applications/Xcode.app` is installed, the default developer directory may still be `/Library/Developer/CommandLineTools` (which lacks `xcodebuild` and Xcode's full SDK/linker paths). Pass `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` per command when needed.
                - **Avoid concurrent SwiftPM builds on one scratch path**: running two `swift build`/`swift test` commands on the same `--scratch-path` causes SwiftPM lock waits.
                - **Sandboxed environments**: inside strict sandboxes, SwiftPM may require `--disable-sandbox`, a writable `CLANG_MODULE_CACHE_PATH`, and a writable `--scratch-path`; CoreMIDI, local Unix sockets, and live app tests need to run outside the sandbox.
                - **Commit `Package.resolved`**: keeps dependency versions reproducible across machines and CI.
                - **Preserve code-signing identity**: always rebuild/sign `Kurbel.app` with the same Apple Development certificate (`scripts/app.sh`) so macOS does not revoke TCC Automation or Accessibility permissions.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Developer Documentation References",
                body: #"""
                - Xcode Documentation: https://developer.apple.com/documentation/xcode
                - Swift Testing Documentation: https://developer.apple.com/documentation/testing
                - Xcode Overview: https://developer.apple.com/xcode/
                """#
            ),
        ]
    )
}
