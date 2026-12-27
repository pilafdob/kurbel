import AppKit
import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Renders through Compressor's command line, without opening a window.
public enum Compressor {
    static func tool() throws -> String { try CreatorApp.compressor.require().appendingPathComponent("Contents/MacOS/Compressor").path }

    /// Compressor is sandboxed: it reads everywhere but only writes to Movies and Desktop.
    static func checkOutput(_ url: URL) throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let allowed = ["Movies", "Desktop"].map { home.appendingPathComponent($0).path + "/" }
        guard allowed.contains(where: url.path.hasPrefix) else {
            throw BridgeError("Compressor can only write inside ~/Movies or ~/Desktop, not \(url.path).")
        }
    }

    /// Starts a render and returns at once.
    ///
    /// Compressor's command line has traps, found by testing version 6.0:
    /// - A background helper runs the jobs. Every few seconds it checks whether an app with Compressor's bundle ID
    ///   is running, and quits when two checks find none, abandoning its jobs. `hold` keeps one running.
    /// - A job that lives through two helper restarts is marked "Failed: 2x job controller down". Polling with
    ///   Apple's own `-monitor` option provokes restarts, so progress is read from the output file instead.
    /// - Jobs are refused while the Compressor app itself is open.
    public static func submit(source given: URL, preset: String, output: URL, from: Int?, to: Int?) throws {
        try checkOutput(output)
        let source = try MotionDocument.file(given)
        guard !["fcpxml", "fcpxmld", "fcpbundle"].contains(source.pathExtension) else {
            throw BridgeError("Compressor's command line cannot render Final Cut Pro timelines. Use fcp_share, which appears after screen_control_start for Final Cut Pro.")
        }
        guard !["moti", "moef", "motr"].contains(source.pathExtension) else {
            throw BridgeError("Only Motion projects render. Save this template under a .motn name with motion_edit, then render that.")
        }
        // Compressor wants a file URL but does not decode it, and reads ? as the start of options.
        guard !source.path.contains(where: { "?#%".contains($0) }) else {
            throw BridgeError("Compressor cannot read paths containing ?, # or %. Copy the source to a plainer name first.")
        }
        let setting = try RenderSetting.find(preset, for: source)
        guard output.pathExtension.lowercased() == setting.fileExtension else {
            throw BridgeError("This preset writes .\(setting.fileExtension) files, so end the output with .\(setting.fileExtension).")
        }
        var arguments = ["-batchname", output.deletingPathExtension().lastPathComponent, "-jobpath", "file://" + source.path]
        if let from { arguments += ["-in", timecode(from)] }
        if let to { arguments += ["-out", timecode(to)] }
        arguments += ["-settingpath", setting.file.path, "-locationpath", output.path, "-outputformat", "json"]

        try withActiveRender { active in
            if let active, ["Rendering", "Queued"].contains(status(active).state) {
                throw BridgeError("Another render is still running: \(active.path). Rendering two at once makes Compressor fail, so wait for it with render_status first.")
            }
            let holder = try startHolder(for: output)
            // Submitting takes 2 to 4 seconds. It hangs when it meets the helper just as that quits after an earlier job.
            // Try again then, but only if no job was made, so nothing is rendered twice.
            var result = try Command.run(try tool(), arguments, timeout: 20)
            if result.timedOut, status(output).state == "Not found" {
                Log.write("render: submitting hung, trying again")
                Thread.sleep(forTimeInterval: 2)
                result = try Command.run(try tool(), arguments, timeout: 25)
            }
            if result.timedOut, status(output).state == "Not found" {
                holder.terminate()
                throw BridgeError("Compressor didn't answer, and nothing was rendered. Try again in a minute. If it keeps happening, ask the user to open Compressor once and quit it.")
            }
            // The job exists although the answer never came: carry on as usual.
            if result.timedOut { return output }
            if result.status != 0 { holder.terminate() }
            guard !result.stderr.contains("Application and Command line at the same time") else {
                throw BridgeError("The Compressor app is open, and it refuses background renders while it is. Ask the user to quit Compressor, then try again.")
            }
            guard result.status == 0, result.stdout.contains("jobID") else {
                throw BridgeError("Compressor did not accept the job: \((result.stdout + result.usefulStderr).suffix(800))")
            }
            return output
        }
    }

    /// The command line tool that `hold` runs in. The menu bar app points this at its embedded copy.
    public static var holderExecutable = Bundle.main.executableURL

    /// Runs `hold` in a process of its own, so a render survives this server being closed. Returns once it is ready.
    private static func startHolder(for output: URL) throws -> Process {
        let process = Process(), ready = Pipe()
        process.executableURL = holderExecutable
        process.arguments = ["hold", output.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = ready
        process.standardError = FileHandle.nullDevice
        try process.run()
        // An empty read means that it exited without getting ready.
        guard !ready.fileHandleForReading.availableData.isEmpty else {
            throw BridgeError("Could not keep Compressor awake for this render. Ask the user to open Compressor once, quit it, and try again.")
        }
        return process
    }

    /// Keeps Compressor's helper, and the Mac, awake until the render is done.
    ///
    /// Compressor's own command line tool counts as a running Compressor, but only once macOS has registered it as an
    /// app. It is paused right after that, so it stays around without doing anything.
    public static func hold(_ output: URL) throws {
        let activity = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Rendering \(output.lastPathComponent)")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        // Asking about a job that does not exist sometimes ends before it can be paused, so allow a few attempts.
        var anchor: Process?
        for _ in 0..<5 where anchor == nil { anchor = try startAnchor() }
        guard let pid = anchor?.processIdentifier else { return Log.write("hold: Compressor never registered") }
        // Release the anchor when asked to stop: a paused process would otherwise stay behind.
        signal(SIGTERM, SIG_IGN)
        let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        stop.setEventHandler { kill(pid, SIGKILL); exit(0) }
        stop.resume()
        defer { kill(pid, SIGKILL) }
        try FileHandle.standardOutput.write(contentsOf: Data("ready\n".utf8))

        let started = Date()
        while true {
            Thread.sleep(forTimeInterval: 1)
            switch status(output).state {
            case "Successful":
                // Agents often render several versions in a row. Staying a little longer spares the helper a restart.
                return Thread.sleep(forTimeInterval: 12)
            case "Stalled": return
            case "Not found" where Date().timeIntervalSince(started) > 120: return
            default: continue
            }
        }
    }

    private static func startAnchor() throws -> Process? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try tool())
        process.arguments = ["-monitor", "-jobid", UUID().uuidString]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let pid = process.processIdentifier, deadline = Date().addingTimeInterval(20)
        while process.isRunning, Date() < deadline {
            if NSRunningApplication(processIdentifier: pid)?.bundleIdentifier != nil {
                kill(pid, SIGSTOP)
                usleep(50_000)
                if process.isRunning, NSRunningApplication(processIdentifier: pid) != nil { return process }
            }
            usleep(10_000)
        }
        kill(pid, SIGKILL)
        return nil
    }

    private static func timecode(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d:00", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    /// Remembers the running render in a locked file, so separate server processes also take turns.
    private static func withActiveRender(_ body: (URL?) throws -> URL) throws {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/Kurbel")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.appendingPathComponent("active-render").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw BridgeError("Could not open the render queue file in \(folder.path).") }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard flock(descriptor, LOCK_EX) == 0 else { throw BridgeError("Could not lock the render queue file.") }
        let known = String(decoding: try file.readToEnd() ?? Data(), as: UTF8.self)
        let next = try body(known.isEmpty ? nil : URL(fileURLWithPath: known))
        try file.truncate(atOffset: 0)
        try file.write(contentsOf: Data(next.path.utf8))
    }

    /// Compressor creates an empty file at once, writes to "<name>.sb-…" files beside it, and swaps the result in.
    public static func status(_ output: URL) -> (state: String, bytesWritten: Int) {
        let folder = output.deletingLastPathComponent(), prefix = output.lastPathComponent + ".sb-"
        func attributes(_ url: URL) -> (size: Int, changed: Date)? {
            guard let found = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
            return ((found[.size] as? Int) ?? 0, (found[.modificationDate] as? Date) ?? .distantPast)
        }
        let working = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(prefix) }.compactMap { attributes(folder.appendingPathComponent($0)) }
        let final = attributes(output)
        if working.isEmpty, let final, final.size > 0 {
            // Conversions are copied into place in pieces, without a file beside them. Done means that it has stopped changing.
            // Final Cut Pro pauses longer than a second while it exports, and its file already opens then.
            return (Date().timeIntervalSince(final.changed) < 4 ? "Rendering" : "Successful", final.size)
        }
        let written = working.map(\.size).max() ?? 0
        guard let lastChange = (working.map(\.changed) + [final?.changed].compactMap { $0 }).max() else { return ("Not found", 0) }
        if Date().timeIntervalSince(lastChange) > 180 { return ("Stalled", written) }
        return (working.isEmpty ? "Queued" : "Rendering", written)
    }

    /// Waits up to `seconds`, then reports whether or not the render has finished.
    public static func wait(_ output: URL, seconds: Double) -> JSON {
        let deadline = Date().addingTimeInterval(min(seconds, 50))
        while true {
            let (state, bytes) = status(output)
            // A movie that doesn't open yet isn't finished either.
            let finished = state == "Successful" && (try? MediaInfo.probe(output)) != nil
            if finished || state == "Stalled" || Date() >= deadline {
                var report: JSON = ["output": output.path, "status": state == "Successful" && !finished ? "Rendering" : state, "bytes_written": bytes]
                if state == "Stalled" { report["note"] = "Nothing was written for three minutes. Ask the user to look at the job in Compressor's Active tab." }
                return report
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }
}

public enum Frames {
    /// JPEG frames from a movie, small enough for Claude to look at.
    public static func capture(_ url: URL, at times: [Double], maxWidth: Int = 960) throws -> [(time: Double, jpeg: Data)] {
        let duration = try MediaInfo.probe(url).duration
        return try waitFor {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxWidth, height: maxWidth)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            var out: [(time: Double, jpeg: Data)] = []
            for time in times {
                let safe = max(0, min(time, duration - 0.05))
                let (image, actual) = try await generator.image(at: CMTime(seconds: safe, preferredTimescale: 60000))
                let data = NSMutableData()
                guard let sink = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
                    throw BridgeError("Could not encode a frame.")
                }
                CGImageDestinationAddImage(sink, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
                guard CGImageDestinationFinalize(sink) else { throw BridgeError("Could not encode a frame.") }
                out.append((actual.seconds, data as Data))
            }
            return out
        }
    }
}
