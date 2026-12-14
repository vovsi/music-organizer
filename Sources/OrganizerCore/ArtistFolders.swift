import Foundation

public struct ArtistFolderOptions: Sendable {
    /// Library root; `artists/` is created inside it.
    public var root: URL?
    /// Top-level folders of the root whose tracks are counted and moved ("" = files in the root itself).
    public var sources: Set<String>
    /// An artist needs at least this many tracks (feat. included) to get a folder.
    public var minTracks: Int

    public init(root: URL? = nil, sources: Set<String> = [], minTracks: Int = ArtistFolders.defaultMinTracks) {
        self.root = root
        self.sources = sources
        self.minTracks = minTracks
    }
}

public struct ArtistFolderPlan: Sendable {
    public var key: String
    public var artist: String
    /// "Artist, Feat 1, Feat 2" — co-artists ordered by number of shared tracks.
    public var folderName: String
    public var files: [URL]
}

/// Moves tracks of the most frequent artists into `artists/<Artist, feats>/`.
public enum ArtistFolders {
    public static let destination = "artists"
    public static let defaultExcluded = "albums"
    public static let defaultMinTracks = 15
    /// Folder names are cut to this many UTF-8 bytes (APFS allows 255).
    static let maxNameBytes = 200

    /// Top-level folder of `url` under `root`, "" for files in the root itself.
    public static func source(of url: URL, root: URL) -> String? {
        let r = root.standardizedFileURL.pathComponents, p = url.standardizedFileURL.pathComponents
        guard p.count > r.count, Array(p.prefix(r.count)) == r else { return nil }
        return p.count == r.count + 1 ? "" : p[r.count]
    }

    /// Artist names of a track: the artist tag, else "Artist - Title" from the file name.
    static func names(artistTag: String?, fileName: String) -> [String] {
        var a = artistTag?.trimmed ?? ""
        if NameParser.isEmptyArtist(a) { a = NameParser.parse(fileName: fileName)?.artist ?? "" }
        var seen = Set<String>()
        return ArtistNormalizer.names(in: a).filter { !NameParser.isEmptyArtist($0) && seen.insert($0.lowercased()).inserted }
    }

    public static func sanitize(_ name: String) -> String {
        let s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmed
        return s.hasPrefix(".") ? "_" + s.dropFirst() : s
    }

    /// Tracks -> folders. Each track goes to its first artist that has `minTracks` or more.
    public static func plan(tracks: [(url: URL, names: [String])], minTracks: Int, transliterate: Bool) -> [ArtistFolderPlan] {
        func k(_ n: String) -> String { ArtistNormalizer.key(n, transliterate: transliterate) }

        var counts: [String: Int] = [:]
        var spellings: [String: [String: Int]] = [:]
        for t in tracks {
            for key in Set(t.names.map(k)) { counts[key, default: 0] += 1 }
            for n in t.names { spellings[k(n), default: [:]][n, default: 0] += 1 }
        }
        func display(_ key: String) -> String {
            let v = (spellings[key] ?? [:]).map { ArtistVariant(name: $0.key, count: $0.value) }
            return v.sorted { ArtistNormalizer.preferred($0, over: $1) }.first?.name ?? key
        }

        var files: [String: [URL]] = [:]
        var feats: [String: [String: Int]] = [:]
        for t in tracks {
            let keys = t.names.map(k)
            guard let owner = keys.first(where: { (counts[$0] ?? 0) >= minTracks }) else { continue }
            files[owner, default: []].append(t.url)
            for key in Set(keys) where key != owner { feats[owner, default: [:]][key, default: 0] += 1 }
        }

        return files.map { owner, urls in
            let artist = display(owner)
            let others = (feats[owner] ?? [:]).sorted {
                $0.value != $1.value ? $0.value > $1.value : display($0.key).localizedCaseInsensitiveCompare(display($1.key)) == .orderedAscending
            }
            var name = sanitize(artist)
            for (key, _) in others {
                let next = name + ", " + sanitize(display(key))
                if next.utf8.count > maxNameBytes { break }
                name = next
            }
            return ArtistFolderPlan(key: owner, artist: artist, folderName: name, files: urls)
        }.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
    }

    /// Key of the artist an existing "Artist, Feat" folder belongs to.
    static func folderKey(_ folderName: String, transliterate: Bool) -> String? {
        let first = folderName.components(separatedBy: ", ").first?.trimmed ?? ""
        return first.isEmpty ? nil : ArtistNormalizer.key(first, transliterate: transliterate)
    }

    /// `dir/name`, or `dir/name (2).ext` etc. if taken.
    static func freeURL(in dir: URL, name: String) -> URL {
        let fm = FileManager.default
        var url = dir.appendingPathComponent(name)
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var i = 2
        while fm.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent(ext.isEmpty ? "\(stem) (\(i))" : "\(stem) (\(i)).\(ext)")
            i += 1
        }
        return url
    }

    /// Removes `dir` and its parents up to `stop` while they hold nothing but .DS_Store.
    static func removeEmpty(_ dir: URL, stop: Set<String>) {
        let fm = FileManager.default
        var d = dir.standardizedFileURL
        while !stop.contains(d.path) {
            guard let items = try? fm.contentsOfDirectory(atPath: d.path),
                  items.allSatisfy({ $0 == ".DS_Store" }) else { return }
            guard (try? fm.removeItem(at: d)) != nil else { return }
            d = d.deletingLastPathComponent()
        }
    }
}

extension Operations {

    // MARK: 5. Folders for top artists

    public static func organizeArtistFolders(files: [URL], options: RunOptions, reporter r: OperationReporter) async {
        let op = OperationKind.folders
        let o = options.folders
        guard let root = o.root?.standardizedFileURL else { return }
        let fm = FileManager.default
        let translit = options.artists.transliterate
        // Files may be gone after the duplicates step.
        let selected = files.filter { url in
            (ArtistFolders.source(of: url, root: root).map { o.sources.contains($0) } ?? false) && fm.fileExists(atPath: url.path)
        }

        r.begin(op, step: .readingTags, total: selected.count)
        var tracks: [(url: URL, names: [String])] = []
        for url in selected {
            if Task.isCancelled { return }
            r.advance(file: url)
            let tag = (try? TagFile(url: url))?.first(TagKey.artist)
            let names = ArtistFolders.names(artistTag: tag, fileName: url.lastPathComponent)
            if !names.isEmpty { tracks.append((url, names)) }
        }

        let plans = ArtistFolders.plan(tracks: tracks, minTracks: o.minTracks, transliterate: translit)
        let artistsDir = root.appendingPathComponent(ArtistFolders.destination, isDirectory: true)
        var existing: [String: URL] = [:]
        for name in (try? fm.contentsOfDirectory(atPath: artistsDir.path)) ?? [] {
            let url = artistsDir.appendingPathComponent(name, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
                  let key = ArtistFolders.folderKey(name, transliterate: translit), existing[key] == nil else { continue }
            existing[key] = url
        }

        r.begin(op, step: .moving, total: plans.reduce(0) { $0 + $1.files.count })
        var emptied = Set<URL>()
        for plan in plans {
            if Task.isCancelled { break }
            var target = artistsDir.appendingPathComponent(plan.folderName, isDirectory: true)
            if let old = existing[plan.key] {
                if old.lastPathComponent == plan.folderName {
                    target = old
                } else if options.dryRun {
                    r.count(op, .foldersRenamed)
                    r.log(LogEntry(operation: op, kind: .changed, path: old.path, message: "folder → \(plan.folderName)"))
                } else {
                    // Two steps so a case-only rename works on a case-insensitive volume.
                    let tmp = artistsDir.appendingPathComponent(".mo-\(UUID().uuidString)", isDirectory: true)
                    do {
                        try fm.moveItem(at: old, to: tmp)
                        do { try fm.moveItem(at: tmp, to: target) } catch {
                            try? fm.moveItem(at: tmp, to: old)
                            throw error
                        }
                        r.count(op, .foldersRenamed)
                        r.log(LogEntry(operation: op, kind: .changed, path: old.path, message: "folder → \(plan.folderName)"))
                    } catch {
                        target = old
                        r.count(op, .moveError)
                        r.log(LogEntry(operation: op, kind: .error, path: old.path, message: "rename error: \(error.localizedDescription)"))
                    }
                }
            } else {
                if !options.dryRun {
                    do { try fm.createDirectory(at: target, withIntermediateDirectories: true) } catch {
                        r.count(op, .moveError)
                        r.log(LogEntry(operation: op, kind: .error, path: target.path, message: "folder error: \(error.localizedDescription)"))
                        continue
                    }
                }
                r.count(op, .foldersCreated)
            }

            let oldPath = existing[plan.key]?.standardizedFileURL.path
            for url in plan.files {
                if Task.isCancelled { break }
                r.advance(file: url)
                let parent = url.deletingLastPathComponent().standardizedFileURL
                if parent.path == target.standardizedFileURL.path || parent.path == oldPath {
                    r.count(op, .unchanged)
                    continue
                }
                let rel = "\(ArtistFolders.destination)/\(target.lastPathComponent)/"
                if options.dryRun {
                    r.count(op, .moved)
                    r.log(LogEntry(operation: op, kind: .changed, path: url.path, message: "→ \(rel)\(url.lastPathComponent)"))
                    continue
                }
                let dest = ArtistFolders.freeURL(in: target, name: url.lastPathComponent)
                do {
                    try fm.moveItem(at: url, to: dest)
                    emptied.insert(parent)
                    r.count(op, .moved)
                    r.log(LogEntry(operation: op, kind: .changed, path: url.path, message: "→ \(rel)\(dest.lastPathComponent)"))
                } catch {
                    r.count(op, .moveError)
                    r.log(LogEntry(operation: op, kind: .error, path: url.path, message: "move error: \(error.localizedDescription)"))
                }
            }
        }

        // Top-level folders stay even when emptied.
        var stop: Set<String> = [root.path]
        for name in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] {
            stop.insert(root.appendingPathComponent(name).standardizedFileURL.path)
        }
        for dir in emptied { ArtistFolders.removeEmpty(dir, stop: stop) }
    }
}
