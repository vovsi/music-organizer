import Foundation

/// Genre lookup by artist: MusicBrainz, then Deezer. Results are cached on disk.
/// Not thread-safe: use from one task at a time.
public final class OnlineGenreLookup: @unchecked Sendable {
    static let userAgent = "MusicOrganizer/1.0 ( https://github.com/vovsi/music-organizer )"

    private enum Fetch {
        case json(Any), notFound, failed

        var isNotFound: Bool {
            if case .notFound = self { return true }
            return false
        }
    }

    private var cache: [String: [String]]
    private var lastMB = Date.distantPast
    private var dirty = 0
    private let cacheURL: URL
    private let session: URLSession

    public init(cacheURL: URL = AppPaths.support.appendingPathComponent("genre_cache.json")) {
        self.cacheURL = cacheURL
        cache = (try? JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: cacheURL))) ?? [:]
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
        try? FileManager.default.removeItem(at: AppPaths.support.appendingPathComponent("genre_cache.json"))
    }

    /// First allowed genre found online for the artist candidates.
    public func genre(candidates: [String], title: String, mapper: GenreMapper) async -> String? {
        for a in candidates {
            if Task.isCancelled { return nil }
            if let raw = await cached("mb:" + a, { await self.musicBrainz(a) }),
               let g = mapper.mapValues(raw, skipIgnored: true) { return g }
            if let raw = await cached("dz:\(a)|\(title)", { await self.deezer(artist: a, title: title) }),
               let g = mapper.mapValues(raw, skipIgnored: true) { return g }
        }
        return nil
    }

    /// nil from the loader = network failure: not cached, retried next time.
    private func cached(_ key: String, _ load: () async -> [String]?) async -> [String]? {
        if let v = cache[key] { return v }
        guard let v = await load() else { return nil }
        cache[key] = v
        dirty += 1
        if dirty >= 20 { saveCache() }
        return v
    }

    private func http(_ url: String) async -> Fetch {
        guard let u = URL(string: url) else { return .failed }
        var req = URLRequest(url: u)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for i in 0..<3 {
            if Task.isCancelled { return .failed }
            if let (data, resp) = try? await session.data(for: req), let http = resp as? HTTPURLResponse {
                if http.statusCode == 404 { return .notFound }
                if http.statusCode == 200, let json = try? JSONSerialization.jsonObject(with: data) { return .json(json) }
            }
            try? await Task.sleep(nanoseconds: UInt64(2 + i * 3) * 1_000_000_000)
        }
        return .failed
    }

    private func mb(_ url: String) async -> Fetch {
        let wait = 1.1 - Date().timeIntervalSince(lastMB)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
        lastMB = Date()
        return await http(url)
    }

    static func low(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" }.map(Character.init))
    }

    private static func q(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    private func musicBrainz(_ artist: String) async -> [String]? {
        let name = RX(#"^(?:dj|группа|гр\.)\s+"#, caseInsensitive: true).sub(artist)
        let r = await mb("https://musicbrainz.org/ws/2/artist/?limit=5&fmt=json&query=" + Self.q("artist:\"\(name)\""))
        guard case .json(let json) = r else { return r.isNotFound ? [] : nil }
        let artists = (json as? [String: Any])?["artists"] as? [[String: Any]] ?? []
        for a in artists {
            let names = [a["name"] as? String ?? ""] + ((a["aliases"] as? [[String: Any]]) ?? []).map { $0["name"] as? String ?? "" }
            guard (a["score"] as? Int ?? 0) >= 90, names.contains(where: { Self.low($0) == Self.low(name) }),
                  let id = a["id"] as? String else { continue }
            let d = await mb("https://musicbrainz.org/ws/2/artist/\(id)?inc=genres+tags&fmt=json")
            guard case .json(let dj) = d, let dict = dj as? [String: Any] else { return d.isNotFound ? [] : nil }
            var list = (dict["genres"] as? [[String: Any]]) ?? []
            if list.isEmpty { list = (dict["tags"] as? [[String: Any]]) ?? [] }
            list.sort { ($0["count"] as? Int ?? 0) > ($1["count"] as? Int ?? 0) }
            return list.prefix(5).compactMap { $0["name"] as? String }
        }
        return []
    }

    private func deezer(artist: String, title: String) async -> [String]? {
        func same(_ a: String, _ b: String) -> Bool {
            let a = Self.low(a), b = Self.low(b)
            return !a.isEmpty && !b.isEmpty && (a == b || a.contains(b) || b.contains(a))
        }
        let clean = RX(#"\s+"#).sub(RX(#"[\(\[].*?[\)\]]"#).sub(title, " "), " ").trimmed
        var seen = Set<Int>()
        var failed = false
        for query in (clean.isEmpty ? [] : ["\(artist) \(clean)"]) + [artist] {
            let r = await http("https://api.deezer.com/search?limit=10&q=" + Self.q(query))
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard case .json(let json) = r else { failed = failed || !r.isNotFound; continue }
            for t in ((json as? [String: Any])?["data"] as? [[String: Any]]) ?? [] {
                let name = (t["artist"] as? [String: Any])?["name"] as? String ?? ""
                guard let albumID = (t["album"] as? [String: Any])?["id"] as? Int,
                      same(name, artist), !seen.contains(albumID) else { continue }
                seen.insert(albumID)
                if seen.count > 4 { return [] }
                let al = await http("https://api.deezer.com/album/\(albumID)")
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard case .json(let aj) = al else { continue }
                let g = (((aj as? [String: Any])?["genres"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
                if !g.isEmpty { return g.compactMap { $0["name"] as? String } }
            }
        }
        return failed ? nil : []
    }
}
