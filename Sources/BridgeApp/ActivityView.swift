import BridgeCore
import BridgeHost
import SwiftUI

/// What needs the user, who works on what, and what happened before.
struct ActivityView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.problems.isEmpty {
                ProblemList(model: model)
                Divider()
            }
            if model.agents.isEmpty && model.work.isEmpty {
                ContentUnavailableView {
                    Label("No Agents Connected", systemImage: "cable.connector").foregroundStyle(.primary)
                } description: {
                    Text("Agents appear here when they start working in your creative apps.").foregroundStyle(Style.secondaryText)
                } actions: {
                    Button("Connect Claude…") { model.showSettings(.connect) }
                }
            } else {
                Footage(model: model)
                Divider()
                WorkTable(work: model.work.reversed(), copy: model.copy)
            }
        }
        .frame(minWidth: 560, minHeight: 380)
        .toolbar {
            ToolbarItemGroup {
                Menu("Report", systemImage: "ellipsis.circle") {
                    Button("Show Log in Finder", action: model.showLog)
                    Button("Copy Diagnostics") { model.copy(model.diagnostics) }
                }
                if model.isStopped {
                    Button("Resume Agents", systemImage: "play.fill", action: model.resume).labelStyle(.titleAndIcon)
                } else {
                    Button("Stop All Agents", systemImage: "stop.fill", action: model.stopAll).labelStyle(.titleAndIcon)
                }
            }
        }
    }
}

struct ProblemList: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Needs Attention").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(model.problems) { problem in
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(problem.title)
                        Text(problem.reason).font(.callout).foregroundStyle(Style.secondaryText).lineLimit(3).help(problem.reason)
                    }
                    Spacer()
                    switch problem.fix {
                    case .appSettings: Button("Open App Settings…") { model.showSettings(.apps) }
                    case .screenRecording: Button("Allow Screen Recording…", action: model.requestScreenRecording)
                    case .connect: Button("Open Connect Settings…") { model.showSettings(.connect); model.dismiss(problem) }
                    case .dismiss: Button("Dismiss") { model.dismiss(problem) }
                    }
                }
            }
        }
        .padding(16)
    }
}

/// Every call, newest first.
struct WorkTable: View {
    let work: [Work]
    let copy: (String) -> Void

    var body: some View {
        Table(work) {
            TableColumn("Started") { Text($0.started.formatted(date: .omitted, time: .standard)).monospacedDigit() }.width(min: 70, ideal: 80, max: 110)
            TableColumn("Agent", value: \.agent).width(min: 90, ideal: 130)
            TableColumn("Work", value: \.title).width(min: 120, ideal: 210)
            TableColumn("Result") { item in
                Text(item.result).help(item.failure ?? "").contextMenu { Button("Copy") { copy("\(item.agent), \(item.title): \(item.failure ?? item.result)") } }
            }
        }
    }
}

extension Work {
    /// "Running", "3.2 s" or "Failed: ...".
    var result: String {
        if let failure { return "Failed: \(failure)" }
        guard let ended else { return "Running" }
        let seconds = ended.timeIntervalSince(started)
        return seconds < 60 ? "\(seconds.formatted(.number.precision(.fractionLength(seconds < 10 ? 1 : 0)))) s" : Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
