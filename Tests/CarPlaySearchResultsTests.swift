import Foundation
import Testing

@testable import TonearmCore

/// Owner report from the car: voice results "just list the songs of an album, but I want to be able
/// to play the album", and an opened album had no way to play or loop the whole of it.
@Suite struct CarPlaySearchResultsTests {
    private func row(_ id: Int64, _ title: String, artist: String, album: Int64, _ albumTitle: String) -> TrackRow {
        TrackRow(
            track: Track(id: id, albumId: album, sourceId: 1, title: title, trackNo: Int(id), discNo: nil,
                         durationSec: 100, codec: nil, sampleRate: nil, bitDepthOrBitrate: nil,
                         sortKey: String(format: "%06d", id), genre: nil),
            album: Album(id: album, sourceId: 1, title: albumTitle, artist: artist, year: nil, artworkId: nil),
            source: nil, asset: nil, artist: Artist(id: album, name: artist, sortName: artist))
    }

    private var library: [TrackRow] {
        (1...10).map { row($0, "Track \($0)", artist: "Kelis", album: 1, "Tasty") }
            + (11...20).map { row($0, "Song \($0)", artist: "Moby", album: 2, "Play") }
            + [row(21, "Tasty Morsel", artist: "Moby", album: 2, "Play")]
    }

    @Test func testAnAlbumIsAResultOfItsOwnWithAllItsSongs() {
        let all = library
        let matched = all.filter { $0.album?.title == "Tasty" || $0.track.title.contains("Tasty") }
        let found = CarPlaySearchResults.make(query: "Tasty", matched: matched, all: all, limit: 24)
        #expect(found.albums.map(\.title) == ["Tasty"])
        #expect(found.albums.first?.rows.map(\.id) == Array(1...10), "the whole album, in order")
        #expect(found.artists.isEmpty)
        #expect(found.songs.contains { $0.id == 21 })
    }

    @Test func testAnArtistBringsTheArtistAndTheirAlbums() {
        let all = library
        let found = CarPlaySearchResults.make(
            query: "kelis", matched: Array(all.prefix(10)), all: all, limit: 24)
        #expect(found.artists.map(\.title) == ["Kelis"])
        #expect(found.albums.map(\.title) == ["Tasty"])
    }

    /// "Tasty by Kelis" matches neither name alone, but every song on the album matches.
    @Test func testSayingTheAlbumAndTheArtistFindsTheAlbum() {
        let all = library
        let found = CarPlaySearchResults.make(
            query: "Tasty Kelis", matched: Array(all.prefix(10)), all: all, limit: 24)
        #expect(found.albums.map(\.title) == ["Tasty"])
    }

    @Test func testOneMatchingSongDoesNotBringItsAlbum() {
        let all = library
        let found = CarPlaySearchResults.make(query: "Morsel", matched: [all[20]], all: all, limit: 24)
        #expect(found.albums.isEmpty)
        #expect(found.songs.map(\.id) == [21])
    }

    /// Some cars show only twelve rows while driving.
    @Test func testSongsKeepTheirPlaceInAShortList() {
        var all: [TrackRow] = []
        for album in 1...30 { all.append(row(Int64(album), "Love \(album)", artist: "Love Band \(album)", album: Int64(album), "Love \(album)")) }
        let found = CarPlaySearchResults.make(query: "love", matched: all, all: all, limit: 12)
        #expect(found.artists.count + found.albums.count + found.songs.count == 12)
        #expect(!found.artists.isEmpty && !found.albums.isEmpty)
        #expect(found.songs.count >= 4)
    }

    @Test func testCarPlayUsesItAndAlbumsPlayWhole() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Sources/App/CarPlay/\(name).swift"), encoding: .utf8)
        }
        let search = try source("CarPlaySearchController")
        #expect(search.components(separatedBy: "CarPlaySearchResults.make(").count == 2, "voice and keyboard share it")
        #expect(search.components(separatedBy: "localResults(for:").count >= 3)
        let builder = try source("CarPlayRootBuilder")
        #expect(builder.contains("\"Play Album\"") && builder.contains("\"Play Album on Repeat\""))
        #expect(builder.contains("playsWhole: entry.kind == .album"))
        #expect(try source("CarPlayNowPlayingButtons").contains("CPNowPlayingRepeatButton"))
        #expect(try source("CarPlaySceneDelegate").contains("CarPlayNowPlayingButtons("))
    }
}
