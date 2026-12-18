import AppKit
import OrganizerCore
import SwiftUI
import UniformTypeIdentifiers

struct GenreEditorView: View {
    @EnvironmentObject var store: GenreStore
    @State private var tab = 0
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(L("genres.tab.genres")).tag(0)
                Text(L("genres.tab.keywords")).tag(1)
                Text(L("genres.tab.ignored")).tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            Divider()
            Group {
                switch tab {
                case 0: GenresTab()
                case 1: KeywordsTab()
                default: IgnoredTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Button(L("genres.import")) { importText() }
                Button(L("genres.export")) { exportText() }
                Spacer()
                Button(L("genres.clearCache")) {
                    OnlineGenreLookup.clearCache()
                    CoverLookup.clearCache()
                }
                Button(L("genres.reset"), role: .destructive) { confirmReset = true }
            }
            .padding(12)
        }
        .confirmationDialog(L("genres.resetConfirm"), isPresented: $confirmReset) {
            Button(L("genres.reset"), role: .destructive) { store.config = .default }
        }
    }

    private func importText() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let parsed = GenreConfig.parseGenresText(text)
        if !parsed.isEmpty { store.config.genres = parsed }
    }

    private func exportText() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "genres.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? store.config.genresText().write(to: url, atomically: true, encoding: .utf8)
    }
}

private struct GenresTab: View {
    @EnvironmentObject var store: GenreStore
    @State private var selection: UUID?
    @State private var synonymsText = ""

    private var index: Int? { store.config.genres.firstIndex { $0.id == selection } }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.config.genres) { g in
                        HStack {
                            Text(g.name)
                            Spacer()
                            Text("\(g.synonyms.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                        .tag(g.id)
                    }
                    .onMove { store.config.genres.move(fromOffsets: $0, toOffset: $1) }
                }
                HStack(spacing: 0) {
                    Button { add() } label: { Image(systemName: "plus").frame(width: 24, height: 20) }
                    Button { remove() } label: { Image(systemName: "minus").frame(width: 24, height: 20) }
                        .disabled(index == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(6)
            }
            .frame(minWidth: 200, idealWidth: 230, maxWidth: 320)

            Group {
                if let i = index {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("genres.name")).font(.caption).foregroundStyle(.secondary)
                        TextField("", text: nameBinding(i)).textFieldStyle(.roundedBorder)
                        Text(L("genres.synonyms")).font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                        TextEditor(text: $synonymsText)
                            .font(.body)
                            .border(Color.secondary.opacity(0.3))
                            .onChange(of: synonymsText) { text in
                                guard let i = index else { return }
                                let list = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
                                if list != store.config.genres[i].synonyms { store.config.genres[i].synonyms = list }
                            }
                        let conflicts = store.config.conflicts
                        if !conflicts.isEmpty {
                            Label(L("genres.conflicts", conflicts.sorted().joined(separator: ", ")), systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange).lineLimit(3)
                        }
                    }
                    .padding(12)
                } else {
                    Text(L("genres.select")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: selection) { _ in loadSynonyms() }
        .onAppear {
            if selection == nil { selection = store.config.genres.first?.id }
            loadSynonyms()
        }
    }

    private func loadSynonyms() {
        synonymsText = index.map { store.config.genres[$0].synonyms.joined(separator: "\n") } ?? ""
    }

    private func nameBinding(_ i: Int) -> Binding<String> {
        Binding(get: { store.config.genres.indices.contains(i) ? store.config.genres[i].name : "" }, set: { new in
            guard store.config.genres.indices.contains(i) else { return }
            let old = store.config.genres[i].name
            store.config.genres[i].name = new
            // Keep keyword rules pointing at the renamed genre.
            for k in store.config.keywords.indices where store.config.keywords[k].genre == old {
                store.config.keywords[k].genre = new
            }
        })
    }

    private func add() {
        let g = GenreEntry(name: L("genres.new"), synonyms: [])
        store.config.genres.append(g)
        selection = g.id
    }

    private func remove() {
        guard let i = index else { return }
        store.config.genres.remove(at: i)
        selection = store.config.genres.indices.contains(i) ? store.config.genres[i].id : store.config.genres.last?.id
    }
}

private struct KeywordsTab: View {
    @EnvironmentObject var store: GenreStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("genres.keywords.help")).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 10)
            HStack {
                Text(L("genres.keyword")).frame(width: 220, alignment: .leading)
                Text(L("genres.genre"))
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20)
            List {
                ForEach($store.config.keywords) { $rule in
                    HStack {
                        TextField("", text: $rule.keyword).textFieldStyle(.roundedBorder).frame(width: 210)
                        Picker("", selection: $rule.genre) {
                            ForEach(genreChoices(rule.genre), id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                        Spacer()
                        Button { store.config.keywords.removeAll { $0.id == rule.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                .onMove { store.config.keywords.move(fromOffsets: $0, toOffset: $1) }
            }
            HStack {
                Button {
                    store.config.keywords.append(KeywordRule(keyword: "", genre: store.config.genres.first?.name ?? ""))
                } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.bottom, 6)
        }
    }

    /// Allowed genres plus the current value, so a stale reference still shows.
    private func genreChoices(_ current: String) -> [String] {
        let names = store.config.genreNames
        return names.contains(current) ? names : [current] + names
    }
}

private struct IgnoredTab: View {
    @EnvironmentObject var store: GenreStore
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("genres.ignored.help")).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .border(Color.secondary.opacity(0.3))
                .onChange(of: text) { t in
                    let list = t.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
                    if list != store.config.ignoredTags { store.config.ignoredTags = list }
                }
        }
        .padding(12)
        .onAppear { text = store.config.ignoredTags.joined(separator: "\n") }
    }
}
