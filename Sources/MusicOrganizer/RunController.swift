import AppKit
import Foundation
import OrganizerCore
import UniformTypeIdentifiers

struct PhaseState: Identifiable {
    let op: OperationKind
    var step: StepKind?
    var total = 0
    var done = 0
    var finished = false
    var stepsDone = 0
    var started = false
    var stats: [StatKey: Int] = [:]
    var id: OperationKind { op }

    /// Steps each operation goes through (see Operations).
    var stepCount: Int {
        switch op {
        case .names: return 1
        case .artists: return 3
        case .genres: return 2
        case .duplicates: return 2
        case .covers: return 1
        case .folders: return 2
        }
    }

    var fraction: Double {
        if finished { return 1 }
        let inStep = total > 0 ? Double(done) / Double(total) : 0
        return min(1, (Double(stepsDone) + inStep) / Double(stepCount))
    }
}

/// Thread-safe sink the operations write into; the UI polls it.
final class ProgressSink: OperationReporter, @unchecked Sendable {
    private let lock = NSLock()
    private var phases: [OperationKind: PhaseState] = [:]
    private var current: OperationKind?
    private var currentFile = ""
    private var newLog: [LogEntry] = []

    func begin(_ op: OperationKind, step: StepKind, total: Int) {
        lock.withLock {
            if let c = current, c != op { phases[c]?.finished = true }
            current = op
            var p = phases[op] ?? PhaseState(op: op)
            if p.started { p.stepsDone += 1 }
            p.started = true
            p.step = step
            p.total = total
            p.done = 0
            phases[op] = p
        }
    }

    func advance(file: URL) {
        lock.withLock {
            guard let c = current else { return }
            phases[c]?.done += 1
            currentFile = file.path
        }
    }

    func count(_ op: OperationKind, _ key: StatKey) {
        lock.withLock { phases[op, default: PhaseState(op: op)].stats[key, default: 0] += 1 }
    }

    func log(_ entry: LogEntry) {
        lock.withLock { newLog.append(entry) }
    }

    func finish(_ op: OperationKind) {
        lock.withLock {
            phases[op, default: PhaseState(op: op)].finished = true
            phases[op]?.step = nil
        }
    }

    func snapshot() -> (phases: [OperationKind: PhaseState], current: OperationKind?, file: String, log: [LogEntry]) {
        lock.withLock {
            defer { newLog.removeAll(keepingCapacity: true) }
            return (phases, current, currentFile, newLog)
        }
    }
}

/// Songs without a genre waiting for the user, and the genres to pick from.
struct GenreReviewRequest {
    let choices: [GenreChoice]
    let genres: [String]
}

@MainActor
final class RunController: ObservableObject {
    enum State: Equatable { case idle, running, finished, cancelled }

    @Published private(set) var state: State = .idle
    @Published private(set) var phases: [PhaseState] = []
    @Published private(set) var current: OperationKind?
    @Published private(set) var currentFile = ""
    @Published private(set) var log: [LogEntry] = []
    @Published private(set) var startedAt = Date()
    @Published private(set) var finishedAt: Date?
    @Published private(set) var dryRun = false
    /// Set while the artist step waits for the user.
    @Published var review: [ArtistGroup]?
    /// Set while the genre step waits for the user to pick genres by ear.
    @Published var genreReview: GenreReviewRequest?

    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var sink = ProgressSink()
    private var reviewContinuation: CheckedContinuation<[ArtistGroup]?, Never>?
    private var genreContinuation: CheckedContinuation<[GenreChoice]?, Never>?

    var overallFraction: Double {
        guard !phases.isEmpty else { return 0 }
        return phases.map(\.fraction).reduce(0, +) / Double(phases.count)
    }

    func start(ops: [OperationKind], files: [URL], config: GenreConfig, options: RunOptions) {
        guard state != .running else { return }
        sink = ProgressSink()
        phases = ops.map { PhaseState(op: $0) }
        log = []
        current = nil
        currentFile = ""
        startedAt = Date()
        finishedAt = nil
        dryRun = options.dryRun
        state = .running

        let sink = self.sink
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        let review: ArtistReview = { [weak self] groups in
            await self?.askReview(groups) ?? nil
        }
        let genreReview: GenreReview = { [weak self] choices, genres in
            await self?.askGenres(choices, genres) ?? nil
        }
        task = Task.detached(priority: .userInitiated) { [weak self] in
            for op in ops {
                if Task.isCancelled { break }
                switch op {
                case .names:
                    await Operations.fillNames(files: files, options: options, reporter: sink)
                case .artists:
                    await Operations.normalizeArtists(files: files, options: options, reporter: sink, review: review)
                case .genres:
                    let lookup = options.online ? OnlineGenreLookup() : nil
                    await Operations.formatGenres(files: files, config: config, options: options, reporter: sink, lookup: lookup,
                                                  review: genreReview)
                case .duplicates:
                    await Operations.removeDuplicates(files: files, options: options, reporter: sink)
                case .covers:
                    await Operations.embedCovers(files: files, options: options, reporter: sink)
                case .folders:
                    await Operations.organizeArtistFolders(files: files, options: options, reporter: sink)
                }
                if !Task.isCancelled { sink.finish(op) }
            }
            let cancelled = Task.isCancelled
            await MainActor.run { self?.complete(cancelled: cancelled) }
        }
    }

    func cancel() {
        task?.cancel()
        resolveReview(nil)
        resolveGenreReview(nil)
    }

    func reset() {
        guard state != .running else { return }
        state = .idle
        phases = []
        log = []
    }

    func resolveReview(_ groups: [ArtistGroup]?) {
        review = nil
        reviewContinuation?.resume(returning: groups)
        reviewContinuation = nil
    }

    func resolveGenreReview(_ choices: [GenreChoice]?) {
        genreReview = nil
        genreContinuation?.resume(returning: choices)
        genreContinuation = nil
    }

    private func askGenres(_ choices: [GenreChoice], _ genres: [String]) async -> [GenreChoice]? {
        await withCheckedContinuation { c in
            genreContinuation = c
            genreReview = GenreReviewRequest(choices: choices, genres: genres)
        }
    }

    private func askReview(_ groups: [ArtistGroup]) async -> [ArtistGroup]? {
        await withCheckedContinuation { c in
            reviewContinuation = c
            review = groups
        }
    }

    private func poll() {
        let s = sink.snapshot()
        for i in phases.indices {
            if let p = s.phases[phases[i].op] { phases[i] = p }
        }
        current = s.current
        currentFile = s.file
        if !s.log.isEmpty { log.append(contentsOf: s.log) }
    }

    private func complete(cancelled: Bool) {
        poll()
        timer?.invalidate()
        timer = nil
        task = nil
        finishedAt = Date()
        state = cancelled ? .cancelled : .finished
    }

    /// Seconds left, extrapolated from overall progress.
    var eta: TimeInterval? {
        let f = overallFraction
        guard state == .running, f > 0.02, review == nil, genreReview == nil else { return nil }
        let elapsed = Date().timeIntervalSince(startedAt)
        return elapsed / f * (1 - f)
    }

    func saveReport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "music-organizer-report.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var out = "# Music Organizer report \(ISO8601DateFormatter().string(from: startedAt))\(dryRun ? " (dry run, nothing written)" : "")\n"
        for p in phases {
            out += "\n## \(p.op.title)\n"
            out += p.stats.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.title): \($0.value)" }.joined(separator: ", ") + "\n"
            for kind in [LogKind.changed, .skipped, .error] {
                let entries = log.filter { $0.operation == p.op && $0.kind == kind }
                guard !entries.isEmpty else { continue }
                out += "\n# \(kind.title)\n" + entries.map { "\($0.path)\t\($0.message)" }.joined(separator: "\n") + "\n"
            }
        }
        try? out.write(to: url, atomically: true, encoding: .utf8)
    }
}
