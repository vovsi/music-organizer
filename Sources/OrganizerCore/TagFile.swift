import Foundation
import TagBridge

public enum TagKey {
    public static let artist = "ARTIST"
    public static let albumArtist = "ALBUMARTIST"
    public static let title = "TITLE"
    public static let genre = "GENRE"
}

public enum TagError: Error, LocalizedError {
    case unsupported
    case saveFailed

    public var errorDescription: String? {
        switch self {
        case .unsupported: return "unsupported or unreadable file"
        case .saveFailed: return "tags could not be saved"
        }
    }
}

/// Audio file tags via TagLib (mp3, m4a, flac, ogg, opus, wav, aiff, wma...).
public final class TagFile {
    private let handle: OpaquePointer

    public init(url: URL) throws {
        guard let h = tb_open(url.path) else { throw TagError.unsupported }
        handle = h
    }

    deinit { tb_close(handle) }

    public func values(_ key: String) -> [String] {
        let n = tb_value_count(handle, key)
        return (0..<n).compactMap { i in
            guard let c = tb_value(handle, key, Int32(i)) else { return nil }
            defer { tb_free_string(c) }
            return String(cString: c)
        }
    }

    public func first(_ key: String) -> String? {
        values(key).first
    }

    public func set(_ key: String, _ values: [String]) {
        if values.isEmpty {
            _ = tb_set_values(handle, key, nil, 0)
            return
        }
        let cStrings: [UnsafePointer<CChar>] = values.map { UnsafePointer(strdup($0)!) }
        defer { cStrings.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
        cStrings.withUnsafeBufferPointer { buf in
            _ = tb_set_values(handle, key, buf.baseAddress, Int32(buf.count))
        }
    }

    public var pictureCount: Int { Int(tb_picture_count(handle)) }

    /// Replaces embedded pictures with one front cover (written on save). False when the format cannot store it.
    @discardableResult
    public func setFrontCover(_ data: Data, mimeType: String) -> Bool {
        data.withUnsafeBytes { buf in
            guard let base = buf.baseAddress else { return false }
            return tb_set_front_cover(handle, base, Int32(buf.count), mimeType) == 1
        }
    }

    public func save() throws {
        guard tb_save(handle) == 1 else { throw TagError.saveFailed }
    }
}

public struct AudioInfo: Sendable {
    public var lengthMs: Int
    /// kbit/s, average for VBR.
    public var bitrate: Int

    public init?(url: URL) {
        var len: Int32 = 0, br: Int32 = 0
        guard tb_audio_properties(url.path, &len, &br) == 1 else { return nil }
        lengthMs = Int(len)
        bitrate = Int(br)
    }
}
