import AppKit
import Foundation

/// Finds the Creator Studio apps by bundle ID, so renamed or one-time-purchase copies also work.
public enum CreatorApp: String, CaseIterable {
    case finalCut = "com.apple.FinalCutApp"
    case motion = "com.apple.motionappApp"
    case compressor = "com.apple.CompressorApp"
    case logic = "com.apple.mobilelogic"
    case pixelmator = "com.apple.pixelmator"
    case keynote = "com.apple.Keynote"
    case pages = "com.apple.Pages"
    case numbers = "com.apple.Numbers"
    case blender = "org.blenderfoundation.blender"
    case affinity = "com.canva.affinity"

    /// Bundle IDs used by the versions sold outside the Creator Studio subscription.
    private var alternateIDs: [String] {
        switch self {
        case .finalCut: ["com.apple.FinalCut"]
        case .motion: ["com.apple.motionapp"]
        case .compressor: ["com.apple.Compressor"]
        case .logic: ["com.apple.logic10"]
        case .pixelmator: ["com.pixelmatorteam.pixelmator.x"]
        case .keynote: ["com.apple.iWork.Keynote"]
        case .pages: ["com.apple.iWork.Pages"]
        case .numbers: ["com.apple.iWork.Numbers"]
        case .blender: []
        case .affinity: [
            "com.seriflabs.affinityphoto",
            "com.seriflabs.affinitydesigner",
            "com.seriflabs.affinitypublisher",
        ]
        }
    }

    public var url: URL? {
        ([rawValue] + alternateIDs).lazy
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    public func require() throws -> URL {
        guard let url else { throw BridgeError("\(self) is not installed on this Mac.") }
        return url
    }

    public var version: String? {
        url.flatMap { Bundle(url: $0)?.infoDictionary?["CFBundleShortVersionString"] as? String }
    }

    /// Asks the kernel each time. NSWorkspace's list goes stale in a server that has no run loop, and this check
    /// protects open libraries.
    public var isRunning: Bool {
        guard let executable = url.flatMap({ Bundle(url: $0)?.executableURL?.resolvingSymlinksInPath().path }) else { return false }
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return pids.prefix(max(0, count)).contains { pid in
            proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == executable
        }
    }
}
