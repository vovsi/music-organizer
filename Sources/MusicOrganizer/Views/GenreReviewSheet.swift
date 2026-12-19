import AVFoundation
import AppKit
import OrganizerCore
import SwiftUI

/// Songs whose genre was not found: listen and pick one from the allowed genres.
struct GenreReviewSheet: View {
    @EnvironmentObject var runner: RunController
    @StateObject private var player = AudioPreview()
    @State private var choices: [GenreChoice]
    let genres: [String]

    init(request: GenreReviewRequest) {
        _choices = State(initialValue: request.choices)
        genres = request.genres
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("genreReview.title")).font(.title2).bold()
            Text(L("genreReview.text")).foregroundStyle(.secondary)
            List {
                ForEach($choices) { $choice in
                    GenreChoiceRow(choice: $choice, genres: genres, player: player)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Button(L("genreReview.skip")) {
                    player.stop()
                    runner.resolveGenreReview(nil)
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                let n = choices.filter { $0.genre != nil }.count
                Button(L("genreReview.apply", n)) {
                    player.stop()
                    runner.resolveGenreReview(choices)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(n == 0)
            }
        }
        .padding(20)
        .frame(width: 820, height: 640)
        .onDisappear { player.stop() }
    }
}

private struct GenreChoiceRow: View {
    @Binding var choice: GenreChoice
    let genres: [String]
    @ObservedObject var player: AudioPreview

    private var isPlaying: Bool { player.playing == choice.url }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Button {
                    player.toggle(choice.url)
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.title2)
                }
                .buttonStyle(.borderless)
                .disabled(player.failed.contains(choice.url))
                .help(L("genreReview.play"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.artist.isEmpty ? choice.title : "\(choice.artist) — \(choice.title)")
                        .lineLimit(1)
                    Text(choice.url.lastPathComponent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if player.failed.contains(choice.url) {
                        Text(L("genreReview.unsupported")).font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Button {
                    player.stop()
                    NSWorkspace.shared.open(choice.url)
                } label: { Image(systemName: "arrow.up.forward.app") }
                .buttonStyle(.borderless)
                .help(L("genreReview.open"))
                Picker("", selection: $choice.genre) {
                    Text(L("genreReview.none")).tag(String?.none)
                    Divider()
                    ForEach(genres, id: \.self) { g in
                        Text(g).tag(String?.some(g))
                    }
                }
                .labelsHidden()
                .frame(width: 180)
            }
            if isPlaying, player.duration > 0 {
                HStack(spacing: 8) {
                    Text(Self.format(player.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Slider(value: Binding(get: { player.time }, set: { player.seek($0) }), in: 0...player.duration)
                    Text(Self.format(player.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.leading, 38)
            }
        }
        .padding(.vertical, 4)
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Plays one song at a time; starts a third of the way in, past most intros.
@MainActor
final class AudioPreview: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing: URL?
    @Published private(set) var failed: Set<URL> = []
    @Published private(set) var time: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(_ url: URL) {
        if playing == url {
            stop()
            return
        }
        stop()
        guard let p = try? AVAudioPlayer(contentsOf: url), p.prepareToPlay() else {
            failed.insert(url)
            return
        }
        p.delegate = self
        p.currentTime = p.duration / 3
        p.play()
        player = p
        playing = url
        duration = p.duration
        time = p.currentTime
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let p = self.player else { return }
                self.time = p.currentTime
            }
        }
    }

    func seek(_ t: TimeInterval) {
        player?.currentTime = t
        time = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        playing = nil
        time = 0
        duration = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
