import AppKit
import BridgeCore
import ScreenCaptureKit

struct App { let pid: pid_t, bundleID: String, name: String }

/// A window as the window server knows it. Positions are screen points from the top left of the main display.
struct Window {
    let id: CGWindowID, pid: pid_t, title: String, frame: CGRect
    var layer = 0, onScreen = true
}

/// What the engine needs to see. Tests use a simulated one.
protocol Screen {
    func apps() -> [App]
    /// Front to back.
    func windows() -> [Window]
    /// `area` is in window points.
    func capture(_ window: Window, scale: CGFloat, area: CGRect?) throws -> CGImage
    /// Nil when the window cannot be captured. The engine then says that it could not check.
    func picture(_ window: Window) -> Picture?
}

/// Reads the window list and takes pictures. Needs only the Screen Recording permission, and works for windows behind others.
final class MacScreen: Screen {
    /// A few captures at a time; more only slow each other down.
    private let captures = DispatchSemaphore(value: 3)
    private let lock = NSLock()
    private var known: [CGWindowID: SCWindow] = [:]

    func apps() -> [App] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.map { App(pid: app.processIdentifier, bundleID: $0, name: app.localizedName ?? $0) }
        }
    }

    func windows() -> [Window] {
        (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return Window(id: id, pid: pid, title: info[kCGWindowName as String] as? String ?? "", frame: frame,
                          layer: info[kCGWindowLayer as String] as? Int ?? 0, onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
    }

    private func shareable(_ id: CGWindowID) throws -> SCWindow {
        if let window = lock.withLock({ known[id] }) { return window }
        let content = try waitFor { try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) }
        return try lock.withLock {
            known = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
            guard let window = known[id] else { throw BridgeError("Window \(id) cannot be captured. It may have closed; call screen_apps.") }
            return window
        }
    }

    func capture(_ window: Window, scale: CGFloat, area: CGRect?) throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else {
            throw BridgeError("Kurbel has no Screen Recording permission, so there are no pictures of windows. That permission is optional: work with the element list and refs. The user can allow it in Kurbel's Settings > Apps.")
        }
        captures.wait(); defer { captures.signal() }
        let filter = SCContentFilter(desktopIndependentWindow: try shareable(window.id))
        // A part is cut out afterwards: macOS counts sourceRect from the top of the screen, not of the window.
        let settings = SCStreamConfiguration(), scale = area == nil ? scale : min(scale, 6000 / max(window.frame.width, window.frame.height))
        settings.width = max(1, Int((window.frame.width * scale).rounded())); settings.height = max(1, Int((window.frame.height * scale).rounded()))
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        do {
            let whole = try waitFor { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) }
            guard let area else { return whole }
            guard let part = whole.cropping(to: CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)) else { throw BridgeError("the part is empty") }
            return part
        } catch {
            _ = lock.withLock { known.removeValue(forKey: window.id) }
            throw BridgeError("Could not capture window \(window.id): \(error)")
        }
    }

    func picture(_ window: Window) -> Picture? { (try? capture(window, scale: 1 / Picture.cell, area: nil)).flatMap(Picture.init) }
}

func jpeg(_ image: CGImage) throws -> Data {
    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.75]) else {
        throw BridgeError("Could not encode the picture.")
    }
    return data
}

/// Tools run on their own threads and block, while ScreenCaptureKit is async.
func waitFor<T>(seconds: Double = 10, _ work: @escaping () async throws -> T) throws -> T {
    let done = DispatchSemaphore(value: 0)
    var result: Result<T, Error>?
    Task.detached {
        do { result = .success(try await work()) } catch { result = .failure(error) }
        done.signal()
    }
    guard done.wait(timeout: .now() + seconds) == .success, let result else { throw BridgeError("The system did not answer in \(Int(seconds)) s.") }
    return try result.get()
}
