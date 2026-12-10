import Foundation

/// Maps raw genre values to the allowed genres (port of genre_tool.py map_one/map_values).
public struct GenreMapper: Sendable {
    static let splitRX = RX(#"\s*(?:;|/|,|\||\\|\x{0}|／| - )\s*"#)

    let alias: [String: String]
    let keywords: [(String, String)]
    public let ignored: Set<String>

    public init(_ cfg: GenreConfig) {
        var a: [String: String] = [:]
        for g in cfg.genres {
            a[g.name.aliasKey] = g.name
            for s in g.synonyms where !s.trimmed.isEmpty { a[s.aliasKey] = g.name }
        }
        alias = a
        keywords = cfg.keywords.filter { !$0.keyword.trimmed.isEmpty }.map { ($0.keyword.lowercased(), $0.genre) }
        ignored = Set(cfg.ignoredTags.map { $0.trimmed.lowercased() })
    }

    public func mapOne(_ v: String) -> String? {
        let k = v.aliasKey
        if k.isEmpty { return nil }
        if let g = alias[k] { return g }
        return keywords.first { k.contains($0.0) }?.1
    }

    /// First allowed genre among raw values (whole value first, then its parts).
    public func mapValues(_ vals: [String], skipIgnored: Bool = false) -> String? {
        let skip: Set<String> = skipIgnored ? ignored : []
        for v in vals {
            if v.trimmed.isEmpty || skip.contains(v.trimmed.lowercased()) { continue }
            if let g = alias[v.aliasKey] { return g }
            for p in Self.splitRX.split(v) {
                if skip.contains(p.trimmed.lowercased()) { continue }
                if let g = mapOne(p) { return g }
            }
        }
        return nil
    }
}
