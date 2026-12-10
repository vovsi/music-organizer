import Foundation

/// "Artist - Title.ext" parsing (port of name_tool.py).
public enum NameParser {
    static let sep = RX(#"\s+(?:-{1,2}|–|—)\s+"#)
    static let trackNo = RX(#"^\d{1,3}\s*(?:[-–—.)_]\s*)+"#)
    static let leadingNo = RX(#"^\d{1,3}\s*(?:[-–—.)_]\s*)*"#)
    static let site = #"(?:www\.)?[\w-]+\.(?:ru|net|com|org|vip|me|cc|biz|info|su|io|top|fm|tv|to|club|pro)\b"#
    static let siteJunk = RX(#"\s*[\(\[][^\)\]]*"# + site + #"[^\)\]]*[\)\]]|^"# + site + #"\s*-\s*|\s+"# + site + "$", caseInsensitive: true)
    static let hashtag = RX(#"\s*\[#[^\]]*\]"#)
    static let spaces = RX(#"\s+"#)
    static let substitutions = ["꞉": ":", "∶": ":", "：": ":", "∕": "/", "／": "/"]

    public static let placeholders: Set<String> = [
        "various", "various artists", "va", "unknown", "unknown artist", "artist",
        "неизвестный исполнитель", "неизвестен", "сборник",
    ]

    public static func clean(_ input: String) -> String {
        var s = input
        for (k, v) in substitutions { s = s.replacingOccurrences(of: k, with: v) }
        s = hashtag.sub(s)
        s = siteJunk.sub(s)
        if s.hasPrefix("["), s.hasSuffix("]"), s.filter({ $0 == "[" }).count == 1 {
            s = String(s.dropFirst().dropLast())
        }
        return spaces.sub(s, " ").strip(" ;,")
    }

    /// (artist, title) from a file name, or nil.
    public static func parse(fileName: String) -> (artist: String, title: String)? {
        let stem = (fileName as NSString).deletingPathExtension
        var base = clean(stem.nfc)
        if trackNo.search(base), sep.search(trackNo.sub(base)) {
            base = trackNo.sub(base)
        }
        var parts = sep.split(base, maxSplit: 1)
        guard parts.count == 2 else { return nil }
        // "Compilation 2006 - 027 Artist - Title"
        let rest = leadingNo.sub(parts[1])
        if rest != parts[1], sep.search(rest) {
            parts = sep.split(rest, maxSplit: 1)
        }
        if let r = parts[0].range(of: " | ", options: .backwards) {  // "Хиты 2007 | Artist"
            parts[0] = String(parts[0][r.upperBound...])
        }
        let artist = clean(parts[0]), title = clean(parts[1])
        if artist.isEmpty || title.isEmpty || artist.allSatisfy(\.isNumber) { return nil }
        return (artist, stripArtist(title: title, artist: artist))
    }

    /// "Artist - Song" -> "Song" when the title repeats the artist.
    public static func stripArtist(title: String, artist: String) -> String {
        let t = clean(title.nfc)
        let parts = sep.split(t, maxSplit: 1)
        if parts.count == 2, parts[0].lowercased() == artist.lowercased() { return parts[1] }
        return t
    }

    public static func isEmptyArtist(_ v: String?) -> Bool {
        guard let v = v?.trimmed, !v.isEmpty else { return true }
        return placeholders.contains(v.lowercased())
    }

    // MARK: helpers shared with the genre lookup

    static let fileSeps = [" - ", " — ", " – ", " -- "]
    static let feat = RX(#"\s+(?:feat\.?|ft\.?|featuring|при уч\.?|x|vs\.?|&|и|with)\s+|\s*[,;/]\s*"#, caseInsensitive: true)

    /// Artist names to search by: full artist and its first part before "feat." etc.
    public static func artistCandidates(fileName: String, artist: String?) -> [String] {
        var a = (artist ?? "").nfc.trimmed
        if a.isEmpty {
            let b = RX(#"^\d+[\s.\-_]+"#).sub((fileName as NSString).deletingPathExtension.nfc)
            if let s = fileSeps.first(where: { b.contains($0) }) {
                a = b.components(separatedBy: s)[0]
            }
        }
        if a.isEmpty { return [] }
        let first = feat.split(a)[0].trimmed
        var out: [String] = []
        for x in [a, first] where !x.isEmpty && !out.contains(x) { out.append(x) }
        return out
    }

    public static func titleOf(fileName: String, title: String?) -> String {
        if let t = title, !t.isEmpty { return t.nfc }
        let b = (fileName as NSString).deletingPathExtension.nfc
        if let s = fileSeps.first(where: { b.contains($0) }), let r = b.range(of: s) {
            return String(b[r.upperBound...])
        }
        return b
    }
}
