import AppKit
import Foundation
import OrganizerCore

enum SettingsKey {
    static let language = "language"
    static let libraryPath = "libraryPath"
    static let autoCheckUpdates = "autoCheckUpdates"
    static let lastUpdateCheck = "lastUpdateCheck"
    static let dryRun = "dryRun"
    static let online = "onlineLookup"
    static let translit = "artistTranslit"
    static let fuzzy = "artistFuzzy"
    static let enabledOps = "enabledOperations"
    static let excludedFolders = "artistFoldersExcluded"
    static let folderMinTracks = "artistFoldersMinTracks"
    static let duplicatesExcluded = "duplicatesExcluded"
    static let genreOverride = "genreOverride"
    static let genreOverrideExcluded = "genreOverrideExcluded"
}

/// Library folder and the list of its audio files.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var root: URL?
    @Published private(set) var files: [URL] = []
    @Published private(set) var scanning = false
    /// Top-level folders with audio files ("" = files in the root itself) and their file counts.
    @Published private(set) var folders: [(name: String, count: Int)] = []

    init() {
        if let p = UserDefaults.standard.string(forKey: SettingsKey.libraryPath) {
            root = URL(fileURLWithPath: p, isDirectory: true)
            rescan()
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("welcome.choose").replacingOccurrences(of: "…", with: "")
        if let root { panel.directoryURL = root }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = url
        UserDefaults.standard.set(url.path, forKey: SettingsKey.libraryPath)
        rescan()
    }

    func rescan() {
        guard let root else { return }
        scanning = true
        Task.detached(priority: .userInitiated) {
            let found = AudioFiles.scan(root)
            var counts: [String: Int] = [:]
            for url in found {
                if let s = ArtistFolders.source(of: url, root: root) { counts[s, default: 0] += 1 }
            }
            let folders = counts.map { (name: $0.key, count: $0.value) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            await MainActor.run {
                self.files = found
                self.folders = folders
                self.scanning = false
            }
        }
    }
}

/// Genre config shared by the editor and the runner; saved on every change.
@MainActor
final class GenreStore: ObservableObject {
    @Published var config: GenreConfig {
        didSet { if config != oldValue { try? GenreConfigStore.save(config) } }
    }

    init() { config = GenreConfigStore.load() }
}
