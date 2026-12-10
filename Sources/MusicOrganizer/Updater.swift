import AppKit
import Foundation

/// Updates from GitHub Releases: every push to main publishes a release "v1.0.<build>" with MusicOrganizer.zip.
@MainActor
final class Updater: ObservableObject {
    struct Release: Equatable {
        let version: String
        let build: Int
        let notes: String
        let zipURL: URL
    }

    enum Status: Equatable {
        case idle, checking, upToDate, available, downloading(Double), installing, failed(String)
    }

    static let repo = "vovsi/music-organizer"
    static let assetName = "MusicOrganizer.zip"
    static let interval: TimeInterval = 6 * 3600

    @Published private(set) var status: Status = .idle
    @Published private(set) var latest: Release?
    @Published private(set) var lastCheck: Date? = UserDefaults.standard.object(forKey: SettingsKey.lastUpdateCheck) as? Date

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    let currentBuild = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    var canInstall: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    var updateAvailable: Bool { (latest?.build ?? 0) > currentBuild }

    private var timer: Timer?
    private var progressObservation: NSKeyValueObservation?

    init() {
        UserDefaults.standard.register(defaults: [SettingsKey.autoCheckUpdates: true])
    }

    /// Periodic background check while auto-check is on.
    func startAutoCheck() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autoCheckIfDue() }
        }
        autoCheckIfDue()
    }

    private func autoCheckIfDue() {
        guard UserDefaults.standard.bool(forKey: SettingsKey.autoCheckUpdates) else { return }
        if let last = lastCheck, Date().timeIntervalSince(last) < Self.interval, latest != nil { return }
        Task { await check() }
    }

    func check() async {
        if case .downloading = status { return }
        if status == .installing || status == .checking { return }
        status = .checking
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MusicOrganizer/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                throw URLError(.badServerResponse)
            }
            let assets = json["assets"] as? [[String: Any]] ?? []
            guard let asset = assets.first(where: { $0["name"] as? String == Self.assetName }),
                  let urlString = asset["browser_download_url"] as? String, let url = URL(string: urlString) else {
                throw URLError(.resourceUnavailable)
            }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let build = Int(version.split(separator: ".").last ?? "") ?? 0
            latest = Release(version: version, build: build, notes: json["body"] as? String ?? "", zipURL: url)
            lastCheck = Date()
            UserDefaults.standard.set(lastCheck, forKey: SettingsKey.lastUpdateCheck)
            status = updateAvailable ? .available : .upToDate
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func install() {
        guard let release = latest, canInstall else { return }
        status = .downloading(0)
        let task = URLSession.shared.downloadTask(with: release.zipURL) { [weak self] tmp, _, error in
            // Move out of the temporary location before this handler returns.
            var zip: URL?
            if let tmp {
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("MusicOrganizer-\(release.build).zip")
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.moveItem(at: tmp, to: dest)) != nil { zip = dest }
            }
            Task { @MainActor in
                guard let self else { return }
                self.progressObservation = nil
                guard let zip else {
                    self.status = .failed(error?.localizedDescription ?? "download failed")
                    return
                }
                self.installDownloaded(zip)
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            let f = p.fractionCompleted
            Task { @MainActor in
                if case .downloading = self?.status { self?.status = .downloading(f) }
            }
        }
        task.resume()
    }

    private func installDownloaded(_ zip: URL) {
        status = .installing
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("MusicOrganizer-update-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
            guard let app = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }),
                  Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let target = Bundle.main.bundleURL
            guard fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            // The new bundle keeps its own file name, so a renamed app replaces the old one.
            let dest = target.deletingLastPathComponent().appendingPathComponent(app.lastPathComponent)
            let script = work.appendingPathComponent("install.sh")
            try """
            #!/bin/sh
            # $1 = pid to wait for, $2 = installed app, $3 = new app, $4 = where to install it
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            OPEN="$2"
            rm -rf "$2.old"
            if mv "$2" "$2.old"; then
              [ "$4" != "$2" ] && rm -rf "$4"
              if /usr/bin/ditto "$3" "$4"; then
                rm -rf "$2.old"; OPEN="$4"
              else
                rm -rf "$4"; mv "$2.old" "$2"
              fi
            fi
            /usr/bin/xattr -dr com.apple.quarantine "$OPEN" 2>/dev/null
            /usr/bin/open "$OPEN"
            """.write(to: script, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier), target.path, app.path, dest.path]
            try p.run()
            NSApp.terminate(nil)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    }
}
