import AppKit
import OrganizerCore
import SwiftUI

@main
struct MusicOrganizerApp: App {
    @StateObject private var library = Library()
    @StateObject private var genres = GenreStore()
    @StateObject private var runner = RunController()
    @StateObject private var updater = Updater()
    @AppStorage(SettingsKey.language) private var language = AppLanguage.en.rawValue

    init() {
        // Lets `swift run` show a regular window too.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(genres)
                .environmentObject(runner)
                .environmentObject(updater)
                .id(language)
                .frame(minWidth: 760, minHeight: 600)
                .task { updater.startAutoCheck() }
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L("settings.checkNow")) { Task { await updater.check() } }
            }
        }

        Window(L("genres.window"), id: "genres") {
            GenreEditorView()
                .environmentObject(genres)
                .id(language)
                .frame(minWidth: 720, minHeight: 520)
        }

        Settings {
            SettingsView()
                .environmentObject(library)
                .environmentObject(updater)
                .id(language)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var library: Library

    var body: some View {
        if library.root == nil {
            WelcomeView()
        } else {
            MainView()
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject var library: Library
    @AppStorage(SettingsKey.language) private var language = AppLanguage.en.rawValue

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "music.note.house")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.tint)
            Text(L("welcome.title")).font(.title).bold()
            Text(L("welcome.text"))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button(L("welcome.choose")) { library.choose() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Picker(L("settings.language"), selection: $language) {
                ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
            .padding(.top, 12)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
