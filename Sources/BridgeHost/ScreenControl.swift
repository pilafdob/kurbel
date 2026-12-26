import BridgeCore
import ControlKit

/// The only place that touches ControlKit, so the gate can be tested without it.
public struct ScreenControl {
    /// Tools for an agent with approved apps.
    public var tools: () -> [Tool]
    /// Turn-taking for agents that use their own computer use. Everyone gets these.
    public var coordination: () -> [Tool]
    /// Called when an agent's approval ends.
    public var release: (_ session: String) -> Void
    /// Called when an agent disconnects.
    public var end: (_ session: String) -> Void

    public var stop: () -> Void = {}
    public var resume: () -> Void = {}

    public init(tools: @escaping () -> [Tool], coordination: @escaping () -> [Tool] = { [] }, release: @escaping (String) -> Void = { _ in }, end: @escaping (String) -> Void = { _ in }) {
        self.tools = tools; self.coordination = coordination; self.release = release; self.end = end
    }

    /// ControlKit asks the gate again before every action.
    public static func live(_ gate: Gate) -> ScreenControl {
        ControlTools.isAllowed = { CreatorApp.named($0) != nil }
        ControlTools.isAllowedForSession = { [weak gate] in gate?.isAllowed(session: $0, bundleID: $1) ?? false }
        var control = ScreenControl(tools: { ControlTools.all }, coordination: { ControlTools.coordination }, release: ControlTools.end, end: ControlTools.end)
        control.stop = ControlTools.stopAll
        control.resume = ControlTools.resume
        return control
    }
}
