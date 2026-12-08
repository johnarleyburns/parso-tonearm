import Foundation
import Testing

@testable import TonearmCore

@Suite struct UnifiedSearchBuilderTests {
    private func row(id: Int64,
                     title: String,
                     artist: String,
                     album: String,
                     albumID: Int64 = 1) -> TrackRow {
        TrackRow(
            track: Track(id: id, albumId: albumID, sourceId: 1, title: title,
                         trackNo: Int(id), discNo: nil, durationSec: 180, codec: "FLAC",
                         sampleRate: 44_100, bitDepthOrBitrate: "16-bit", sortKey: title),
            album: Album(id: albumID, sourceId: 1, title: album, artist: artist,
                         albumArtist: artist, genre: nil, year: 2024, artworkId: nil),
            source: nil,
            asset: nil,
            artist: Artist(id: id, name: artist, sortName: artist))
    }

    @Test func testArtistAlbumAndSongShareOneListWithKindSubtitles() {
        let tracks = [
            row(id: 1, title: "Night Drive", artist: "Nova", album: "Neon"),
            row(id: 2, title: "Late Set", artist: "Nova", album: "Neon"),
            row(id: 3, title: "Other", artist: "Someone", album: "Elsewhere"),
        ]
        let results = UnifiedSearchBuilder.localResults(
            query: "Nova", matchedTracks: tracks, allTracks: tracks)

        #expect(results.contains { $0.kind == .artist && $0.title == "Nova" })
        #expect(results.contains { $0.kind == .song && $0.title == "Night Drive" })
        #expect(results.allSatisfy { $0.subtitle.hasPrefix("Song") || $0.subtitle.hasPrefix("Artist")
            || $0.subtitle.hasPrefix("Album") })
        #expect(results.first?.kind == .artist, "an exact artist name surfaces first")
    }

    @Test func testAlbumMatchProducesAnAlbumRow() {
        let tracks = [row(id: 1, title: "Track", artist: "Nova", album: "Neon Horizon")]
        let results = UnifiedSearchBuilder.localResults(
            query: "Neon", matchedTracks: tracks, allTracks: tracks)
        #expect(results.contains { $0.kind == .album && $0.title == "Neon Horizon" })
        #expect(results.first?.subtitle.hasPrefix("Album") == true)
    }

    @Test func testEmptyOrWhitespaceQueryReturnsNothing() {
        let tracks = [row(id: 1, title: "Track", artist: "Nova", album: "Neon")]
        #expect(UnifiedSearchBuilder.localResults(
            query: "   ", matchedTracks: tracks, allTracks: tracks).isEmpty)
    }

    @Test func testUnmatchedTracksDoNotProduceArtistOrAlbumRows() {
        let tracks = [
            row(id: 1, title: "Poa Alpina", artist: "Biosphere", album: "Substrata"),
            row(id: 2, title: "Night Drive", artist: "Nova", album: "Neon"),
        ]
        let results = UnifiedSearchBuilder.localResults(
            query: "Poa", matchedTracks: [tracks[0]], allTracks: tracks)
        #expect(results.allSatisfy { $0.kind == .song })
        #expect(results.first?.title == "Poa Alpina")
    }
}
