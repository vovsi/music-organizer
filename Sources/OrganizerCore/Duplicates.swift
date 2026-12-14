import Foundation

public struct DuplicateOptions: Sendable {
    /// Library root; files are matched only inside `sources`.
    public var root: URL?
    /// Top-level folders of the root to search ("" = files in the root itself).
    public var sources: Set<String>

    public init(root: URL? = nil, sources: Set<String> = []) {
        self.root = root
        self.sources = sources
    }
}

public struct DuplicateTrack: Sendable {
    public var url: URL
    /// Same song = same key: artist names and title, case, spaces, punctuation and diacritics ignored.
    public var key: String
    /// 0 when unknown.
    public var lengthMs: Int
    public var bitrate: Int
    public var size: Int

    public init(url: URL, key: String, lengthMs: Int, bitrate: Int, size: Int) {
        self.url = url
        self.key = key
        self.lengthMs = lengthMs
        self.bitrate = bitrate
        self.size = size
    }
}

public struct DuplicateGroup: Sendable {
    public var keep: DuplicateTrack
    public var remove: [DuplicateTrack]
}

/// Finds copies of the same song and keeps the best one.
public enum Duplicates {
    public static let defaultExcluded = "albums"
    /// Versions whose lengths differ more than this are different edits, not copies.
    static let lengthToleranceMs = 3000
    static let lossless: Set<String> = ["flac", "wav", "aiff", "aif"]
    /// "Song (2)", "Song copy" left by downloads and Finder.
    static let copySuffix = RX(#"(?:\s*\(\d+\)|\s+copy(?:\s+\d+)?)$"#, caseInsensitive: true)

    /// Key of a track, nil when artist or title is unknown.
    static func key(artistTag: String?, titleTag: String?, fileName: String, transliterate: Bool) -> String? {
        let names = ArtistFolders.names(artistTag: artistTag, fileName: fileName)
        var title = titleTag?.trimmed ?? ""
        if title.isEmpty {
            guard let parsed = NameParser.parse(fileName: fileName) else { return nil }
            title = copySuffix.sub(parsed.title).trimmed
        }
        guard !names.isEmpty, !title.isEmpty else { return nil }
        let artists = Set(names.map { ArtistNormalizer.key($0, transliterate: transliterate) }).sorted()
        return artists.joined(separator: "+") + "\u{1}" + ArtistNormalizer.key(title, transliterate: transliterate)
    }

    /// True when `a` is the better copy to keep.
    static func better(_ a: DuplicateTrack, _ b: DuplicateTrack) -> Bool {
        let ae = a.url.pathExtension.lowercased(), be = b.url.pathExtension.lowercased()
        let al = lossless.contains(ae), bl = lossless.contains(be)
        if al != bl { return al }
        if al {
            // Bitrate says nothing between lossless formats; WAV keeps tags worst.
            if (ae == "wav") != (be == "wav") { return be == "wav" }
        } else if a.bitrate != b.bitrate {
            return a.bitrate > b.bitrate
        }
        if a.size != b.size { return a.size > b.size }
        let stem = { (t: DuplicateTrack) in (t.url.lastPathComponent as NSString).deletingPathExtension }
        let ac = copySuffix.search(stem(a)), bc = copySuffix.search(stem(b))
        if ac != bc { return bc }
        if a.url.path.count != b.url.path.count { return a.url.path.count < b.url.path.count }
        return a.url.path < b.url.path
    }

    public static func groups(_ tracks: [DuplicateTrack]) -> [DuplicateGroup] {
        var out: [DuplicateGroup] = []
        for (_, same) in Dictionary(grouping: tracks, by: \.key) where same.count > 1 {
            var rest = same.sorted(by: better)
            while rest.count > 1 {
                let keep = rest.removeFirst()
                func match(_ t: DuplicateTrack) -> Bool {
                    keep.lengthMs == 0 || t.lengthMs == 0 || abs(keep.lengthMs - t.lengthMs) <= lengthToleranceMs
                }
                let copies = rest.filter(match)
                rest.removeAll(where: match)
                if !copies.isEmpty { out.append(DuplicateGroup(keep: keep, remove: copies)) }
            }
        }
        return out.sorted { $0.keep.url.path < $1.keep.url.path }
    }
}

extension Operations {

    // MARK: 4. Duplicates

    public static func removeDuplicates(files: [URL], options: RunOptions, reporter r: OperationReporter) async {
        let op = OperationKind.duplicates
        let o = options.duplicates
        guard let root = o.root?.standardizedFileURL else { return }
        let fm = FileManager.default
        let selected = files.filter { url in
            ArtistFolders.source(of: url, root: root).map { o.sources.contains($0) } ?? false
        }

        r.begin(op, step: .readingTags, total: selected.count)
        var tracks: [DuplicateTrack] = []
        for url in selected {
            if Task.isCancelled { return }
            r.advance(file: url)
            guard fm.fileExists(atPath: url.path) else { continue }
            let tags = try? TagFile(url: url)
            guard let key = Duplicates.key(artistTag: tags?.first(TagKey.artist), titleTag: tags?.first(TagKey.title),
                                           fileName: url.lastPathComponent, transliterate: options.artists.transliterate) else { continue }
            let info = AudioInfo(url: url)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            tracks.append(DuplicateTrack(url: url, key: key, lengthMs: info?.lengthMs ?? 0, bitrate: info?.bitrate ?? 0, size: size))
        }

        let groups = Duplicates.groups(tracks)
        r.begin(op, step: .trashing, total: groups.reduce(0) { $0 + $1.remove.count })
        for g in groups {
            if Task.isCancelled { return }
            r.count(op, .groups)
            for t in g.remove {
                if Task.isCancelled { return }
                r.advance(file: t.url)
                let msg = "copy of \(g.keep.url.path)"
                if !options.dryRun {
                    do { try fm.trashItem(at: t.url, resultingItemURL: nil) } catch {
                        r.count(op, .trashError)
                        r.log(LogEntry(operation: op, kind: .error, path: t.url.path, message: "trash error: \(error.localizedDescription)"))
                        continue
                    }
                }
                r.count(op, .trashed)
                r.log(LogEntry(operation: op, kind: .changed, path: t.url.path, message: msg))
            }
        }
    }
}
