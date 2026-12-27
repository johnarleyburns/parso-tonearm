import Foundation

public struct AudioTags: Equatable, Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?

    public init(title: String?, artist: String?, album: String?) {
        self.title = title
        self.artist = artist
        self.album = album
    }
}

/// Reads a song's title, artist and album from a file it can only reach in pieces: ID3 (MP3),
/// Vorbis comments (FLAC, Ogg, Opus) and iTunes atoms (M4A). Cover art is stepped over, so a song
/// usually costs one or two small requests.
public enum AudioTagReader {
    public typealias Fetch = @Sendable (_ offset: Int64, _ count: Int) async throws -> Data

    /// nil when the file has no tags this reader understands.
    public static func read(size: Int64?, fetch: @escaping Fetch) async throws -> AudioTags? {
        var file = PagedFile(size: size, fetch: fetch)
        do {
            return try await read(&file)?.nonEmpty
        } catch is PagedFile.Unreadable {
            return nil
        }
    }

    private static func read(_ file: inout PagedFile) async throws -> Found? {
        let head = try await file.bytes(at: 0, count: 12)
        if head.starts(with: Array("ID3".utf8)) {
            if let tags = try await readID3(&file, head: head), tags.nonEmpty != nil { return tags }
            return try await readID3v1(&file)
        }
        if head.starts(with: Array("fLaC".utf8)) { return try await readFLAC(&file) }
        if head.starts(with: Array("OggS".utf8)) { return try await readOgg(&file) }
        if Array(head[4..<8]) == Array("ftyp".utf8) { return try await readMP4(&file) }
        return try await readID3v1(&file)
    }

    // MARK: - ID3 (MP3)

    private static func readID3(_ file: inout PagedFile, head: [UInt8]) async throws -> Found? {
        let version = head[3], flags = head[5]
        guard (2...4).contains(version) else { return nil }
        let end = Int64(10 + syncsafe(head[6..<10]))
        // An unsynchronised older tag has padding bytes everywhere, so offsets inside it aren't
        // usable until they are removed. It has to be read whole.
        if version < 4, flags & 0x80 != 0 {
            let whole = try await file.bytes(at: 10, count: Int(min(end - 10, Int64(PagedFile.largestRead))))
            var plain = PagedFile(bytes: head.prefix(10) + removingUnsynchronisation(whole))
            return try await readID3Frames(&plain, version: version, flags: flags, end: Int64(plain.size ?? 0))
        }
        return try await readID3Frames(&file, version: version, flags: flags, end: end)
    }

    private static func readID3Frames(_ file: inout PagedFile, version: UInt8, flags: UInt8,
                                      end: Int64) async throws -> Found {
        var found = Found()
        var offset: Int64 = 10
        if version > 2, flags & 0x40 != 0 {
            let size = try await file.bytes(at: offset, count: 4)
            offset += version == 4 ? Int64(syncsafe(size[...])) : Int64(bigEndian(size[...]) + 4)
        }
        let headerSize = version == 2 ? 6 : 10
        while offset + Int64(headerSize) < end, !found.isComplete {
            guard let header = try? await file.bytes(at: offset, count: headerSize), header[0] != 0 else { break }
            let id = String(decoding: header.prefix(version == 2 ? 3 : 4), as: UTF8.self)
            let size = switch version {
            case 2: bigEndian(header[3..<6])
            case 3: bigEndian(header[4..<8])
            default: syncsafe(header[4..<8])
            }
            guard size > 0, offset + Int64(headerSize + size) <= end else { break }
            if let field = id3Fields[id], size <= PagedFile.largestText {
                var value = try await file.bytes(at: offset + Int64(headerSize), count: size)
                if version == 4 {
                    if header[9] & 0x01 != 0 { value = Array(value.dropFirst(4)) }
                    if header[9] & 0x02 != 0 { value = removingUnsynchronisation(value) }
                }
                found.set(field, id3Text(value))
            }
            offset += Int64(headerSize + size)
        }
        return found
    }

    private static let id3Fields: [String: Field] = [
        "TIT2": .title, "TPE1": .artist, "TPE2": .albumArtist, "TALB": .album,
        "TT2": .title, "TP1": .artist, "TP2": .albumArtist, "TAL": .album,
    ]

    private static func id3Text(_ value: [UInt8]) -> String? {
        guard let encoding = value.first else { return nil }
        let body = Array(value.dropFirst())
        switch encoding {
        case 1, 2:
            var littleEndian = false
            var bytes = body[...]
            if bytes.starts(with: [0xff, 0xfe]) { littleEndian = true; bytes = bytes.dropFirst(2) }
            else if bytes.starts(with: [0xfe, 0xff]) { bytes = bytes.dropFirst(2) }
            let raw = Array(bytes)
            let units = stride(from: 0, to: raw.count - 1, by: 2).map { index -> UInt16 in
                littleEndian ? UInt16(raw[index + 1]) << 8 | UInt16(raw[index])
                    : UInt16(raw[index]) << 8 | UInt16(raw[index + 1])
            }
            return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
        case 3:
            return String(decoding: body.prefix { $0 != 0 }, as: UTF8.self)
        default:
            return latin1(body)
        }
    }

    /// The 128-byte tag old MP3s keep at the very end.
    private static func readID3v1(_ file: inout PagedFile) async throws -> Found? {
        guard let size = file.size, size > 128 else { return nil }
        let tag = try await file.bytes(at: size - 128, count: 128)
        guard tag.starts(with: Array("TAG".utf8)) else { return nil }
        var found = Found()
        found.set(.title, latin1(Array(tag[3..<33])))
        found.set(.artist, latin1(Array(tag[33..<63])))
        found.set(.album, latin1(Array(tag[63..<93])))
        return found
    }

    private static func latin1(_ bytes: [UInt8]) -> String {
        String(String.UnicodeScalarView(bytes.prefix { $0 != 0 }.map { Unicode.Scalar($0) }))
    }

    private static func removingUnsynchronisation(_ bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        for byte in bytes where !(byte == 0 && result.last == 0xff) { result.append(byte) }
        return result
    }

    // MARK: - Vorbis comments (FLAC, Ogg, Opus)

    private static func readFLAC(_ file: inout PagedFile) async throws -> Found? {
        var offset: Int64 = 4
        while true {
            let header = try await file.bytes(at: offset, count: 4)
            let size = bigEndian(header[1..<4])
            if header[0] & 0x7f == 4 {
                return vorbisComment(try await file.available(at: offset + 4, count: min(size, PagedFile.largestRead)))
            }
            guard header[0] & 0x80 == 0 else { return nil }
            offset += Int64(4 + size)
        }
    }

    private static func readOgg(_ file: inout PagedFile) async throws -> Found? {
        var offset: Int64 = 0
        var packet: [UInt8] = []
        var packetIndex = 0
        while packet.count < PagedFile.largestRead {
            let header = try await file.bytes(at: offset, count: 27)
            guard header.starts(with: Array("OggS".utf8)) else { return nil }
            let lacing = try await file.bytes(at: offset + 27, count: Int(header[26]))
            let body = try await file.available(at: offset + 27 + Int64(lacing.count),
                                                count: lacing.reduce(0) { $0 + Int($1) })
            var position = 0
            for length in lacing {
                let next = min(position + Int(length), body.count)
                // The names are in the second packet; the first only describes the stream.
                if packetIndex == 1 { packet += body[position..<next] }
                position = next
                if length < 255 {
                    if packetIndex == 1 { return oggComment(packet) }
                    packetIndex += 1
                }
            }
            offset += Int64(27 + lacing.count + lacing.reduce(0) { $0 + Int($1) })
        }
        return oggComment(packet)
    }

    private static func oggComment(_ packet: [UInt8]) -> Found? {
        for marker in [[3] + Array("vorbis".utf8), Array("OpusTags".utf8)] where packet.starts(with: marker) {
            return vorbisComment(Array(packet.dropFirst(marker.count)))
        }
        return nil
    }

    private static func vorbisComment(_ bytes: [UInt8]) -> Found {
        var found = Found()
        var position = 0
        func length() -> Int? {
            guard position + 4 <= bytes.count else { return nil }
            defer { position += 4 }
            return bigEndian(Array(bytes[position..<position + 4].reversed())[...])
        }
        guard let vendor = length(), vendor <= bytes.count - position else { return found }
        position += vendor
        guard let count = length() else { return found }
        for _ in 0..<min(count, 10_000) {
            guard let size = length(), size <= bytes.count - position else { break }
            if size <= PagedFile.largestText {
                let pair = String(decoding: bytes[position..<position + size], as: UTF8.self)
                    .split(separator: "=", maxSplits: 1)
                if pair.count == 2, let field = vorbisFields[pair[0].uppercased()] {
                    found.set(field, String(pair[1]))
                }
            }
            position += size
        }
        return found
    }

    private static let vorbisFields: [String: Field] = [
        "TITLE": .title, "ARTIST": .artist, "ALBUMARTIST": .albumArtist, "ALBUM ARTIST": .albumArtist, "ALBUM": .album,
    ]

    // MARK: - iTunes atoms (M4A)

    private static func readMP4(_ file: inout PagedFile) async throws -> Found? {
        var range: Range<Int64> = 0..<(file.size ?? Int64.max)
        for name in ["moov", "udta", "meta", "ilst"] {
            guard let body = try await findAtom(name, in: range, of: &file) else { return nil }
            // `meta` starts with four bytes of version and flags.
            range = name == "meta" ? min(body.lowerBound + 4, body.upperBound)..<body.upperBound : body
        }
        var found = Found()
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound, !found.isComplete {
            guard let atom = try await atom(at: offset, end: range.upperBound, of: &file) else { break }
            if let field = mp4Fields[atom.name], atom.body.count > 16, atom.body.count <= Int64(PagedFile.largestText) {
                let value = try await file.bytes(at: atom.body.lowerBound, count: Int(atom.body.count))
                if Array(value[4..<8]) == Array("data".utf8) {
                    let size = min(max(16, bigEndian(value[0..<4])), value.count)
                    found.set(field, String(decoding: value[16..<size], as: UTF8.self))
                }
            }
            offset = atom.body.upperBound
        }
        return found
    }

    private static let mp4Fields: [[UInt8]: Field] = [
        [0xa9] + Array("nam".utf8): .title, [0xa9] + Array("ART".utf8): .artist,
        [0xa9] + Array("alb".utf8): .album, Array("aART".utf8): .albumArtist,
    ]

    private static func findAtom(_ name: String, in range: Range<Int64>,
                                 of file: inout PagedFile) async throws -> Range<Int64>? {
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            guard let atom = try await atom(at: offset, end: range.upperBound, of: &file) else { return nil }
            if atom.name == Array(name.utf8) { return atom.body }
            offset = atom.body.upperBound
        }
        return nil
    }

    private static func atom(at offset: Int64, end: Int64,
                             of file: inout PagedFile) async throws -> (name: [UInt8], body: Range<Int64>)? {
        let header = try await file.bytes(at: offset, count: 8)
        var headerSize: Int64 = 8
        var size = Int64(bigEndian(header[0..<4]))
        if size == 1 {
            size = Int64(bigEndian(try await file.bytes(at: offset + 8, count: 8)[...]))
            headerSize = 16
        } else if size == 0 {
            size = end - offset
        }
        guard size >= headerSize, size <= end - offset else { return nil }
        return (Array(header[4..<8]), (offset + headerSize)..<(offset + size))
    }

    // MARK: - Numbers

    private static func bigEndian(_ bytes: ArraySlice<UInt8>) -> Int {
        Int(clamping: bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }

    private static func syncsafe(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { $0 << 7 | Int($1 & 0x7f) }
    }

    private enum Field { case title, artist, albumArtist, album }

    private struct Found {
        var values: [Field: String] = [:]

        mutating func set(_ field: Field, _ value: String?) {
            let value = value?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)) ?? ""
            if !value.isEmpty, values[field] == nil { values[field] = value }
        }

        var isComplete: Bool { values[.title] != nil && values[.artist] != nil && values[.album] != nil }

        var nonEmpty: AudioTags? {
            values.isEmpty ? nil : AudioTags(title: values[.title], artist: values[.artist] ?? values[.albumArtist],
                                             album: values[.album])
        }
    }
}

/// A file read through a window that moves on demand, with a hard limit on requests.
private struct PagedFile {
    struct Unreadable: Error {}

    static let page = 65_536
    static let largestRead = 524_288
    static let largestText = 16_384
    static let maximumRequests = 12

    let size: Int64?
    private let fetch: AudioTagReader.Fetch
    private var start: Int64 = 0
    private var window: [UInt8] = []
    private var requests = 0

    init(size: Int64?, fetch: @escaping AudioTagReader.Fetch) {
        self.size = size
        self.fetch = fetch
    }

    init(bytes: [UInt8]) {
        size = Int64(bytes.count)
        window = bytes
        fetch = { _, _ in throw Unreadable() }
    }

    /// Exactly `count` bytes.
    mutating func bytes(at offset: Int64, count: Int) async throws -> [UInt8] {
        let result = try await available(at: offset, count: count)
        guard result.count == count else { throw Unreadable() }
        return result
    }

    /// Up to `count` bytes; fewer only at the end of the file.
    mutating func available(at offset: Int64, count: Int) async throws -> [UInt8] {
        guard offset >= 0, count >= 0, count <= Self.largestRead else { throw Unreadable() }
        if let hit = slice(offset, count) { return hit }
        guard size.map({ offset < $0 }) ?? true, requests < Self.maximumRequests else { throw Unreadable() }
        requests += 1
        window = [UInt8](try await fetch(offset, max(count, Self.page)))
        start = offset
        return slice(offset, count) ?? window
    }

    private func slice(_ offset: Int64, _ count: Int) -> [UInt8]? {
        let from = offset - start
        guard from >= 0, from + Int64(count) <= Int64(window.count) else { return nil }
        return Array(window[Int(from)..<Int(from) + count])
    }
}
