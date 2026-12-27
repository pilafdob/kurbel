import AVFoundation
import Foundation

/// Loudness as ITU-R BS.1770 defines it, which platforms and broadcasters use: weighted for the ear, measured in blocks of
/// 400 ms, with silence and quiet passages left out.
enum Loudness {
    struct Result {
        let integrated: Double?, peak: Double
        /// Stretches of at least 0.3 s that are far quieter than the loud parts, in seconds of the file.
        let quiet: [(from: Double, to: Double)], limit: Double
    }

    private struct Filter {
        let b: (Double, Double, Double), a: (Double, Double)
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        mutating func next(_ x: Double) -> Double {
            let y = b.0 * x + b.1 * x1 + b.2 * x2 - a.0 * y1 - a.1 * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
        /// The two stages of the K curve, for 48 kHz. Everything is read at that rate.
        static let shelf = Filter(b: (1.53512485958697, -2.69169618940638, 1.19839281085285), a: (-1.69065929318241, 0.73248077421585))
        static let highPass = Filter(b: (1, -2, 1), a: (-1.99004745483398, 0.99007225036621))
    }

    static func measure(_ url: URL, from: Double = 0, to: Double? = nil) throws -> Result {
        let asset = AVURLAsset(url: url)
        let tracks = try waitFor { try await asset.loadTracks(withMediaType: .audio) }
        guard !tracks.isEmpty else { throw BridgeError("\(url.lastPathComponent) has no sound to measure.") }
        let reader = try AVAssetReader(asset: asset)
        if let to { guard to > from else { throw BridgeError("'to' must be later than 'from'.") } }
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, from), preferredTimescale: 48_000), end: to.map { CMTime(seconds: $0, preferredTimescale: 48_000) } ?? .positiveInfinity)
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ])
        reader.add(output)
        guard reader.startReading() else { throw BridgeError("The sound of \(url.lastPathComponent) could not be read: \(reader.error?.localizedDescription ?? "unknown error").") }
        var filters = [[Filter.shelf, .highPass], [Filter.shelf, .highPass]], peak: Float = 0
        // Energy in steps of 100 ms; four of them make one block, so blocks overlap by three quarters.
        var steps: [Double] = [], sum = 0.0, count = 0
        // Plain energy in steps of 20 ms, to find silences.
        var short: [Double] = [], energy = 0.0, shortCount = 0
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            var samples = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 4, destination: &samples)
            for index in stride(from: 0, to: samples.count - 1, by: 2) {
                for channel in 0...1 {
                    let sample = samples[index + channel]
                    peak = max(peak, abs(sample))
                    let first = filters[channel][0].next(Double(sample)), weighted = filters[channel][1].next(first)
                    sum += weighted * weighted
                    energy += Double(sample * sample)
                }
                count += 1; shortCount += 1
                if shortCount == 960 { short.append(energy / 1920); energy = 0; shortCount = 0 }
                if count == 4800 { steps.append(sum / 4800); sum = 0; count = 0 }
            }
        }
        guard reader.status == .completed else { throw BridgeError("The sound of \(url.lastPathComponent) could not be read to its end.") }
        // Mono was read as two equal channels, but counts as one.
        let mono = (try? MediaInfo.probe(url).audioChannels) == 1
        let (quiet, limit) = silences(short, from: max(0, from))
        return Result(integrated: integrated(mono ? steps.map { $0 / 2 } : steps), peak: 20 * log10(Double(max(peak, 1e-7))), quiet: quiet, limit: limit)
    }

    /// Quiet is 30 dB below the loudest twentieth, so room noise and soft recordings don't need a setting.
    private static func silences(_ steps: [Double], from start: Double) -> ([(from: Double, to: Double)], Double) {
        guard !steps.isEmpty else { return ([], -60) }
        let loud = steps.sorted()[min(steps.count - 1, steps.count * 19 / 20)], limit = max(-60, min(-35, 10 * log10(max(loud, 1e-12)) - 30))
        var found: [(Double, Double)] = [], began: Int?
        for index in 0...steps.count {
            let quiet = index < steps.count && 10 * log10(max(steps[index], 1e-12)) < limit
            if quiet, began == nil { began = index }
            if !quiet, let first = began {
                if index - first >= 15 { found.append((start + Double(first) * 0.02, start + Double(index) * 0.02)) }
                began = nil
            }
        }
        return (found, limit)
    }

    private static func integrated(_ steps: [Double]) -> Double? {
        guard steps.count >= 4 else { return nil }
        func level(_ energy: Double) -> Double { -0.691 + 10 * log10(max(energy, 1e-12)) }
        func mean(_ blocks: [Double]) -> Double { blocks.reduce(0, +) / Double(blocks.count) }
        let blocks = (0...(steps.count - 4)).map { mean(Array(steps[$0..<$0 + 4])) }.filter { level($0) > -70 }
        guard !blocks.isEmpty else { return nil }
        let gate = level(mean(blocks)) - 10, loud = blocks.filter { level($0) > gate }
        return loud.isEmpty ? nil : level(mean(loud))
    }
}
