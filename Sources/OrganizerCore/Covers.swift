import Foundation

/// Cover art lookup by artist and title: Deezer, then iTunes. Found URLs are cached on disk.
/// Not thread-safe: use from one task at a time.
public final class CoverLookup: @unchecked Sendable {
    public enum Result: Equatable {
        case found(URL), notFound, failed
    }

    private enum Fetch { case data(Data), notFound, failed }

    /// "" = not found.
    private var cache: [String: String]
    private var images: [URL: Data] = [:]
    private var lastITunes = Date.distantPast
    private var dirty = 0
    private let cacheURL: URL
    private let session: URLSession

    private static let versionKey = "__version"
    private static let version = "2"

    public static var defaultCacheURL: URL { AppPaths.support.appendingPathComponent("cover_cache.json") }

    public init(cacheURL: URL = CoverLookup.defaultCacheURL) {
        self.cacheURL = cacheURL
        cache = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: cacheURL))) ?? [:]
        // Lookup got better: retry songs that earlier versions did not find.
        if cache[Self.versionKey] != Self.version {
            cache = cache.filter { !$0.value.isEmpty }
            cache[Self.versionKey] = Self.version
            dirty = 1
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        session = URLSession(configuration: cfg)
    }

    public func saveCache() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: cacheURL, options: .atomic)
        dirty = 0
    }

    public static func clearCache() {
        try? FileManager.default.removeItem(at: defaultCacheURL)
    }

    /// Cover URL of the first artist candidate that has the song.
    public func cover(candidates: [String], title: String) async -> Result {
        let clean = Self.cleanTitle(title)
        guard !clean.isEmpty else { return .notFound }
        var failed = false
        for a in candidates {
            if Task.isCancelled { return .failed }
            let key = OnlineGenreLookup.low(a) + "|" + OnlineGenreLookup.low(clean)
            if let v = cache[key] {
                if let u = URL(string: v), !v.isEmpty { return .found(u) }
                continue
            }
            var r = await deezer(artist: a, title: clean)
            if r == .notFound { r = await iTunes(artist: a, title: clean) }
            switch r {
            case .found(let u):
                store(key, u.absoluteString)
                return r
            case .notFound:
                store(key, "")
            case .failed:
                failed = true
            }
        }
        return failed ? .failed : .notFound
    }

    /// Image bytes and MIME type; the last images are kept in memory (album tracks share a cover).
    public func image(_ url: URL) async -> (data: Data, mimeType: String)? {
        let data: Data
        if let d = images[url] {
            data = d
        } else {
            guard case .data(let d) = await http(url) else { return nil }
            if images.count >= 50 { images.removeAll() }
            images[url] = d
            data = d
        }
        guard let mime = Self.mimeType(data) else { return nil }
        return (data, mime)
    }

    static func mimeType(_ d: Data) -> String? {
        if d.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if d.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        return nil
    }

    /// Title without "(feat. …)", "[Remix]" and similar parts.
    static func cleanTitle(_ s: String) -> String {
        RX(#"\s+"#).sub(RX(#"[\(\[].*?[\)\]]"#).sub(s, " "), " ").trimmed
    }

    /// Lowercased letters and digits only, "ё" as "е".
    static func norm(_ s: String) -> String {
        OnlineGenreLookup.low(s).replacingOccurrences(of: "ё", with: "е")
    }

    static func same(_ a: String, _ b: String) -> Bool {
        let a = norm(a), b = norm(b)
        return !a.isEmpty && !b.isEmpty && (a == b || a.contains(b) || b.contains(a))
    }

    typealias Item = (artist: String, title: String, cover: String?)

    /// Cover of the first item whose artist and title match the song. With `titleOnly`, if none does,
    /// also the cover of an item with exactly the same, not too short title when all such items
    /// share one artist (the song is credited to another name).
    static func match(_ items: [Item], artist: String, title: String, titleOnly: Bool) -> URL? {
        func url(_ i: Item) -> URL? { i.cover.flatMap(URL.init(string:)) }
        for i in items where same(i.artist, artist) && same(cleanTitle(i.title), title) {
            if let u = url(i) { return u }
        }
        let t = norm(title)
        guard titleOnly, t.count >= 6 else { return nil }
        let hits = items.filter { norm($0.title) == t && url($0) != nil }
        guard let first = hits.first, Set(hits.map { norm($0.artist) }).count == 1 else { return nil }
        return url(first)
    }

    private func store(_ key: String, _ value: String) {
        cache[key] = value
        dirty += 1
        if dirty >= 20 { saveCache() }
    }

    private static func q(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    private func http(_ url: URL) async -> Fetch {
        var req = URLRequest(url: url)
        req.setValue(OnlineGenreLookup.userAgent, forHTTPHeaderField: "User-Agent")
        for i in 0..<3 {
            if Task.isCancelled { return .failed }
            if let (data, resp) = try? await session.data(for: req), let http = resp as? HTTPURLResponse {
                if http.statusCode == 404 { return .notFound }
                if http.statusCode == 200 { return .data(data) }
            }
            try? await Task.sleep(nanoseconds: UInt64(2 + i * 3) * 1_000_000_000)
        }
        return .failed
    }

    private func json(_ url: String) async -> Fetch {
        guard let u = URL(string: url) else { return .failed }
        return await http(u)
    }

    private func pick(_ fetch: Fetch, list: String, artist: String, title: String, titleOnly: Bool = false,
                      fields: ([String: Any]) -> Item) -> Result {
        switch fetch {
        case .notFound: return .notFound
        case .failed: return .failed
        case .data(let d):
            guard let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return .failed }
            let items = ((obj[list] as? [[String: Any]]) ?? []).map(fields)
            return Self.match(items, artist: artist, title: title, titleOnly: titleOnly).map { .found($0) } ?? .notFound
        }
    }

    /// Strict artist/track search, then plain text search: the strict one often misses Cyrillic names.
    private func deezer(artist: String, title: String) async -> Result {
        let r = await deezerSearch("artist:\"\(artist)\" track:\"\(title)\"", artist: artist, title: title, titleOnly: false)
        guard r == .notFound else { return r }
        return await deezerSearch("\(artist) \(title)", artist: artist, title: title, titleOnly: true)
    }

    private func deezerSearch(_ query: String, artist: String, title: String, titleOnly: Bool) async -> Result {
        let r = await json("https://api.deezer.com/search?limit=10&q=" + Self.q(query))
        try? await Task.sleep(nanoseconds: 120_000_000)
        return pick(r, list: "data", artist: artist, title: title, titleOnly: titleOnly) { t in
            let album = t["album"] as? [String: Any]
            return ((t["artist"] as? [String: Any])?["name"] as? String ?? "", t["title"] as? String ?? "",
                    (album?["cover_xl"] as? String) ?? (album?["cover_big"] as? String))
        }
    }

    private func iTunes(artist: String, title: String) async -> Result {
        // iTunes allows about 20 requests a minute.
        let wait = 3.0 - Date().timeIntervalSince(lastITunes)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
        lastITunes = Date()
        let r = await json("https://itunes.apple.com/search?media=music&entity=song&limit=10&term=" + Self.q("\(artist) \(title)"))
        return pick(r, list: "results", artist: artist, title: title) { t in
            (t["artistName"] as? String ?? "", t["trackName"] as? String ?? "",
             (t["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "1000x1000bb"))
        }
    }
}

extension Operations {

    // MARK: 5. Covers

    public static func embedCovers(files: [URL], options: RunOptions, reporter r: OperationReporter,
                                   lookup: CoverLookup = CoverLookup()) async {
        let op = OperationKind.covers
        r.begin(op, step: .embeddingCovers, total: files.count)
        defer { lookup.saveCache() }
        for url in files {
            if Task.isCancelled { return }
            r.advance(file: url)
            func skip(_ key: StatKey, _ msg: String, _ kind: LogKind = .skipped) {
                r.count(op, key)
                r.log(LogEntry(operation: op, kind: kind, path: url.path, message: msg))
            }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let tags: TagFile
            do { tags = try TagFile(url: url) } catch {
                if url.pathExtension.lowercased() == "aac" {
                    skip(.noTagSupport, "raw .aac cannot store tags (convert to .m4a)")
                } else {
                    skip(.readError, "read error: \(error.localizedDescription)", .error)
                }
                continue
            }
            if tags.pictureCount > 0 {
                r.count(op, .unchanged)
                continue
            }
            let cands = NameParser.artistCandidates(fileName: url.lastPathComponent,
                                                    artist: tags.first(TagKey.artist) ?? tags.first(TagKey.albumArtist))
            guard !cands.isEmpty else {
                skip(.noArtistInName, "no artist in tags or file name")
                continue
            }
            let title = NameParser.titleOf(fileName: url.lastPathComponent, title: tags.first(TagKey.title))
            let coverURL: URL
            switch await lookup.cover(candidates: cands, title: title) {
            case .found(let u): coverURL = u
            case .notFound:
                skip(.notFound, "cover not found")
                continue
            case .failed:
                skip(.downloadError, "network error", .error)
                continue
            }
            if !options.dryRun {
                guard let img = await lookup.image(coverURL) else {
                    skip(.downloadError, "cover download failed: \(coverURL.absoluteString)", .error)
                    continue
                }
                guard tags.setFrontCover(img.data, mimeType: img.mimeType) else {
                    skip(.noTagSupport, "format cannot store a cover")
                    continue
                }
                do { try tags.save() } catch {
                    skip(.writeError, "write error: \(error.localizedDescription)", .error)
                    continue
                }
            }
            r.count(op, .coverAdded)
            r.log(LogEntry(operation: op, kind: .changed, path: url.path, message: "cover: \(coverURL.absoluteString)"))
        }
    }
}
