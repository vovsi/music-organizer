import OrganizerCore
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label(L("settings.general"), systemImage: "gearshape") }
            UpdateSettings().tabItem { Label(L("settings.updates"), systemImage: "arrow.down.circle") }
        }
        .frame(width: 520, height: 360)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var library: Library
    @AppStorage(SettingsKey.language) private var language = AppLanguage.en.rawValue

    var body: some View {
        Form {
            Picker(L("settings.language"), selection: $language) {
                ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
            }
            LabeledContent(L("settings.folder")) {
                HStack {
                    Text(library.root?.path ?? L("settings.notSet"))
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button(L("main.change")) { library.choose() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct UpdateSettings: View {
    @EnvironmentObject var updater: Updater
    @AppStorage(SettingsKey.autoCheckUpdates) private var autoCheck = true

    var body: some View {
        Form {
            LabeledContent(L("settings.version", updater.currentVersion, String(updater.currentBuild))) {
                Button(L("settings.checkNow")) { Task { await updater.check() } }
            }
            Toggle(L("settings.autoCheck"), isOn: $autoCheck)
                .onChange(of: autoCheck) { on in if on { updater.startAutoCheck() } }
            Text(L("settings.lastCheck", updater.lastCheck.map {
                DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short)
            } ?? L("settings.never")))
            .font(.caption).foregroundStyle(.secondary)
            Section {
                UpdateStatusView()
                if updater.updateAvailable, let notes = updater.latest?.notes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("update.notes")).font(.headline)
                        ScrollView { Text(notes).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                            .frame(maxHeight: 90)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Status line with the matching action (install / progress).
struct UpdateStatusView: View {
    @EnvironmentObject var updater: Updater

    var body: some View {
        HStack {
            switch updater.status {
            case .idle:
                EmptyView()
            case .checking:
                ProgressView().controlSize(.small)
                Text(L("update.checking"))
            case .upToDate:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(L("update.upToDate"))
            case .available, .downloading, .installing:
                Text(L("update.available", updater.latest?.version ?? ""))
                Spacer()
                UpdateActionView()
            case .failed(let msg):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(L("update.error", msg)).lineLimit(2)
            }
        }
    }
}

struct UpdateActionView: View {
    @EnvironmentObject var updater: Updater

    var body: some View {
        switch updater.status {
        case .downloading(let f):
            ProgressView(value: f).frame(width: 120)
            Text(L("update.downloading")).font(.caption)
        case .installing:
            ProgressView().controlSize(.small)
            Text(L("update.installing")).font(.caption)
        default:
            if updater.canInstall {
                Button(L("update.install")) { updater.install() }
                    .buttonStyle(.borderedProminent)
            } else {
                Text(L("update.devBuild")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
