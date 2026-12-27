#if DEBUG
import AVFoundation
import AppKit
import BridgeCore
import BridgeHost
import SwiftUI

/// Films the real Activity window while recorded calls are played back faster than they happened:
///     BridgeApp --activity-video front/pictures/activity/calls.json activity.mov [dark]
/// The window draws itself, so nothing of the screen is seen and no agent has to run. calls.json holds tool names and times only.
enum DemoVideo {
    private struct Call: Decodable { let agent: String, tool: String, start: Double, seconds: Double, failed: Bool }
    /// Looks active although it is far off the screen.
    private final class FilmedWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    /// Toolbars turn gray while their app isn't active, and filming must not take the keyboard away from anyone.
    private final class FilmedApp: NSApplication { override var isActive: Bool { true } }

    private static let picture = CGSize(width: 1920, height: 1080), rate = 30, speed = 24.0, lead = 0.8, rest = 2.0

    static func run(calls file: URL, to output: URL, dark: Bool) -> Never {
        FilmedApp.shared.setActivationPolicy(.accessory)
        do { try film(file, output, dark) } catch { print("FAIL \(error)"); exit(1) }
        exit(0)
    }

    private static func film(_ file: URL, _ output: URL, _ dark: Bool) throws {
        let calls = try JSONDecoder().decode([Call].self, from: Data(contentsOf: file)).sorted { $0.start < $1.start }
        guard !FileManager.default.fileExists(atPath: output.path) else { throw BridgeError("\(output.path) already exists.") }
        let names = calls.reduce(into: [String]()) { if !$0.contains($1.agent) { $0.append($1.agent) } }
        let length = calls.map { $0.start + $0.seconds }.max() ?? 0

        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let model = AppDelegate(store: MemoryStore()).model
        let content = NSHostingController(rootView: ActivityView(model: model).environment(\.controlActiveState, .key).environment(\.appearsActive, true))
        content.sizingOptions = []
        let window = FilmedWindow(contentViewController: content)
        window.title = "Activity"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 860, height: 430))
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        window.setContentSize(NSSize(width: 860, height: 430))
        for name in [NSApplication.didBecomeActiveNotification] { NotificationCenter.default.post(name: name, object: NSApp) }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] { NotificationCenter.default.post(name: name, object: window) }

        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(picture.width), AVVideoHeightKey: Int(picture.height),
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(picture.width), kCVPixelBufferHeightKey as String: Int(picture.height)])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? BridgeError("The movie could not be started.") }
        writer.startSession(atSourceTime: .zero)

        let begin = Date(), frames = Int((lead + length / speed + rest) * Double(rate)), ids = calls.map { _ in UUID() }
        for frame in 0..<frames {
            try autoreleasepool {
                let seconds = Double(frame) / Double(rate), past = max(0, seconds - lead) * speed, now = begin.addingTimeInterval(past)
                // The strip follows the recorded time, the crank turns as it would for someone watching.
                model.clock = { _ in (now, begin.addingTimeInterval(seconds)) }
                model.agents = names.map { Agent(id: $0, client: Client(name: $0, program: nil, app: nil, usesOurTool: true, origin: $0), since: begin, control: []) }
                model.work = zip(calls, ids).filter { past > 0 && $0.0.start <= past }.map { call, id in
                    // At this speed a short call would flash for less than a frame.
                    let end = call.start + max(call.seconds, 0.12 * speed)
                    return Work(id: id, session: call.agent, agent: call.agent, tool: call.tool, started: begin.addingTimeInterval(call.start),
                                ended: end <= past ? begin.addingTimeInterval(call.start + call.seconds) : nil, failure: end <= past && call.failed ? "The agent tried again" : nil)
                }
                RunLoop.main.run(until: Date().addingTimeInterval(frame == 0 ? 1 : 0.012))
                window.displayIfNeeded()
                while !input.isReadyForMoreMediaData { usleep(2000) }
                var buffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { throw BridgeError("No memory for a frame.") }
                try draw(window, into: buffer, dark)
                adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(rate)))
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? BridgeError("The movie could not be finished.") }
        print("\(output.path), \(frames / rate) s, \(calls.count) calls, \(Int(speed)) times as fast")
    }

    private static func draw(_ window: NSWindow, into buffer: CVPixelBuffer, _ dark: Bool) throws {
        guard let view = window.contentView?.superview, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw BridgeError("The window could not be drawn.") }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        CVPixelBufferLockBaseAddress(buffer, []); defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let image = bitmap.cgImage, let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(picture.width), height: Int(picture.height), bitsPerComponent: 8,
                                                                 bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.itur_709)!,
                                                                 bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { throw BridgeError("A frame could not be drawn.") }
        context.interpolationQuality = .high
        // One flat colour, as on the website.
        context.setFillColor(dark ? CGColor(srgbRed: 0x2B / 255, green: 0x27 / 255, blue: 0x29 / 255, alpha: 1) : CGColor(srgbRed: 0xF1 / 255, green: 0xEF / 255, blue: 0xF0 / 255, alpha: 1))
        context.fill(CGRect(origin: .zero, size: picture))
        let factor = min(picture.width * 0.92 / view.bounds.width, picture.height * 0.9 / view.bounds.height)
        let box = CGRect(x: (picture.width - view.bounds.width * factor) / 2, y: (picture.height - view.bounds.height * factor) / 2, width: view.bounds.width * factor, height: view.bounds.height * factor)
        let edge = CGPath(roundedRect: box, cornerWidth: 26 * factor, cornerHeight: 26 * factor, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -14), blur: 44, color: CGColor(gray: 0, alpha: dark ? 0.5 : 0.22))
        context.addPath(edge); context.setFillColor(CGColor(gray: dark ? 0.16 : 1, alpha: 1)); context.fillPath()
        context.restoreGState()
        context.addPath(edge); context.clip()
        context.draw(image, in: box)
    }
}
#endif
