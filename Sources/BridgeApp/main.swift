import AppKit
import BridgeCore
import BridgeHost

let arguments = CommandLine.arguments
if let flag = arguments.firstIndex(of: "--write-icon"), flag + 1 < arguments.count {
    try CrankIcon.writeIconset(to: URL(fileURLWithPath: arguments[flag + 1]))
    exit(0)
}
if arguments.contains("--check-menu") { TestApp.checkMenu() }
if arguments.contains("--ask-for-test-app") { TestApp.ask() }
if arguments.contains("--serve-test-app") { TestApp.serve() }
#if DEBUG
if let flag = arguments.firstIndex(of: "--snapshots"), flag + 1 < arguments.count { Snapshots.run(into: URL(fileURLWithPath: arguments[flag + 1])) }
if let flag = arguments.firstIndex(of: "--activity-video"), flag + 2 < arguments.count {
    DemoVideo.run(calls: URL(fileURLWithPath: arguments[flag + 1]), to: URL(fileURLWithPath: arguments[flag + 2]), dark: arguments.contains("dark"))
}
#endif

UserDefaults.standard.register(defaults: [ControlBorder.setting: true, Updater.automatic: true])
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
