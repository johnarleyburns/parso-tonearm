import Foundation
import Testing

@testable import TonearmCore

/// Customer report: Find "doesn't seem to find the artist unless that's included in the file name".
/// Cloud drives don't pass on song tags, so the app reads them from the file itself, in small pieces.
@Suite struct AudioTagReaderTests {
    private final class File: @unchecked Sendable {
        let data: Data
        private let lock = NSLock()
        private(set) var fetched = 0
        private(set) var requests = 0
        init(_ bytes: [UInt8]) { data = Data(bytes) }

        func fetch(_ offset: Int64, _ count: Int) -> Data {
            lock.lock(); defer { lock.unlock() }
            let start = min(Int(offset), data.count)
            let piece = data[start..<min(start + count, data.count)]
            requests += 1; fetched += piece.count
            return Data(piece)
        }
    }

    private func read(_ bytes: [UInt8]) async throws -> (AudioTags?, File) {
        let file = File(bytes)
        let tags = try await AudioTagReader.read(size: Int64(bytes.count)) { file.fetch($0, $1) }
        return (tags, file)
    }

    private func be(_ value: Int, _ width: Int) -> [UInt8] {
        (0..<width).reversed().map { UInt8((value >> ($0 * 8)) & 0xff) }
    }
    private func le(_ value: Int) -> [UInt8] { be(value, 4).reversed() }
    private func syncsafe(_ value: Int) -> [UInt8] { [21, 14, 7, 0].map { UInt8((value >> $0) & 0x7f) } }
    private func filler(_ count: Int) -> [UInt8] { [UInt8](repeating: 0x55, count: count) }

    private func id3(_ version: UInt8, _ frames: [(String, [UInt8])]) -> [UInt8] {
        var body: [UInt8] = []
        for (id, value) in frames {
            body += Array(id.utf8)
            body += version == 4 ? syncsafe(value.count) : be(value.count, version == 2 ? 3 : 4)
            if version > 2 { body += [0, 0] }
            body += value
        }
        body += [UInt8](repeating: 0, count: 64)
        return Array("ID3".utf8) + [version, 0, 0] + syncsafe(body.count) + body
    }

    private func comment(_ pairs: [String]) -> [UInt8] {
        var bytes: [UInt8] = le(4) + Array("test".utf8) + le(pairs.count)
        for pair in pairs { bytes += le(pair.utf8.count) + Array(pair.utf8) }
        return bytes
    }

    private func atom(_ name: [UInt8], _ body: [UInt8]) -> [UInt8] { be(body.count + 8, 4) + name + body }
    private func atom(_ name: String, _ body: [UInt8]) -> [UInt8] { atom(Array(name.utf8), body) }
    private func item(_ name: [UInt8], _ text: String) -> [UInt8] {
        atom(name, atom("data", be(1, 4) + be(0, 4) + Array(text.utf8)))
    }

    @Test func testMP3TagsInEveryTextEncoding() async throws {
        var utf16: [UInt8] = [1, 0xff, 0xfe]
        for unit in "Björk".utf16 { utf16 += [UInt8(unit & 0xff), UInt8(unit >> 8)] }
        utf16 += [0, 0]
        let v3 = try await read(id3(3, [("TIT2", [0] + Array("Joga".utf8)), ("TPE1", utf16),
                                        ("TALB", [0, 0x48, 0xf6])]) + filler(500)).0
        #expect(v3 == AudioTags(title: "Joga", artist: "Björk", album: "Hö"))

        let v4 = try await read(id3(4, [("TPE1", [3] + Array("Sigur Rós".utf8) + [0])])).0
        #expect(v4?.artist == "Sigur Rós")

        let v2 = try await read(id3(2, [("TT2", [0] + Array("Song".utf8)), ("TP1", [0] + Array("Band".utf8))])).0
        #expect(v2 == AudioTags(title: "Song", artist: "Band", album: nil))
    }

    /// Cover art is often several megabytes and sits in front of the names.
    @Test func testEmbeddedArtworkIsSkippedNotDownloaded() async throws {
        let (tags, file) = try await read(
            id3(3, [("APIC", filler(3_000_000)), ("TPE1", [0] + Array("Band".utf8))]) + filler(4_000_000))
        #expect(tags?.artist == "Band")
        #expect(file.fetched < 300_000, "fetched \(file.fetched)")
    }

    @Test func testOldMP3TagsAtTheEndOfTheFile() async throws {
        func field(_ text: String) -> [UInt8] { Array(text.utf8) + [UInt8](repeating: 0, count: 30 - text.utf8.count) }
        let old = Array("TAG".utf8) + field("Song") + field("Band") + field("Album") + [UInt8](repeating: 0, count: 35)
        let tags = try await read([0xff, 0xfb] + filler(300_000) + old).0
        #expect(tags == AudioTags(title: "Song", artist: "Band", album: "Album"))
    }

    @Test func testFLACTags() async throws {
        let words = comment(["title=Song", "ARTIST=Band", "Album=Record", "ALBUMARTIST=Various"])
        var flac: [UInt8] = Array("fLaC".utf8) + [0] + be(34, 3)
        flac += filler(34)
        flac += [6] + be(900_000, 3)
        flac += filler(900_000)
        flac += [0x84] + be(words.count, 3)
        flac += words + filler(9_000)
        let (tags, file) = try await read(flac)
        #expect(tags == AudioTags(title: "Song", artist: "Band", album: "Record"))
        #expect(file.fetched < 300_000)
    }

    @Test func testM4ATagsBeforeOrAfterTheMusic() async throws {
        var items = item([0xa9] + Array("nam".utf8), "Song")
        items += item([0xa9] + Array("alb".utf8), "Record")
        items += item(Array("aART".utf8), "Band")
        let meta: [UInt8] = be(0, 4) + atom("hdlr", filler(25)) + atom("ilst", items)
        let moov = atom("moov", atom("mvhd", filler(100)) + atom("udta", atom("meta", meta)))
        let head = atom("ftyp", Array("M4A ".utf8) + be(0, 4))
        let music = atom("mdat", filler(2_000_000))
        let files: [[UInt8]] = [head + moov + music, head + music + moov]
        for file in files {
            let (tags, source) = try await read(file)
            #expect(tags == AudioTags(title: "Song", artist: "Band", album: "Record"),
                    "falls back to the album artist")
            #expect(source.fetched < 300_000)
        }
    }

    @Test func testOggAndOpusTags() async throws {
        func page(_ packet: [UInt8]) -> [UInt8] {
            let lacing = [UInt8](repeating: 255, count: packet.count / 255) + [UInt8(packet.count % 255)]
            var bytes: [UInt8] = Array("OggS".utf8) + [UInt8](repeating: 0, count: 22)
            bytes += [UInt8(lacing.count)] + lacing
            return bytes + packet
        }
        let words = comment(["ARTIST=Band", "TITLE=" + String(repeating: "x", count: 600)])
        let first: [UInt8] = [1] + Array("vorbis".utf8) + filler(23)
        let second: [UInt8] = [3] + Array("vorbis".utf8) + words + [1]
        let vorbis = page(first) + page(second)
        let opus = page(Array("OpusHead".utf8) + filler(11)) + page(Array("OpusTags".utf8) + words)
        for file in [vorbis, opus] { #expect(try await read(file + filler(5_000)).0?.artist == "Band") }
    }

    /// A damaged or unusual file must never crash, loop or download everything.
    @Test func testBrokenFilesGiveUpQuickly() async throws {
        #expect(try await read([]).0 == nil)
        #expect(try await read(filler(400_000)).0 == nil)
        let words = comment(["ARTIST=Band"])
        let mp3 = id3(3, [("TPE1", [0] + Array("Band".utf8))])
        let small: [UInt8] = Array("fLaC".utf8) + [0x84] + be(words.count, 3) + words
        let nested = atom("ftyp", be(0, 8)) + atom("moov", atom("udta", atom("meta", be(0, 4) + atom("ilst", item([0xa9, 0x41, 0x52, 0x54], "x")))))
        for good in [mp3, small, nested] {
            for length in 0..<good.count { _ = try? await read(Array(good.prefix(length))) }
            for index in good.indices {
                var damaged = good
                damaged[index] = 0xff
                _ = try? await read(damaged)
            }
        }
        var flac: [UInt8] = Array("fLaC".utf8) + [0x84] + be(20, 3)
        flac += le(-1) + le(-1) + filler(30)
        #expect(try await read(flac).0 == nil)
        var zero: [UInt8] = atom("ftyp", be(0, 8)) + atom("free", [])
        zero += be(2, 4) + Array("free".utf8) + filler(50)
        #expect(try await read(zero).0 == nil)
        var endless = atom("ftyp", be(0, 8))
        for _ in 0..<20_000 { endless += atom("free", filler(200)) }
        let (tags, file) = try await read(endless)
        #expect(tags == nil)
        #expect(file.requests <= 12)
    }
}
