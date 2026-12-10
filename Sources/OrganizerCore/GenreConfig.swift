import Foundation

public struct GenreEntry: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var synonyms: [String]

    public init(name: String, synonyms: [String]) {
        self.name = name
        self.synonyms = synonyms
    }
}

/// Fallback rule: if a raw genre contains `keyword`, it maps to `genre`. First match wins.
public struct KeywordRule: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var keyword: String
    public var genre: String

    public init(keyword: String, genre: String) {
        self.keyword = keyword
        self.genre = genre
    }
}

public struct GenreConfig: Codable, Equatable, Sendable {
    public var genres: [GenreEntry]
    public var keywords: [KeywordRule]
    /// Online tags that are not genres (countries, decades...).
    public var ignoredTags: [String]

    public init(genres: [GenreEntry], keywords: [KeywordRule], ignoredTags: [String]) {
        self.genres = genres
        self.keywords = keywords
        self.ignoredTags = ignoredTags
    }

    public var genreNames: [String] { genres.map(\.name) }

    /// Synonyms listed under more than one genre (lowercased).
    public var conflicts: Set<String> {
        var seen: [String: String] = [:]
        var out = Set<String>()
        for g in genres {
            for s in Set(([g.name] + g.synonyms).map(\.aliasKey)) where !s.isEmpty {
                if let other = seen[s], other != g.name { out.insert(s) }
                seen[s] = g.name
            }
        }
        return out
    }

    // MARK: genres.txt format ("Genre: synonym, synonym")

    public static func parseGenresText(_ text: String) -> [GenreEntry] {
        text.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmed
            guard !line.isEmpty, !line.hasPrefix("#"), let colon = line.firstIndex(of: ":") else { return nil }
            let name = String(line[..<colon]).trimmed
            let syn = line[line.index(after: colon)...].split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
            return name.isEmpty ? nil : GenreEntry(name: name, synonyms: syn)
        }
    }

    public func genresText() -> String {
        let header = """
        # Allowed genres. Format: Genre: synonym, synonym, ...
        # Left of the colon is the genre written to tags; right is everything mapped to it (case-insensitive).

        """
        return header + genres.map { "\($0.name): \($0.synonyms.joined(separator: ", "))" }.joined(separator: "\n") + "\n"
    }

    public static let `default` = GenreConfig(
        genres: parseGenresText(DefaultGenres.text),
        keywords: DefaultGenres.keywords.map { KeywordRule(keyword: $0.0, genre: $0.1) },
        ignoredTags: DefaultGenres.ignoredTags
    )
}

/// Persists the config as JSON in Application Support.
public enum GenreConfigStore {
    public static var url: URL { AppPaths.support.appendingPathComponent("genres.json") }

    public static func load() -> GenreConfig {
        guard let data = try? Data(contentsOf: url),
              let cfg = try? JSONDecoder().decode(GenreConfig.self, from: data) else { return .default }
        return cfg
    }

    public static func save(_ cfg: GenreConfig) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try enc.encode(cfg).write(to: url, options: .atomic)
    }
}

public enum AppPaths {
    public static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MusicOrganizer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
