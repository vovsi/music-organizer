import Foundation

public struct ArtistVariant: Hashable, Sendable {
    public var name: String
    public var count: Int
}

/// Spellings of one artist that should be written the same way.
public struct ArtistGroup: Identifiable, Hashable, Sendable {
    public var id: String
    public var variants: [ArtistVariant]
    public var canonical: String
    public var included: Bool
    /// Merged by a near-match (typo), not by an exact normalized key.
    public var isFuzzy: Bool

    public var total: Int { variants.reduce(0) { $0 + $1.count } }
}

public struct ArtistNormalizerOptions: Sendable {
    public var transliterate: Bool
    public var fuzzy: Bool

    public init(transliterate: Bool = false, fuzzy: Bool = false) {
        self.transliterate = transliterate
        self.fuzzy = fuzzy
    }
}

/// Finds spellings like "10AGE" / "10age" / "10 age" and rewrites them to one name.
public enum ArtistNormalizer {
    /// Splits "A feat. B & C" into names; "/" is kept inside names (AC/DC).
    static let separator = RX(#"\s+(?:feat\.?|ft\.?|featuring|при уч\.?|vs\.?|x|&|и|with)\s+|\s*[,;]\s*"#, caseInsensitive: true)

    public static func names(in value: String) -> [String] {
        separator.tokenize(value.trimmed).filter { !$0.isSeparator }.map { $0.text.trimmed }.filter { !$0.isEmpty }
    }

    /// Comparison key: case, diacritics, spaces and punctuation ignored.
    public static func key(_ name: String, transliterate: Bool) -> String {
        var s = name.nfc.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        if transliterate, let t = s.applyingTransform(StringTransform("Any-Latin; Latin-ASCII; Lower"), reverse: false) {
            s = t
        }
        let k = String(s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
        return k.isEmpty ? name.lowercased() : k
    }

    /// Groups with at least two different spellings. `occurrences`: spelling -> number of tags using it.
    public static func groups(occurrences: [String: Int], options: ArtistNormalizerOptions) -> [ArtistGroup] {
        var byKey: [String: [String]] = [:]
        for name in occurrences.keys {
            byKey[key(name, transliterate: options.transliterate), default: []].append(name)
        }

        // Union keys that differ by one edit (symmetric-delete index).
        var parent = Dictionary(uniqueKeysWithValues: byKey.keys.map { ($0, $0) })
        func find(_ k: String) -> String {
            var k = k
            while let p = parent[k], p != k { parent[k] = parent[p]; k = p }
            return k
        }
        if options.fuzzy {
            var index: [String: [String]] = [:]
            for k in byKey.keys where k.count >= 5 {
                let chars = Array(k)
                var variants: Set<String> = [k]
                for i in chars.indices {
                    var c = chars
                    c.remove(at: i)
                    variants.insert(String(c))
                }
                for v in variants { index[v, default: []].append(k) }
            }
            for keys in index.values where keys.count > 1 {
                for k in keys.dropFirst() {
                    let a = find(keys[0]), b = find(k)
                    if a != b { parent[b] = a }
                }
            }
        }

        var clusters: [String: [String]] = [:]
        for k in byKey.keys { clusters[find(k), default: []].append(k) }

        var out: [ArtistGroup] = []
        for (root, keys) in clusters {
            let names = keys.flatMap { byKey[$0]! }
            guard names.count > 1 else { continue }
            let variants = names.map { ArtistVariant(name: $0, count: occurrences[$0] ?? 0) }
                .sorted { preferred($0, over: $1) }
            out.append(ArtistGroup(id: root, variants: variants, canonical: variants[0].name,
                                   included: keys.count == 1, isFuzzy: keys.count > 1))
        }
        return out.sorted { $0.canonical.localizedCaseInsensitiveCompare($1.canonical) == .orderedAscending }
    }

    /// Most used spelling wins; on a tie, one with capitals ("10AGE" over "10age").
    static func preferred(_ a: ArtistVariant, over b: ArtistVariant) -> Bool {
        if a.count != b.count { return a.count > b.count }
        let au = a.name != a.name.lowercased(), bu = b.name != b.name.lowercased()
        if au != bu { return au }
        return a.name < b.name
    }

    /// Spelling -> canonical name for the included groups.
    public static func mapping(for groups: [ArtistGroup]) -> [String: String] {
        var m: [String: String] = [:]
        for g in groups where g.included {
            let canonical = g.canonical.trimmed
            guard !canonical.isEmpty else { continue }
            for v in g.variants where v.name != canonical { m[v.name] = canonical }
        }
        return m
    }

    /// Rewrites every name inside a tag value, keeping "feat." etc. as they are.
    public static func rewrite(_ value: String, mapping: [String: String]) -> String {
        separator.tokenize(value.trimmed).map { t in
            if t.isSeparator { return t.text }
            return mapping[t.text.trimmed] ?? t.text
        }.joined()
    }
}
