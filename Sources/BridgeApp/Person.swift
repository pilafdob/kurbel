import AppKit
import LocalAuthentication

/// Makes sure a person is behind a click that gives agents more freedom. Software can press buttons too: other
/// computer use tools, or an agent with a script.
enum Person {
    private static var used: TimeInterval = 0

    /// Runs `action` right away when this very click or key press came from a mouse, trackpad or keyboard. Otherwise, as with
    /// VoiceOver, Voice Control or screen sharing, macOS first asks for Touch ID or the password.
    static func confirm(_ purpose: String, then action: @escaping () -> Void) {
        if isPhysical(NSApp.currentEvent) { return action() }
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: purpose) { allowed, _ in
            DispatchQueue.main.async { if allowed { action() } }
        }
    }

    private static func isPhysical(_ event: NSEvent?) -> Bool {
        guard let event, [.leftMouseUp, .leftMouseDown, .keyDown].contains(event.type), let source = event.cgEvent,
              ProcessInfo.processInfo.systemUptime - event.timestamp < 0.5, event.timestamp != used,
              // Events made by software carry its process id, and don't come from the hardware's event source.
              source.getIntegerValueField(.eventSourceUnixProcessID) == 0,
              source.getIntegerValueField(.eventSourceStateID) == Int64(CGEventSourceStateID.hidSystemState.rawValue) else { return false }
        used = event.timestamp
        return true
    }
}
