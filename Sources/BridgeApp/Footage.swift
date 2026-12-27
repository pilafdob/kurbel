import BridgeHost
import SwiftUI

/// The one idea of our own: the last ten minutes as a strip that a crank winds on. Each agent has a track and each call is a
/// clip on it. The crank stands at "Now" and turns while someone works.
struct Footage: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let span: TimeInterval = 600
    private static let labels: CGFloat = 130, crank: CGFloat = 40

    var body: some View {
        TimelineView(.periodic(from: .now, by: model.isWorking && !reduceMotion ? 1.0 / 3 : 1)) { context in
            let time = model.clock(context.date)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Last 10 Minutes").font(.headline).frame(width: Self.labels, alignment: .leading).accessibilityAddTraits(.isHeader)
                    Ruler()
                    CrankView(turn: turn(time.turning), isWorking: model.isWorking && !model.isStopped)
                        .frame(width: Self.crank, height: 30)
                }
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(tracks(until: time.now)) { track in
                            HStack(spacing: 8) {
                                Text(track.name).lineLimit(1).truncationMode(.tail).help(track.name).frame(width: Self.labels, alignment: .leading)
                                TrackView(work: track.work, now: time.now)
                                Color.clear.frame(width: Self.crank, height: 1)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(track.name)
                            .accessibilityValue(track.summary)
                        }
                    }
                }
                .frame(height: min(CGFloat(max(tracks(until: time.now).count, 1)) * 28, 168))
            }
            .padding(16)
        }
    }

    /// One turn in four seconds. Without motion, a working crank stands with its handle down.
    private func turn(_ date: Date) -> Double? {
        guard model.isWorking, !model.isStopped else { return nil }
        if reduceMotion { return 0.5 }
        return (date.timeIntervalSinceReferenceDate / 4).truncatingRemainder(dividingBy: 1)
    }

    struct Track: Identifiable {
        let id: String, name: String, work: [Work]
        var summary: String {
            if let current = work.last(where: { $0.ended == nil }) { return "Working: \(current.title)" }
            return "Idle, \(work.count) \(work.count == 1 ? "call" : "calls") in the last ten minutes"
        }
    }

    /// Connected agents first, then those that left but worked in the time shown.
    private func tracks(until now: Date) -> [Track] {
        let recent = Dictionary(grouping: model.work.filter { ($0.ended ?? now) > now.addingTimeInterval(-Self.span) }, by: \.session)
        let connected = model.agents.map { Track(id: $0.id, name: $0.title, work: recent[$0.id] ?? []) }
        let known = Set(connected.map(\.id))
        let left = recent.filter { !known.contains($0.key) }.map { Track(id: $0.key, name: $0.value[0].agent, work: $0.value) }
        return connected + left.sorted { $0.work[0].started > $1.work[0].started }
    }
}

struct TrackView: View {
    let work: [Work]
    let now: Date

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(.quinary)
                ForEach(work) { item in
                    let start = position(item.started, area.size.width), end = position(item.ended ?? now, area.size.width)
                    ClipView(work: item, showsTitle: end - start > 70, showsSign: end - start > 16)
                        .frame(width: max(end - start, 4))
                        .offset(x: min(start, area.size.width - 4))
                }
            }
        }
        .frame(height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func position(_ date: Date, _ width: CGFloat) -> CGFloat {
        max(0, width * (1 + date.timeIntervalSince(now) / Footage.span))
    }
}

/// Pink with dark text while it runs, gray when done, and a warning sign when it failed.
struct ClipView: View {
    let work: Work
    let showsTitle: Bool
    /// A sign doesn't fit on a very short clip. Those get a dark edge instead.
    var showsSign = true

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(work.ended == nil ? Style.working : Style.done)
            .strokeBorder(work.ended == nil ? .clear : work.failure == nil ? Style.secondaryText : .primary, lineWidth: work.failure == nil ? 0.5 : 2)
            .overlay(alignment: .leading) {
                HStack(spacing: 3) {
                    if work.failure != nil, showsSign { Image(systemName: "exclamationmark.triangle.fill") }
                    if showsTitle { Text(work.title).lineLimit(1) }
                }
                .font(.subheadline)
                .foregroundStyle(work.ended == nil ? Style.onWorking : .primary)
                .padding(.horizontal, showsTitle ? 6 : 0)
            }
            .help("\(work.title), \(work.result)")
    }
}

struct Ruler: View {
    var body: some View {
        HStack {
            Text("10 min ago")
            Spacer()
            Text("5 min ago")
            Spacer()
            Text("Now")
        }
        .font(.subheadline)
        .foregroundStyle(Style.secondaryText)
        .accessibilityHidden(true)
    }
}

struct CrankView: View {
    let turn: Double?
    let isWorking: Bool

    var body: some View {
        Canvas { context, size in
            let parts = Crank.outlines(turn: turn, middle: CGPoint(x: size.width / 2, y: size.height / 2), scale: min(size.width / 58, size.height / 60), flip: false)
            let color = GraphicsContext.Shading.color(isWorking ? Style.working : Style.secondaryText)
            context.fill(Path(parts.bar), with: color)
            context.fill(Path(parts.handle), with: color)
        }
        .accessibilityLabel(isWorking ? "An agent is working" : "No agent is working")
    }
}
