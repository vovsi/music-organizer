import Foundation

public enum OperationKind: String, CaseIterable, Codable, Sendable {
    /// Order matters: names first (artists are needed for genres), duplicates before covers (no work on removed copies), folders last (files move).
    case names, artists, genres, duplicates, covers, folders
}

public enum StepKind: String, Sendable {
    case readingTags, lookingUp, writing, waitingReview, moving, trashing, embeddingCovers
}

public enum LogKind: String, Sendable {
    case changed, skipped, error
}

public struct LogEntry: Identifiable, Sendable {
    public let id = UUID()
    public let operation: OperationKind
    public let kind: LogKind
    public let path: String
    public let message: String
}

/// Stat counters, localized in the UI by raw value.
public enum StatKey: String, CaseIterable, Sendable {
    case unchanged, mapped, library, online, notFound
    case filled, noArtistInName, noTagSupport
    case groups, rewritten
    case moved, foldersCreated, foldersRenamed, moveError
    case trashed, trashError
    case coverAdded, artistPhoto, downloadError
    case manual
    case readError, writeError
}

/// Receives progress from operations. Implementations must be thread-safe.
public protocol OperationReporter: AnyObject, Sendable {
    func begin(_ op: OperationKind, step: StepKind, total: Int)
    func advance(file: URL)
    func count(_ op: OperationKind, _ key: StatKey)
    func log(_ entry: LogEntry)
}

public struct RunOptions: Sendable {
    public var dryRun: Bool
    public var online: Bool
    public var artists: ArtistNormalizerOptions
    public var folders: ArtistFolderOptions
    public var duplicates: DuplicateOptions
    /// Folders whose genres are looked up online first, replacing the current tag.
    public var genreOverride: GenreOverrideOptions

    public init(dryRun: Bool, online: Bool, artists: ArtistNormalizerOptions, folders: ArtistFolderOptions = ArtistFolderOptions(),
                duplicates: DuplicateOptions = DuplicateOptions(), genreOverride: GenreOverrideOptions = GenreOverrideOptions()) {
        self.dryRun = dryRun
        self.online = online
        self.artists = artists
        self.folders = folders
        self.duplicates = duplicates
        self.genreOverride = genreOverride
    }
}

public struct GenreOverrideOptions: Sendable {
    public static let defaultExcluded = "albums"
    /// Library root; empty `sources` = off.
    public var root: URL?
    /// Top-level folders of the root ("" = files in the root itself).
    public var sources: Set<String>

    public init(root: URL? = nil, sources: Set<String> = []) {
        self.root = root
        self.sources = sources
    }

    func contains(_ url: URL) -> Bool {
        guard let root = root?.standardizedFileURL, !sources.isEmpty else { return false }
        return ArtistFolders.source(of: url, root: root).map { sources.contains($0) } ?? false
    }
}

/// Lets the user confirm artist groups; nil = skip writing.
public typealias ArtistReview = @Sendable ([ArtistGroup]) async -> [ArtistGroup]?

/// A song whose genre was not found; the user picks one by ear.
public struct GenreChoice: Identifiable, Hashable, Sendable {
    public let url: URL
    public let artist: String
    public let title: String
    public var genre: String?
    public var id: URL { url }

    public init(url: URL, artist: String, title: String, genre: String? = nil) {
        self.url = url
        self.artist = artist
        self.title = title
        self.genre = genre
    }
}

/// Lets the user pick genres (from the allowed names) for songs without one; nil = skip.
public typealias GenreReview = @Sendable ([GenreChoice], [String]) async -> [GenreChoice]?
