import AVFoundation
import BridgeCore
import Foundation

/// Plays a MIDI file through the General MIDI sounds that come with macOS and writes the result as audio, faster than
/// real time and without Logic Pro. Meant for drafts and simple music under a video.
enum MIDIAudio {
    static func render(_ midi: URL, to output: URL) throws -> JSON {
        let engine = AVAudioEngine()
        let synth = AVAudioUnitMIDIInstrument(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_MusicDevice, componentSubType: kAudioUnitSubType_DLSSynth, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2) else { throw BridgeError("No audio format available.") }
        engine.attach(synth)
        engine.connect(synth, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        let sequencer = AVAudioSequencer(audioEngine: engine)
        try sequencer.load(from: midi)
        for track in sequencer.tracks { track.destinationAudioUnit = synth }
        // One second at the end lets the last notes fade.
        let seconds = (sequencer.tracks.map(\.lengthInSeconds).max() ?? 0) + 1
        guard seconds <= 1800 else { throw BridgeError("The music is longer than 30 minutes.") }
        try engine.start()
        defer { engine.stop() }
        sequencer.prepareToPlay()
        try sequencer.start()

        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { throw BridgeError("Out of memory.") }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24,
                                       AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: output.pathExtension.lowercased() != "wav"]
        let file = try AVAudioFile(forWriting: output, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let total = AVAudioFramePosition(seconds * 48000)
        var peak: Float = 0
        while engine.manualRenderingSampleTime < total {
            let count = AVAudioFrameCount(min(4096, total - engine.manualRenderingSampleTime))
            guard try engine.renderOffline(count, to: buffer) == .success else { throw BridgeError("macOS stopped rendering the audio.") }
            try file.write(from: buffer)
            for channel in 0..<2 { for frame in 0..<Int(buffer.frameLength) { peak = max(peak, abs(buffer.floatChannelData![channel][frame])) } }
        }
        guard peak > 0 else { throw BridgeError("The result is silent. Check that the MIDI file has notes.") }
        return ["output": output.path, "seconds": (seconds * 100).rounded() / 100, "peak_db": (200 * log10(Double(peak))).rounded() / 10]
    }
}
