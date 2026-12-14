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
               runner.phases.contains(where: { $0.op == .folders }) {
                library.rescan()
            }
        }
        .sheet(isPresented: Binding(get: { runner.review != nil }, set: { if !$0 { runner.resolveReview(nil) } })) {
            ArtistReviewSheet(groups: runner.review ?? [])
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

    @AppStorage(SettingsKey.enabledOps) private var enabledRaw = OperationKind.allCases.filter { $0 != .folders }.map(\.rawValue).joined(separator: ",")
    @AppStorage(SettingsKey.dryRun) private var dryRun = false
    @AppStorage(SettingsKey.online) private var online = true
    @AppStorage(SettingsKey.translit) private var translit = false
    @AppStorage(SettingsKey.fuzzy) private var fuzzy = true
    @AppStorage(SettingsKey.excludedFolders) private var excludedRaw = ArtistFolders.defaultExcluded
    @AppStorage(SettingsKey.folderMinTracks) private var minTracks = ArtistFolders.defaultMinTracks

    /// Lowercased names of unchecked folders, so new folders are checked by default.
    private var excluded: Set<String> { Set(excludedRaw.split(separator: "\n").map { $0.lowercased() }) }

    private var folderSources: Set<String> {
        Set(library.folders.map(\.name).filter { !excluded.contains($0.lowercased()) })
    }

    private func folderBinding(_ name: String) -> Binding<Bool> {
        Binding(get: { !excluded.contains(name.lowercased()) }, set: { on in
            var ex = excluded
            if on { ex.remove(name.lowercased()) } else { ex.insert(name.lowercased()) }
            excludedRaw = ex.sorted().joined(separator: "\n")
        })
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
                            case .names:
                                EmptyView()
                            case .artists:
                                Toggle(L("main.translit"), isOn: $translit)
                                Toggle(L("main.fuzzy"), isOn: $fuzzy)
                            case .genres:
                                Toggle(L("main.online"), isOn: $online)
                                HStack {
                                    Button(L("main.editGenres")) { openWindow(id: "genres") }
                                    Text(L("genres.count", genres.config.genres.count)).foregroundStyle(.secondary)
                                }
                            case .folders:
                                Stepper(L("main.folders.min", minTracks), value: $minTracks, in: 2...500)
                                Text(L("main.folders.sources"))
                                ForEach(library.folders, id: \.name) { f in
                                    Toggle(isOn: folderBinding(f.name)) {
                                        Text(f.name.isEmpty ? L("main.folders.root") : f.name + "/")
                                        + Text("  \(f.count)").foregroundColor(.secondary)
                                    }
                                }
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
                } else if enabled.contains(.folders), folderSources.isEmpty {
                    Text(L("main.folders.none")).foregroundStyle(.secondary)
                }
                Button {
                    runner.start(ops: enabled, files: library.files, config: genres.config,
                                 options: RunOptions(dryRun: dryRun, online: online,
                                                     artists: ArtistNormalizerOptions(transliterate: translit, fuzzy: fuzzy),
                                                     folders: ArtistFolderOptions(root: library.root, sources: folderSources,
                                                                                  minTracks: minTracks)))
                } label: {
                    Label(L("main.start"), systemImage: "play.fill").frame(minWidth: 100)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(enabled.isEmpty || library.files.isEmpty || library.scanning
                          || (enabled.contains(.folders) && folderSources.isEmpty))
            }
            .padding(16)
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
