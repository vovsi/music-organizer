import OrganizerCore
import SwiftUI

struct MainView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var genres: GenreStore
    @EnvironmentObject var runner: RunController
    @EnvironmentObject var updater: Updater

    var body: some View {
        VStack(spacing: 0) {
            if updater.updateAvailable, let latest = updater.latest {
                UpdateBanner(version: latest.version)
            }
            LibraryHeader()
            Divider()
            if runner.state == .idle {
                OperationsForm()
            } else {
                ProgressPanel()
            }
        }
        .onChange(of: runner.state) { state in
            if (state == .finished || state == .cancelled), !runner.dryRun,
               runner.phases.contains(where: { $0.op == .folders || $0.op == .duplicates }) {
                library.rescan()
            }
        }
        .sheet(isPresented: Binding(get: { runner.review != nil }, set: { if !$0 { runner.resolveReview(nil) } })) {
            ArtistReviewSheet(groups: runner.review ?? [])
        }
        .sheet(isPresented: Binding(get: { runner.genreReview != nil }, set: { if !$0 { runner.resolveGenreReview(nil) } })) {
            if let request = runner.genreReview {
                GenreReviewSheet(request: request)
            }
        }
    }
}

struct UpdateBanner: View {
    @EnvironmentObject var updater: Updater
    let version: String

    var body: some View {
        HStack {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint)
            Text(L("main.updateAvailable", version))
            Spacer()
            UpdateActionView()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.1))
    }
}

struct LibraryHeader: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var runner: RunController

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill").font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(library.root?.lastPathComponent ?? "").font(.headline)
                Text(library.root?.path ?? "").font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if library.scanning {
                ProgressView().controlSize(.small)
                Text(L("main.scanning")).foregroundStyle(.secondary)
            } else {
                Text(L("main.files", library.files.count)).foregroundStyle(.secondary)
                Button { library.rescan() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
            }
            Button(L("main.change")) { library.choose() }
                .disabled(runner.state == .running)
        }
        .padding(16)
    }
}

struct OperationsForm: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var genres: GenreStore
    @EnvironmentObject var runner: RunController
    @Environment(\.openWindow) private var openWindow

    @AppStorage(SettingsKey.enabledOps) private var enabledRaw = OperationKind.allCases.filter { $0 != .folders && $0 != .duplicates }.map(\.rawValue).joined(separator: ",")
    @AppStorage(SettingsKey.dryRun) private var dryRun = false
    @AppStorage(SettingsKey.online) private var online = true
    @AppStorage(SettingsKey.translit) private var translit = false
    @AppStorage(SettingsKey.fuzzy) private var fuzzy = true
    @AppStorage(SettingsKey.excludedFolders) private var excludedRaw = ArtistFolders.defaultExcluded
    @AppStorage(SettingsKey.folderMinTracks) private var minTracks = ArtistFolders.defaultMinTracks
    @AppStorage(SettingsKey.duplicatesExcluded) private var dupExcludedRaw = Duplicates.defaultExcluded
    @AppStorage(SettingsKey.genreOverride) private var genreOverride = false
    @AppStorage(SettingsKey.genreOverrideExcluded) private var overrideExcludedRaw = GenreOverrideOptions.defaultExcluded

    private var folderSources: Set<String> { FolderToggles.sources(library.folders, excludedRaw: excludedRaw) }
    private var dupSources: Set<String> { FolderToggles.sources(library.folders, excludedRaw: dupExcludedRaw) }
    private var overrideSources: Set<String> {
        genreOverride && online ? FolderToggles.sources(library.folders, excludedRaw: overrideExcludedRaw) : []
    }

    private var enabled: [OperationKind] {
        let set = Set(enabledRaw.split(separator: ",").map(String.init))
        return OperationKind.allCases.filter { set.contains($0.rawValue) }
    }

    private func binding(_ op: OperationKind) -> Binding<Bool> {
        Binding(get: { enabled.contains(op) }, set: { on in
            var ops = Set(enabled)
            if on { ops.insert(op) } else { ops.remove(op) }
            enabledRaw = OperationKind.allCases.filter { ops.contains($0) }.map(\.rawValue).joined(separator: ",")
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("main.operations")).font(.title2).bold()
                    Text(L("main.order")).foregroundStyle(.secondary)
                    ForEach(Array(OperationKind.allCases.enumerated()), id: \.element) { i, op in
                        OperationCard(index: i + 1, op: op, isOn: binding(op)) {
                            switch op {
                            case .names, .covers:
                                EmptyView()
                            case .artists:
                                Toggle(L("main.translit"), isOn: $translit)
                                Toggle(L("main.fuzzy"), isOn: $fuzzy)
                            case .genres:
                                Toggle(L("main.online"), isOn: $online)
                                Group {
                                    Toggle(L("main.genreOverride"), isOn: $genreOverride)
                                    if genreOverride {
                                        VStack(alignment: .leading, spacing: 6) {
                                            FolderToggles(folders: library.folders, excludedRaw: $overrideExcludedRaw)
                                        }
                                        .padding(.leading, 20)
                                    }
                                }
                                .disabled(!online)
                                HStack {
                                    Button(L("main.editGenres")) { openWindow(id: "genres") }
                                    Text(L("genres.count", genres.config.genres.count)).foregroundStyle(.secondary)
                                }
                            case .duplicates:
                                FolderToggles(folders: library.folders, excludedRaw: $dupExcludedRaw)
                            case .folders:
                                Stepper(L("main.folders.min", minTracks), value: $minTracks, in: 2...500)
                                FolderToggles(folders: library.folders, excludedRaw: $excludedRaw)
                            }
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Toggle(L("main.dryRun"), isOn: $dryRun)
                Spacer()
                if enabled.isEmpty {
                    Text(L("main.noneSelected")).foregroundStyle(.secondary)
                } else if enabled.contains(.duplicates), dupSources.isEmpty {
                    Text(L("main.duplicates.none")).foregroundStyle(.secondary)
                } else if enabled.contains(.folders), folderSources.isEmpty {
                    Text(L("main.folders.none")).foregroundStyle(.secondary)
                }
                Button {
                    runner.start(ops: enabled, files: library.files, config: genres.config,
                                 options: RunOptions(dryRun: dryRun, online: online,
                                                     artists: ArtistNormalizerOptions(transliterate: translit, fuzzy: fuzzy),
                                                     folders: ArtistFolderOptions(root: library.root, sources: folderSources,
                                                                                  minTracks: minTracks),
                                                     duplicates: DuplicateOptions(root: library.root, sources: dupSources),
                                                     genreOverride: GenreOverrideOptions(root: library.root, sources: overrideSources)))
                } label: {
                    Label(L("main.start"), systemImage: "play.fill").frame(minWidth: 100)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(enabled.isEmpty || library.files.isEmpty || library.scanning
                          || (enabled.contains(.folders) && folderSources.isEmpty)
                          || (enabled.contains(.duplicates) && dupSources.isEmpty))
            }
            .padding(16)
        }
    }
}

/// Checkboxes for the library's top-level folders.
struct FolderToggles: View {
    let folders: [(name: String, count: Int)]
    /// Lowercased names of unchecked folders, one per line, so new folders are checked by default.
    @Binding var excludedRaw: String

    static func excluded(_ raw: String) -> Set<String> { Set(raw.split(separator: "\n").map { $0.lowercased() }) }

    static func sources(_ folders: [(name: String, count: Int)], excludedRaw: String) -> Set<String> {
        let ex = excluded(excludedRaw)
        return Set(folders.map(\.name).filter { !ex.contains($0.lowercased()) })
    }

    private func binding(_ name: String) -> Binding<Bool> {
        Binding(get: { !Self.excluded(excludedRaw).contains(name.lowercased()) }, set: { on in
            var ex = Self.excluded(excludedRaw)
            if on { ex.remove(name.lowercased()) } else { ex.insert(name.lowercased()) }
            excludedRaw = ex.sorted().joined(separator: "\n")
        })
    }

    var body: some View {
        Text(L("main.folders.sources"))
        ForEach(folders, id: \.name) { f in
            Toggle(isOn: binding(f.name)) {
                Text(f.name.isEmpty ? L("main.folders.root") : f.name + "/")
                + Text("  \(f.count)").foregroundColor(.secondary)
            }
        }
    }
}

struct OperationCard<Options: View>: View {
    let index: Int
    let op: OperationKind
    @Binding var isOn: Bool
    @ViewBuilder let options: () -> Options

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Toggle("", isOn: $isOn).toggleStyle(.checkbox).labelsHidden().padding(.top, 3)
            Image(systemName: op.icon).font(.title2).frame(width: 30).foregroundStyle(isOn ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(index). \(op.title)").font(.headline)
                Text(op.details).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) { options() }
                    .disabled(!isOn)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isOn ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.2)))
        .contentShape(Rectangle())
    }
}
