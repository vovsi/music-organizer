import Foundation

public enum Operations {

    // MARK: 1. Artist/title from file name (name_tool.py)

    public static func fillNames(files: [URL], options: RunOptions, reporter r: OperationReporter) async {
        let op = OperationKind.names
        r.begin(op, step: .writing, total: files.count)
        for url in files {
            if Task.isCancelled { return }
            r.advance(file: url)
            func skip(_ key: StatKey, _ msg: String, _ kind: LogKind = .skipped) {
                r.count(op, key)
                r.log(LogEntry(operation: op, kind: kind, path: url.path, message: msg))
            }
            let isRawAAC = url.pathExtension.lowercased() == "aac"
            let tags: TagFile
            do { tags = try TagFile(url: url) } catch {
                if isRawAAC {
                    if NameParser.parse(fileName: url.lastPathComponent) != nil {
                        skip(.noTagSupport, "raw .aac cannot store tags (convert to .m4a)")
                    }
                } else {
                    skip(.readError, "read error: \(error.localizedDescription)", .error)
                }
                continue
            }
            let artist = tags.first(TagKey.artist), title = tags.first(TagKey.title)
            if !NameParser.isEmptyArtist(artist) {
                r.count(op, .unchanged)
                continue
            }
            guard let parsed = NameParser.parse(fileName: url.lastPathComponent) else {
                skip(.noArtistInName, "no \"Artist - Title\" in file name")
                continue
            }
            var titleOut: String?
            if let t = title, !t.trimmed.isEmpty {
                let stripped = NameParser.stripArtist(title: t, artist: parsed.artist)
                titleOut = stripped == t ? nil : stripped
            } else {
                titleOut = parsed.title
            }
            if !options.dryRun {
                tags.set(TagKey.artist, [parsed.artist])
                if let t = titleOut { tags.set(TagKey.title, [t]) }
                do { try tags.save() } catch {
                    skip(.writeError, "write error: \(error.localizedDescription)", .error)
                    continue
                }
            }
            r.count(op, .filled)
            r.log(LogEntry(operation: op, kind: .changed, path: url.path,
                           message: "\(parsed.artist) — \(titleOut ?? "(title kept)")"))
        }
    }

    // MARK: 2. One spelling per artist

    public static func normalizeArtists(files: [URL], options: RunOptions, reporter r: OperationReporter,
                                        review: ArtistReview) async {
        let op = OperationKind.artists
        struct Rec { let url: URL; let artist: [String]; let albumArtist: [String] }

        r.begin(op, step: .readingTags, total: files.count)
        var recs: [Rec] = []
        var occurrences: [String: Int] = [:]
        for url in files {
            if Task.isCancelled { return }
            r.advance(file: url)
            guard let tags = try? TagFile(url: url) else { continue }
            let rec = Rec(url: url, artist: tags.values(TagKey.artist), albumArtist: tags.values(TagKey.albumArtist))
            for v in rec.artist + rec.albumArtist {
                for n in ArtistNormalizer.names(in: v) { occurrences[n, default: 0] += 1 }
            }
            recs.append(rec)
        }

        let found = ArtistNormalizer.groups(occurrences: occurrences, options: options.artists)
        for _ in found { r.count(op, .groups) }
        if found.isEmpty { return }

        r.begin(op, step: .waitingReview, total: 0)
        guard let confirmed = await review(found), !Task.isCancelled else { return }
        let mapping = ArtistNormalizer.mapping(for: confirmed)
        if mapping.isEmpty { return }

        let changed = recs.filter { rec in
            (rec.artist + rec.albumArtist).contains { ArtistNormalizer.rewrite($0, mapping: mapping) != $0 }
        }
        r.begin(op, step: .writing, total: changed.count)
        for rec in changed {
            if Task.isCancelled { return }
            r.advance(file: rec.url)
            let newArtist = rec.artist.map { ArtistNormalizer.rewrite($0, mapping: mapping) }
            let newAlbumArtist = rec.albumArtist.map { ArtistNormalizer.rewrite($0, mapping: mapping) }
            if !options.dryRun {
                do {
                    let tags = try TagFile(url: rec.url)
                    if newArtist != rec.artist { tags.set(TagKey.artist, newArtist) }
                    if newAlbumArtist != rec.albumArtist { tags.set(TagKey.albumArtist, newAlbumArtist) }
                    try tags.save()
                } catch {
                    r.count(op, .writeError)
                    r.log(LogEntry(operation: op, kind: .error, path: rec.url.path, message: "write error: \(error.localizedDescription)"))
                    continue
                }
            }
            r.count(op, .rewritten)
            let before = (rec.artist + rec.albumArtist).joined(separator: "; ")
            let after = (newArtist + newAlbumArtist).joined(separator: "; ")
            r.log(LogEntry(operation: op, kind: .changed, path: rec.url.path, message: "\(before) → \(after)"))
        }
    }

    // MARK: 3. Allowed genres (genre_tool.py)

    public static func formatGenres(files: [URL], config: GenreConfig, options: RunOptions,
                                    reporter r: OperationReporter, lookup: OnlineGenreLookup?,
                                    review: GenreReview? = nil) async {
        let op = OperationKind.genres
        let mapper = GenreMapper(config)
        struct Rec { let url: URL; let readable: Bool; let vals: [String]; let genre: String?; let cands: [String]; let title: String }

        r.begin(op, step: .readingTags, total: files.count)
        var recs: [Rec] = []
        var byArtist: [String: [(genre: String, count: Int)]] = [:]
        for url in files {
            if Task.isCancelled { return }
            r.advance(file: url)
            guard let tags = try? TagFile(url: url) else {
                recs.append(Rec(url: url, readable: false, vals: [], genre: nil, cands: [], title: ""))
                continue
            }
            let vals = tags.values(TagKey.genre)
            let artist = tags.first(TagKey.artist) ?? tags.first(TagKey.albumArtist)
            let g = mapper.mapValues(vals)
            let cands = NameParser.artistCandidates(fileName: url.lastPathComponent, artist: artist)
            if let g {
                for a in cands {
                    let k = a.lowercased()
                    var list = byArtist[k] ?? []
                    if let i = list.firstIndex(where: { $0.genre == g }) { list[i].count += 1 } else { list.append((g, 1)) }
                    byArtist[k] = list
                }
            }
            recs.append(Rec(url: url, readable: true, vals: vals, genre: g, cands: cands,
                            title: NameParser.titleOf(fileName: url.lastPathComponent, title: tags.first(TagKey.title))))
        }

        r.begin(op, step: options.online ? .lookingUp : .writing, total: recs.count)
        defer { lookup?.saveCache() }
        var missing: [GenreChoice] = []
        for rec in recs {
            if Task.isCancelled { return }
            r.advance(file: rec.url)
            guard rec.readable else {
                r.count(op, .readError)
                r.log(LogEntry(operation: op, kind: .error, path: rec.url.path, message: "unsupported or unreadable file"))
                continue
            }
            var g = rec.genre
            var src = StatKey.mapped
            // Override: the online genre wins over the current tag; the usual chain is the fallback.
            var triedOnline = false
            if options.online, let lookup, !rec.cands.isEmpty, options.genreOverride.contains(rec.url) {
                triedOnline = true
                if let found = await lookup.genre(candidates: rec.cands, title: rec.title, mapper: mapper) {
                    g = found
                    src = .online
                }
            }
            if g == nil {
                src = .library
                for a in rec.cands {
                    // Most common genre among the artist's tracks; first seen wins a tie.
                    if let best = byArtist[a.lowercased()]?.reduce(nil as (genre: String, count: Int)?, { acc, x in
                        acc == nil || x.count > acc!.count ? x : acc
                    }) {
                        g = best.genre
                        break
                    }
                }
            }
            if g == nil, !triedOnline, options.online, let lookup, !rec.cands.isEmpty {
                src = .online
                g = await lookup.genre(candidates: rec.cands, title: rec.title, mapper: mapper)
            }
            if g == nil {
                src = .notFound
                missing.append(GenreChoice(url: rec.url, artist: rec.cands.first ?? "", title: rec.title))
            }
            if rec.vals == (g.map { [$0] } ?? []) {
                r.count(op, .unchanged)
                if src == .notFound {
                    r.log(LogEntry(operation: op, kind: .skipped, path: rec.url.path, message: "genre not found"))
                }
                continue
            }
            if !options.dryRun {
                do {
                    let tags = try TagFile(url: rec.url)
                    tags.set(TagKey.genre, g.map { [$0] } ?? [])
                    try tags.save()
                } catch {
                    r.count(op, .writeError)
                    r.log(LogEntry(operation: op, kind: .error, path: rec.url.path, message: "write error: \(error.localizedDescription)"))
                    continue
                }
            }
            r.count(op, src)
            let before = rec.vals.isEmpty ? "∅" : rec.vals.joined(separator: "; ")
            if let g {
                r.log(LogEntry(operation: op, kind: .changed, path: rec.url.path, message: "\(before) → \(g) [\(src.rawValue)]"))
            } else {
                r.log(LogEntry(operation: op, kind: .skipped, path: rec.url.path, message: "genre not found, removed: \(before)"))
            }
        }

        // Songs still without a genre: the user listens and picks one.
        guard !options.dryRun, !missing.isEmpty, let review, !Task.isCancelled,
              let picked = await review(missing, config.genreNames) else { return }
        for c in picked {
            guard let g = c.genre else { continue }
            do {
                let tags = try TagFile(url: c.url)
                tags.set(TagKey.genre, [g])
                try tags.save()
            } catch {
                r.count(op, .writeError)
                r.log(LogEntry(operation: op, kind: .error, path: c.url.path, message: "write error: \(error.localizedDescription)"))
                continue
            }
            r.count(op, .manual)
            r.log(LogEntry(operation: op, kind: .changed, path: c.url.path, message: "∅ → \(g) [manual]"))
        }
    }
}
