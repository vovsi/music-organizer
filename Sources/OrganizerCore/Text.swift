import Foundation

/// Thin NSRegularExpression wrapper with Python-like helpers.
public struct RX {
    let re: NSRegularExpression

    public init(_ pattern: String, caseInsensitive: Bool = false) {
        // Patterns are compile-time constants; a failure here is a programming error.
        re = try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private func range(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }

    public func search(_ s: String) -> Bool {
        re.firstMatch(in: s, range: range(s)) != nil
    }

    public func sub(_ s: String, _ template: String = "") -> String {
        re.stringByReplacingMatches(in: s, range: range(s), withTemplate: NSRegularExpression.escapedTemplate(for: template))
    }

    /// Python `re.split(pattern, s, maxsplit)` for patterns without capturing groups.
    public func split(_ s: String, maxSplit: Int = 0) -> [String] {
        var out: [String] = []
        var last = s.startIndex
        for m in re.matches(in: s, range: range(s)) {
            if maxSplit > 0 && out.count >= maxSplit { break }
            guard let r = Range(m.range, in: s), !r.isEmpty || r.lowerBound != last else { continue }
            out.append(String(s[last..<r.lowerBound]))
            last = r.upperBound
        }
        out.append(String(s[last...]))
        return out
    }

    /// Splits keeping the separators: [(text, isSeparator)].
    public func tokenize(_ s: String) -> [(text: String, isSeparator: Bool)] {
        var out: [(String, Bool)] = []
        var last = s.startIndex
        for m in re.matches(in: s, range: range(s)) {
            guard let r = Range(m.range, in: s), !r.isEmpty else { continue }
            if last < r.lowerBound { out.append((String(s[last..<r.lowerBound]), false)) }
            out.append((String(s[r]), true))
            last = r.upperBound
        }
        if last < s.endIndex { out.append((String(s[last...]), false)) }
        return out
    }
}

public extension String {
    var nfc: String { precomposedStringWithCanonicalMapping }

    /// Python `str.strip(chars)`.
    func strip(_ chars: String) -> String {
        trimmingCharacters(in: CharacterSet(charactersIn: chars))
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Lowercased, whitespace collapsed — lookup key for genre aliases.
    var aliasKey: String {
        nfc.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmed.lowercased()
    }
}

public enum AudioFiles {
    public static let extensions: Set<String> = ["flac", "m4a", "mp3", "ogg", "opus", "wav", "aac", "aiff", "wma"]

    /// All audio files under root (recursive), AppleDouble "._" files skipped, sorted by path.
    public static func scan(_ root: URL) -> [URL] {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsPackageDescendants]) else {
            return []
        }
        var out: [URL] = []
        for case let url as URL in en {
            let name = url.lastPathComponent
            if name.hasPrefix("._") || !extensions.contains(url.pathExtension.lowercased()) { continue }
            out.append(url)
        }
        return out.sorted { $0.path < $1.path }
    }
}
