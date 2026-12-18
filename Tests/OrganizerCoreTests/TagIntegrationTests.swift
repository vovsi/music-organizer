import Foundation
import Testing
@testable import OrganizerCore

/// Writes real files (converted with afconvert) and runs the operations on them.
@Suite struct TagIntegrationTests {
    let dir: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("mo-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// 0.2 s of silence, 16-bit mono 44.1 kHz.
    func makeWAV(_ url: URL) throws {
        let samples = 8820
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2))
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(44100); u32(88200); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2))
        d.append(Data(count: samples * 2))
        try d.write(to: url)
    }

    func make(_ name: String) throws -> URL {
        let wav = dir.appendingPathComponent(UUID().uuidString + ".wav")
        try makeWAV(wav)
        let out = dir.appendingPathComponent(name)
        let ext = out.pathExtension
        if ext == "wav" {
            try FileManager.default.moveItem(at: wav, to: out)
            return out
        }
        let args: [String] = switch ext {
        case "m4a": ["-f", "m4af", "-d", "aac"]
        case "flac": ["-f", "flac", "-d", "flac"]
        default: ["-f", "AIFF", "-d", "BEI16"]
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
        p.arguments = args + [wav.path, out.path]
        try p.run()
        p.waitUntilExit()
        try FileManager.default.removeItem(at: wav)
        return out
    }

    final class Collector: OperationReporter, @unchecked Sendable {
        var stats: [StatKey: Int] = [:]
        var entries: [LogEntry] = []
        func begin(_ op: OperationKind, step: StepKind, total: Int) {}
        func advance(file: URL) {}
        func count(_ op: OperationKind, _ key: StatKey) { stats[key, default: 0] += 1 }
        func log(_ entry: LogEntry) { entries.append(entry) }
    }

    @Test(arguments: ["m4a", "flac", "aiff", "wav"])
    func roundTrip(ext: String) throws {
        let url = try make("t.\(ext)")
        let t = try TagFile(url: url)
        t.set(TagKey.artist, ["Кино"])
        t.set(TagKey.genre, ["Rock"])
        try t.save()
        // Saved data is on disk while the first handle is still open.
        #expect(try TagFile(url: url).values(TagKey.genre) == ["Rock"])
        do {
            let r = try TagFile(url: url)
            #expect(r.first(TagKey.artist) == "Кино")
            #expect(r.values(TagKey.genre) == ["Rock"])
            r.set(TagKey.genre, [])
            try r.save()
        }
        #expect(try TagFile(url: url).values(TagKey.genre).isEmpty)
    }

    @Test(arguments: ["m4a", "flac", "aiff", "wav"])
    func coverRoundTrip(ext: String) throws {
        let url = try make("c.\(ext)")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + Array(repeating: UInt8(7), count: 64) + [0xFF, 0xD9])
        #expect(CoverLookup.mimeType(jpeg) == "image/jpeg")
        do {
            let t = try TagFile(url: url)
            #expect(t.pictureCount == 0)
            t.set(TagKey.artist, ["Кино"])
            #expect(t.setFrontCover(jpeg, mimeType: "image/jpeg"))
            try t.save()
        }
        let r = try TagFile(url: url)
        #expect(r.pictureCount == 1)
        #expect(r.first(TagKey.artist) == "Кино")
        // Later tag writes keep the cover.
        r.set(TagKey.genre, ["Rock"])
        try r.save()
        #expect(try TagFile(url: url).pictureCount == 1)
    }

    /// MP3 cannot be encoded locally: set MO_SAMPLE_MP3 to any mp3 file (it is copied, not modified).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MO_SAMPLE_MP3"] != nil))
    func mp3RoundTrip() throws {
        let url = dir.appendingPathComponent("s.mp3")
        try FileManager.default.copyItem(atPath: ProcessInfo.processInfo.environment["MO_SAMPLE_MP3"]!, toPath: url.path)
        let t = try TagFile(url: url)
        t.set(TagKey.artist, ["Гражданская Оборона"])
        t.set(TagKey.genre, ["Punk"])
        try t.save()
        let r = try TagFile(url: url)
        #expect(r.first(TagKey.artist) == "Гражданская Оборона")
        #expect(r.values(TagKey.genre) == ["Punk"])
    }

    @Test func pipeline() async throws {
        let a = try make("10age - Пушка.m4a")
        let b = try make("10AGE - Вредина.flac")
        let c = try make("10AGE - Нету интереса.m4a")
        let other = try make("Kizaru - Money Long.flac")
        do {
            let t = try TagFile(url: c)
            t.set(TagKey.artist, ["10AGE"])
            t.set(TagKey.genre, ["Russian Rap"])
            try t.save()
        }
        do {
            let t = try TagFile(url: other)
            t.set(TagKey.genre, ["weird stuff"])
            try t.save()
        }
        let files = AudioFiles.scan(dir)
        #expect(files.count == 4)
        let opts = RunOptions(dryRun: false, online: false, artists: .init())
        let r = Collector()

        await Operations.fillNames(files: files, options: opts, reporter: r)
        #expect(r.stats[.filled] == 3)
        #expect(try TagFile(url: a).first(TagKey.title) == "Пушка")

        await Operations.normalizeArtists(files: files, options: opts, reporter: r) { groups in
            #expect(groups.map(\.canonical) == ["10AGE"])
            return groups
        }
        #expect(try TagFile(url: a).first(TagKey.artist) == "10AGE")

        await Operations.formatGenres(files: files, config: .default, options: opts, reporter: r, lookup: nil)
        #expect(try TagFile(url: c).values(TagKey.genre) == ["Hip-Hop"])
        #expect(try TagFile(url: a).values(TagKey.genre) == ["Hip-Hop"])  // from the artist's other track
        #expect(try TagFile(url: b).values(TagKey.genre) == ["Hip-Hop"])
        #expect(try TagFile(url: other).values(TagKey.genre).isEmpty)       // unknown genre removed
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func artistFolders() async throws {
        let fm = FileManager.default
        for sub in ["new/sub", "albums", "artists/a"] {
            try fm.createDirectory(at: dir.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        for name in ["new/A - x.wav", "new/sub/A feat. B - y.wav", "C feat. A - z.wav", "new/D - w.wav",
                     "albums/A - q.wav", "artists/a/A - old.wav"] {
            try makeWAV(dir.appendingPathComponent(name))
        }
        let files = AudioFiles.scan(dir)
        let opts = RunOptions(dryRun: false, online: false, artists: .init(),
                              folders: ArtistFolderOptions(root: dir, sources: ["new", "artists", ""], minTracks: 4))
        let r = Collector()
        await Operations.organizeArtistFolders(files: files, options: opts, reporter: r)

        let target = dir.appendingPathComponent("artists/A, B, C")
        #expect(Set(try fm.contentsOfDirectory(atPath: target.path))
                == ["A - x.wav", "A feat. B - y.wav", "C feat. A - z.wav", "A - old.wav"])
        #expect(!fm.fileExists(atPath: dir.appendingPathComponent("artists/a").path))
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("albums/A - q.wav").path))
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("new/D - w.wav").path))
        #expect(!fm.fileExists(atPath: dir.appendingPathComponent("new/sub").path))  // emptied subfolder removed
        #expect(r.stats[.moved] == 3)
        #expect(r.stats[.foldersRenamed] == 1)
        try? fm.removeItem(at: dir)
    }

    @Test func duplicates() async throws {
        let fm = FileManager.default
        for sub in ["new", "albums"] {
            try fm.createDirectory(at: dir.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        for name in ["new/A - x.wav", "new/A - x (2).wav", "new/A feat. B - y.wav", "new/B, A - Y.wav",
                     "new/A - z.wav", "albums/A - x.wav"] {
            try makeWAV(dir.appendingPathComponent(name))
        }
        let flac = try make("new/a - X.flac")
        let files = AudioFiles.scan(dir)
        let opts = RunOptions(dryRun: false, online: false, artists: .init(),
                              duplicates: DuplicateOptions(root: dir, sources: ["new"]))
        let r = Collector()
        await Operations.removeDuplicates(files: files, options: opts, reporter: r)

        let left = Set(try fm.contentsOfDirectory(atPath: dir.appendingPathComponent("new").path))
        #expect(left.contains(flac.lastPathComponent))                       // lossless kept
        #expect(!left.contains("A - x.wav") && !left.contains("A - x (2).wav"))
        #expect(left.contains("A - z.wav"))
        #expect(left.contains("A feat. B - y.wav") != left.contains("B, A - Y.wav"))  // one of the feat copies kept
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("albums/A - x.wav").path))  // unchecked folder untouched
        #expect(r.stats[.groups] == 2)
        #expect(r.stats[.trashed] == 3)
        try? fm.removeItem(at: dir)
    }
}
