import Foundation

/// Cover art lookup by artist and title: Deezer (track search, then the artist's top tracks), then iTunes;
/// if the song is not found, the Deezer photo of the artist. Found URLs are cached on disk.
/// Not thread-safe: use from one task at a time.
public final class CoverLookup: @unchecked Sendable {
    public enum Result: Equatable {
        case found(URL), artistPhoto(URL), notFound, failed
    }

    private enum Fetch { case data(Data), notFound, failed }

    private struct Artist {
        let photo: URL?
        let tracks: [Item]
    }

    /// "" = not found; "photo:" prefix = artist photo.
    private var cache: [String: String]
    private var images: [URL: Data] = [:]
    /// Deezer artists by normalized name; nil = no such artist.
    private var artists: [String: Artist?] = [:]
    private var lastITunes = Date.distantPast
    private var dirty = 0
    private let cacheURL: URL
    private let session: URLSession

    private static let versionKey = "__version"
    private static let version = "3"
    private static let photoPrefix = "photo:"

    public static var defaultCacheURL: URL { AppPaths.support.appendingPathComponent("cover_cache.json") }

    public init(cacheURL: URL = CoverLookup.defaultCacheURL) {
        self.cacheURL = cacheURL
        cache = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: cacheURL))) ?? [:]
        // Lookup got better: retry songs that earlier versions did not find.
        if cache[Self.versionKey] != Self.version {
            cache = cache.filter { !$0.value.isEmpty && !$0.value.hasPrefix(Self.photoPrefix) }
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

    /// Cover URL of the first artist candidate that has the song, else the photo of the first candidate
    /// Deezer knows.
    public func cover(candidates: [String], title: String) async -> Result {
        let clean = Self.cleanTitle(Self.fixMojibake(title))
        let candidates = candidates.map(Self.fixMojibake)
        guard !clean.isEmpty, !candidates.isEmpty else { return .notFound }
        let key = OnlineGenreLookup.low(candidates[0]) + "|" + OnlineGenreLookup.low(clean)
        if let v = cache[key] { return Self.decode(v) }
        var failed = false
        for a in candidates {
            if Task.isCancelled { return .failed }
            var r = await deezer(artist: a, title: clean)
            if r == .notFound { r = await artistTop(artist: a, title: clean) }
            if r == .notFound { r = await iTunes(artist: a, title: clean) }
            switch r {
            case .found(let u):
                store(key, u.absoluteString)
                return r
            case .failed: failed = true
            default: break
            }
        }
        if failed { return .failed }
        for a in candidates {
            guard case .some(.some(let artist)) = artists[Self.norm(a)], let photo = artist.photo else { continue }
            store(key, Self.photoPrefix + photo.absoluteString)
            return .artistPhoto(photo)
        }
        store(key, "")
        return .notFound
    }

    private static func decode(_ v: String) -> Result {
        if v.hasPrefix(photoPrefix) {
            return URL(string: String(v.dropFirst(photoPrefix.count))).map { .artistPhoto($0) } ?? .notFound
        }
        return URL(string: v).map { .found($0) } ?? .notFound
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

    // MARK: Matching

    /// Title without "(feat. …)", "[Remix]", "prod. …", "#tag", "slowed + reverb" and similar parts.
    static func cleanTitle(_ s: String) -> String {
        var t = RX(#"[\(\[].*?[\)\]]"#).sub(s, " ")
        t = RX(#"\s(?:prod|feat|ft)\.?\s.*$"#, caseInsensitive: true).sub(t)
        t = RX(#"\s(?:slowed|sped up|speed up)\b.*$"#, caseInsensitive: true).sub(t)
        t = RX(#"\s#\S+"#).sub(t)
        return RX(#"\s+"#).sub(t, " ").trimmed
    }

    /// Text in Windows-1251 that was read as Latin-1 ("Âëàæíûå" → "Влажные").
    static func fixMojibake(_ s: String) -> String {
        let letters = s.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        let latin = s.unicodeScalars.filter { (0xC0...0xFF).contains($0.value) }.count
        // Mostly accented Latin letters: real French or German text has just a few.
        guard latin >= 3, latin * 2 >= letters,
              let bytes = s.data(using: .isoLatin1),
              let fixed = String(data: bytes, encoding: .windowsCP1251) else { return s }
        return fixed
    }

    /// Lowercased letters and digits only, "ё" as "е".
    static func norm(_ s: String) -> String {
        OnlineGenreLookup.low(s).replacingOccurrences(of: "ё", with: "е")
    }

    private static let cyr: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ж": "zh", "з": "z", "и": "i", "й": "y",
        "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
        "ф": "f", "х": "h", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sch", "ъ": "", "ы": "y", "ь": "", "э": "e",
        "ю": "yu", "я": "ya", "і": "i", "ї": "yi", "є": "ye", "ґ": "g",
    ]

    /// `norm` in Latin letters with spelling variants merged: "Пошлая Молли" and "Poshlaja Molli" agree.
    static func skeleton(_ s: String) -> String {
        var t = norm(s).map { cyr[$0] ?? String($0) }.joined()
        for (a, b) in [("kh", "h"), ("ja", "ya"), ("ju", "yu"), ("je", "ye"), ("iy", "y"), ("yy", "y"),
                       ("j", "y"), ("w", "v"), ("ph", "f"), ("ck", "k"), ("x", "ks")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    /// Levenshtein similarity, 0...1.
    static func similarity(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty || !b.isEmpty else { return 1 }
        var prev = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in stride(from: 1, through: b.count, by: 1) {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return 1 - Double(a.isEmpty ? b.count : prev[b.count]) / Double(max(a.count, b.count))
    }

    /// Same name up to case, punctuation, transliteration and (with `fuzzy`) small typos; one may contain the other
    /// if it is at least half as long ("Boulevard Depo & SP4K", but not "Умри" in "Живи, умри, гори, погасни").
    static func same(_ a: String, _ b: String, fuzzy: Bool = true) -> Bool {
        let a = skeleton(a), b = skeleton(b)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        if long.contains(short) && short.count * 2 >= long.count { return true }
        return fuzzy && short.count >= 5 && similarity(a, b) >= 0.85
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

    // MARK: Network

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

    /// Deezer JSON object. Deezer reports errors, such as its rate limit, with status 200.
    private func deezerJSON(_ url: String) async -> [String: Any]? {
        guard let u = URL(string: url) else { return nil }
        for i in 0..<4 {
            if Task.isCancelled { return nil }
            guard case .data(let d) = await http(u),
                  let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard let err = obj["error"] as? [String: Any] else { return obj }
            // Code 4: quota exceeded (50 requests per 5 seconds).
            guard (err["code"] as? Int) == 4 else { return nil }
            try? await Task.sleep(nanoseconds: UInt64(5 + i * 5) * 1_000_000_000)
        }
        return nil
    }

    private static func deezerItem(_ t: [String: Any]) -> Item {
        let album = t["album"] as? [String: Any]
        return ((t["artist"] as? [String: Any])?["name"] as? String ?? "", t["title"] as? String ?? "",
                (album?["cover_xl"] as? String) ?? (album?["cover_big"] as? String))
    }

    /// Strict artist/track search, then plain text search: the strict one often misses Cyrillic names.
    private func deezer(artist: String, title: String) async -> Result {
        let r = await deezerSearch("artist:\"\(artist)\" track:\"\(title)\"", artist: artist, title: title, titleOnly: false)
        guard r == .notFound else { return r }
        return await deezerSearch("\(artist) \(title)", artist: artist, title: title, titleOnly: true)
    }

    private func deezerSearch(_ query: String, artist: String, title: String, titleOnly: Bool) async -> Result {
        guard let obj = await deezerJSON("https://api.deezer.com/search?limit=10&q=" + Self.q(query)) else { return .failed }
        let items = ((obj["data"] as? [[String: Any]]) ?? []).map(Self.deezerItem)
        return Self.match(items, artist: artist, title: title, titleOnly: titleOnly).map { .found($0) } ?? .notFound
    }

    /// The song among the artist's top 100 tracks on Deezer: finds titles that search misses,
    /// such as transliterated ones.
    private func artistTop(artist: String, title: String) async -> Result {
        let key = Self.norm(artist)
        if artists[key] == nil {
            guard let found = await deezerArtist(artist) else { return .failed }
            artists[key] = .some(found)
        }
        guard case .some(.some(let a)) = artists[key] else { return .notFound }
        return a.tracks.first { Self.same(Self.cleanTitle($0.title), title) && $0.cover != nil }
            .flatMap { $0.cover.flatMap(URL.init(string:)) }.map { .found($0) } ?? .notFound
    }

    /// nil on a network error; .some(nil) when Deezer has no artist with this name.
    private func deezerArtist(_ name: String) async -> Artist?? {
        guard let obj = await deezerJSON("https://api.deezer.com/search/artist?limit=5&q=" + Self.q(name)) else { return nil }
        let wanted = Self.skeleton(name)
        guard let a = ((obj["data"] as? [[String: Any]]) ?? []).first(where: { Self.skeleton($0["name"] as? String ?? "") == wanted }),
              let id = a["id"] as? Int else { return .some(nil) }
        // Artists without a photo get a placeholder whose path has an empty image hash.
        let photo = (a["picture_xl"] as? String).flatMap { $0.contains("/artist//") ? nil : URL(string: $0) }
        guard let top = await deezerJSON("https://api.deezer.com/artist/\(id)/top?limit=100") else { return nil }
        return .some(Artist(photo: photo, tracks: ((top["data"] as? [[String: Any]]) ?? []).map(Self.deezerItem)))
    }

    private func iTunes(artist: String, title: String) async -> Result {
        // iTunes allows about 20 requests a minute.
        let wait = 3.0 - Date().timeIntervalSince(lastITunes)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
        lastITunes = Date()
        guard let u = URL(string: "https://itunes.apple.com/search?media=music&entity=song&limit=10&term=" + Self.q("\(artist) \(title)")) else { return .failed }
        switch await http(u) {
        case .notFound: return .notFound
        case .failed: return .failed
        case .data(let d):
            guard let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return .failed }
            let items: [Item] = ((obj["results"] as? [[String: Any]]) ?? []).map { t in
                (t["artistName"] as? String ?? "", t["trackName"] as? String ?? "",
                 (t["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "1000x1000bb"))
            }
            return Self.match(items, artist: artist, title: title, titleOnly: false).map { .found($0) } ?? .notFound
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
            var photo = false
            switch await lookup.cover(candidates: cands, title: title) {
            case .found(let u): coverURL = u
            case .artistPhoto(let u):
                coverURL = u
                photo = true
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
            r.count(op, photo ? .artistPhoto : .coverAdded)
            r.log(LogEntry(operation: op, kind: .changed, path: url.path,
                           message: "\(photo ? "artist photo" : "cover"): \(coverURL.absoluteString)"))
        }
    }
}
