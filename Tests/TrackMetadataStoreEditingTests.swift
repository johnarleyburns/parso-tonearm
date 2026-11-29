import Foundation
import Testing

@testable import TonearmCore

/// My Music's edit sheet lets the user repair a bare imported file's title,
/// artist and album. Album edits are per-track: a folder/Local Files album is
/// shared by other imports, so changing one track must move just that track to
/// (or create) the named album instead of renaming everyone else's album.
@Suite struct TrackMetadataStoreEditingTests {
    @Test func testEditingAlbumMovesOnlyThisTrackToANewAlbum() async throws {
        let store = try LibraryStore(inMemory: true)
        let seeded = try await seedTrack(store, albumTitle: "Local Files")

        try await store.updateTrackMetadata(
            trackId: seeded.trackID, title: "Proper Title",
            artistName: "Proper Artist", albumTitle: "Proper Album")

        let rows = try await store.allTrackRows()
        let row = try #require(rows.first)
        #expect(row.track.title == "Proper Title")
        #expect(row.artist?.name == "Proper Artist")
        #expect(row.album?.title == "Proper Album")
        #expect(row.album?.id != seeded.albumID,
                "the shared Local Files album must not be renamed in place")
        #expect(row.album?.artist == "Proper Artist")
        #expect(row.album?.albumArtist == "Proper Artist")
        let albumCount = try await store.allAlbums().count
        #expect(albumCount == 2)
    }

    @Test func testReusingAnExistingAlbumTitleDoesNotDuplicateTheAlbum() async throws {
        let store = try LibraryStore(inMemory: true)
        let seeded = try await seedTrack(store, albumTitle: "Local Files")
        let existing = try await store.insertAlbum(
            Album(id: nil, sourceId: seeded.sourceID, title: "Already Here",
                  artist: nil, year: nil, artworkId: nil))

        try await store.updateTrackMetadata(
            trackId: seeded.trackID, title: "Song", artistName: "Artist",
            albumTitle: "Already Here")

        let row = try #require(try await store.allTrackRows().first)
        #expect(row.album?.id == existing.id)
        let albumCount = try await store.allAlbums().count
        #expect(albumCount == 2)
    }

    @Test func testClearingTheAlbumLeavesTheTrackUnlabelled() async throws {
        let store = try LibraryStore(inMemory: true)
        let seeded = try await seedTrack(store, albumTitle: "Local Files")

        try await store.updateTrackMetadata(
            trackId: seeded.trackID, title: "Song", artistName: "Artist",
            albumTitle: "  ")

        let row = try #require(try await store.allTrackRows().first)
        #expect(row.album == nil)
        #expect(UnlabeledTrackPolicy.isUnlabeled(row))
    }

    /// FTS is a separate materialized copy of title/artist/album: updating
    /// only the `track`/`album` rows left Find matching the old names.
    @Test func testEditingRefreshesTheSearchableMetadata() async throws {
        let store = try LibraryStore(inMemory: true)
        let seeded = try await seedTrack(store, albumTitle: "Old Album")

        try await store.updateTrackMetadata(
            trackId: seeded.trackID, title: "Proper Title",
            artistName: "Proper Artist", albumTitle: "Proper Album")

        let oldTitleMatches = try await store.search("Calming")
        #expect(oldTitleMatches.isEmpty,
                "the old title must no longer match after an edit")
        let titleMatches = try await store.search("Proper Title")
        #expect(titleMatches.map(\.id) == [seeded.trackID])
        let artistMatches = try await store.search("Proper Artist")
        #expect(artistMatches.map(\.id) == [seeded.trackID])
        let albumMatches = try await store.search("Proper Album")
        #expect(albumMatches.map(\.id) == [seeded.trackID])
    }

    @Test func testNilAlbumArgumentLeavesTheAlbumUntouched() async throws {
        let store = try LibraryStore(inMemory: true)
        let seeded = try await seedTrack(store, albumTitle: "Local Files")

        try await store.updateTrackMetadata(
            trackId: seeded.trackID, title: "Song", artistName: "Artist")

        let row = try #require(try await store.allTrackRows().first)
        #expect(row.album?.id == seeded.albumID)
    }

    private struct Seeded {
        let sourceID: Int64
        let albumID: Int64
        let trackID: Int64
    }

    private func seedTrack(_ store: LibraryStore, albumTitle: String) async throws -> Seeded {
        let source = try await store.insertSource(
            Source(id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
                   title: "Local Files", addedAt: Date(), lastResolvedAt: nil,
                   followUpdates: false, licenseText: nil, memberCapHit: false))
        let sourceID = try #require(source.id)
        let album = try await store.insertAlbum(
            Album(id: nil, sourceId: sourceID, title: albumTitle,
                  artist: nil, year: nil, artworkId: nil))
        let albumID = try #require(album.id)
        let track = try await store.insertTrack(
            Track(id: nil, albumId: albumID, sourceId: sourceID,
                  title: "Calming Nature 4k", trackNo: 1, discNo: nil, durationSec: 180,
                  codec: "MP3", sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "0001"))
        let trackID = try #require(track.id)
        return Seeded(sourceID: sourceID, albumID: albumID, trackID: trackID)
    }
}
