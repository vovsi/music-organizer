import AppKit
import OrganizerCore
import SwiftUI

struct ProgressPanel: View {
    @EnvironmentObject var runner: RunController
    @State private var filter: LogKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            OverallProgress()
            VStack(spacing: 8) {
                ForEach(runner.phases) { PhaseRow(phase: $0, isCurrent: runner.current == $0.op && runner.state == .running) }
            }
            if runner.state == .running, !runner.currentFile.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "doc").foregroundStyle(.secondary)
                    Text(runner.currentFile)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            LogView(filter: $filter)
            HStack {
                if runner.state == .running {
                    Spacer()
                    Button(role: .destructive) { runner.cancel() } label: { Text(L("main.cancel")).frame(minWidth: 80) }
                        .controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(L("run.saveReport")) { runner.saveReport() }
                    Spacer()
                    Button { runner.reset() } label: { Text(L("run.back")).frame(minWidth: 80) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(16)
    }
}

struct OverallProgress: View {
    @EnvironmentObject var runner: RunController

    private var title: String {
        switch runner.state {
        case .running: return L("run.overall")
        case .cancelled: return L("run.cancelled")
        default: return runner.dryRun ? L("run.finishedDry") : L("run.finished")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.title3).bold()
                Spacer()
                Text("\(Int(runner.overallFraction * 100))%").monospacedDigit().bold()
            }
            ProgressView(value: runner.overallFraction)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack {
                    let end = runner.finishedAt ?? ctx.date
                    Text(L("run.elapsed", Self.format(end.timeIntervalSince(runner.startedAt))))
                    if let eta = runner.eta {
                        Text("·")
                        Text(L("run.eta", Self.format(eta)))
                    }
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = t >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        f.zeroFormattingBehavior = .pad
        return f.string(from: max(0, t)) ?? "-"
    }
}

struct PhaseRow: View {
    let phase: PhaseState
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if phase.finished {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if isCurrent {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "circle").foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(phase.op.title).font(.headline)
                    Spacer()
                    if let step = phase.step, isCurrent {
                        Text(step.title).foregroundStyle(.secondary)
                        if phase.total > 0 {
                            Text("\(phase.done) / \(phase.total)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    } else if phase.finished {
                        Text(L("run.done")).foregroundStyle(.secondary)
                    } else if !isCurrent {
                        Text(L("run.waiting")).foregroundStyle(.tertiary)
                    }
                }
                ProgressView(value: phase.fraction).tint(phase.finished ? .green : .accentColor)
                if !phase.stats.isEmpty {
                    Text(phase.stats.sorted { $0.value > $1.value }.map { "\($0.key.title): \($0.value)" }.joined(separator: "  ·  "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

struct LogView: View {
    @EnvironmentObject var runner: RunController
    @Binding var filter: LogKind?
    static let limit = 2000

    var body: some View {
        let all = filter == nil ? runner.log : runner.log.filter { $0.kind == filter }
        let shown = all.suffix(Self.limit).reversed()
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("run.log")).font(.headline)
                Picker("", selection: $filter) {
                    Text("\(L("run.all")) (\(runner.log.count))").tag(LogKind?.none)
                    ForEach([LogKind.changed, .skipped, .error], id: \.self) { k in
                        Text("\(k.title) (\(runner.log.filter { $0.kind == k }.count))").tag(LogKind?.some(k))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Spacer()
                if all.count > Self.limit {
                    Text(L("run.shown", Self.limit, all.count)).font(.caption).foregroundStyle(.secondary)
                }
            }
            List(Array(shown)) { e in
                LogRow(entry: e)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if shown.isEmpty { Text(L("run.emptyLog")).foregroundStyle(.secondary) }
            }
        }
    }
}

struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon.0).foregroundStyle(icon.1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text((entry.path as NSString).lastPathComponent).bold().lineLimit(1)
                    Text(entry.operation.title).font(.caption2).foregroundStyle(.secondary)
                }
                Text(entry.message).font(.callout).textSelection(.enabled)
            }
        }
        .contextMenu {
            Button(L("run.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)]) }
        }
        .help(entry.path)
    }

    private var icon: (String, Color) {
        switch entry.kind {
        case .changed: return ("pencil.circle.fill", .green)
        case .skipped: return ("minus.circle.fill", .orange)
        case .error: return ("exclamationmark.triangle.fill", .red)
        }
    }
}
