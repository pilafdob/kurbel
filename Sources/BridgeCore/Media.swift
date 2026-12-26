import AVFoundation
import CoreGraphics
import Foundation
import ImageIO

/// Frame rates FCPXML can express exactly. Times are whole frames, written as rational seconds.
public struct FrameRate: Equatable {
    public let numerator: Int, denominator: Int, label: String

    public static let all: [(Double, FrameRate)] = [
        (23.976, .init(numerator: 1001, denominator: 24000, label: "2398")), (24, .init(numerator: 100, denominator: 2400, label: "24")),
        (25, .init(numerator: 100, denominator: 2500, label: "25")), (29.97, .init(numerator: 1001, denominator: 30000, label: "2997")),
        (30, .init(numerator: 100, denominator: 3000, label: "30")), (50, .init(numerator: 100, denominator: 5000, label: "50")),
        (59.94, .init(numerator: 1001, denominator: 60000, label: "5994")), (60, .init(numerator: 100, denominator: 6000, label: "60")),
    ]

    public static func nearest(to fps: Double, tolerance: Double = 0.02) -> FrameRate? {
        all.min { abs($0.0 - fps) < abs($1.0 - fps) }.flatMap { abs($0.0 - fps) <= tolerance ? $0.1 : nil }
    }
    public func frames(_ seconds: Double) -> Int { Int((seconds * Double(denominator) / Double(numerator)).rounded()) }
    public func time(_ frames: Int) -> String { frames == 0 ? "0s" : "\(frames * numerator)/\(denominator)s" }
    public func seconds(_ frames: Int) -> Double { Double(frames * numerator) / Double(denominator) }
}

public struct MediaInfo {
    public var duration = 0.0, width = 0, height = 0, fps = 0.0, audioChannels = 0, audioRate = 0
    /// First timecode of the media in seconds. FCPXML clip positions count from here, not from zero.
    public var startTimecode = 0.0
    public var isStill = false
    public var hasVideo: Bool { width > 0 }
    public var hasAudio: Bool { audioChannels > 0 }

    public var json: JSON {
        var out: JSON = ["duration": duration, "is_still": isStill]
        if hasVideo { out["width"] = width; out["height"] = height }
        if fps > 0 { out["fps"] = (fps * 1000).rounded() / 1000; out["start_timecode_seconds"] = startTimecode }
        if hasAudio { out["audio_channels"] = audioChannels; out["audio_rate"] = audioRate }
        return out
    }

    public static func probe(_ url: URL) throws -> MediaInfo {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? JSON,
           let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
           let height = properties[kCGImagePropertyPixelHeight as String] as? Int {
            var info = MediaInfo(); info.width = width; info.height = height; info.isStill = true
            return info
        }
        return try waitFor { try await probeMovie(url) }
    }

    private static func probeMovie(_ url: URL) async throws -> MediaInfo {
        let asset = AVURLAsset(url: url)
        var info = MediaInfo()
        info.duration = try await asset.load(.duration).seconds
        if let video = try await asset.loadTracks(withMediaType: .video).first {
            let (size, transform, rate) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate)
            let shown = CGRect(origin: .zero, size: size).applying(transform)
            info.width = Int(shown.width.rounded()); info.height = Int(shown.height.rounded()); info.fps = Double(rate)
        }
        if let audio = try await asset.loadTracks(withMediaType: .audio).first,
           let format = try await audio.load(.formatDescriptions).first,
           let basic = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
            info.audioChannels = Int(basic.mChannelsPerFrame); info.audioRate = Int(basic.mSampleRate)
        }
        if let track = try await asset.loadTracks(withMediaType: .timecode).first {
            info.startTimecode = (try? await startTimecode(of: track, in: asset)) ?? 0
        }
        guard info.duration.isFinite, info.duration > 0, info.hasVideo || info.hasAudio else {
            throw BridgeError("\(url.path) has no playable video or audio.")
        }
        return info
    }

    private static func startTimecode(of track: AVAssetTrack, in asset: AVAsset) async throws -> Double {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        reader.startReading()
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample), let format = CMSampleBufferGetFormatDescription(sample) else { continue }
            var frame: UInt32 = 0
            guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: 4, destination: &frame) == noErr else { continue }
            return Double(UInt32(bigEndian: frame)) * CMTimeCodeFormatDescriptionGetFrameDuration(format).seconds
        }
        return 0
    }
}

private final class ResultBox<T> { var result: Result<T, Error>? }

/// Bridges one async call into the synchronous tool handlers, which run on their own threads.
func waitFor<T>(_ body: @escaping () async throws -> T) throws -> T {
    let box = ResultBox<T>(), done = DispatchSemaphore(value: 0)
    Task.detached {
        do { box.result = .success(try await body()) } catch { box.result = .failure(error) }
        done.signal()
    }
    done.wait()
    return try box.result!.get()
}
