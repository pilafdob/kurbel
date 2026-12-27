import ApplicationServices
import BridgeCore

/// Whether macOS lets Kurbel operate one app. See docs/permissions.md: Kurbel asks for single apps only, never for all.
public enum Access {
    /// Before macOS 27.3 there is only one switch for all apps, which Kurbel does not ask for.
    public static var isOffered: Bool { if #available(macOS 27.3, *) { true } else { false } }

    /// Advisory: the app itself decides on every request. Access can change at any time, so do not keep the answer.
    public static func isAllowed(_ bundleID: String) -> Bool {
        guard #available(macOS 27.3, *) else { return false }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID] as CFDictionary)
    }

    /// True once the user has put Kurbel on macOS's list with at least one app. Only then does macOS answer `request` with a
    /// question. Before that it stays silent: its log says "notEntitled", as the first question is kept for assistive technology.
    public static var isListed: Bool { isOffered && AXIsProcessTrusted() }

    /// Makes macOS ask the user about this one app. Only for the menu bar app, right after a person clicked; no tool may call it.
    public static func request(_ bundleID: String) {
        guard #available(macOS 27.3, *) else { return }
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID, kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    static func missing(_ app: App) -> BridgeError {
        guard isOffered else { return BridgeError("Operating app windows needs macOS 27.3 or later. Use the tools named after the app instead.") }
        return BridgeError("macOS does not let Kurbel control \(app.name) right now. If macOS is asking the user about it on the screen, wait for the answer and try once more. Otherwise it is up to the user, who can set it up in Kurbel's Settings > Apps, and choose Always instead of Ask First in System Settings to be asked less. Carry on with the tools named after the app, and do not work around it.")
    }
}
