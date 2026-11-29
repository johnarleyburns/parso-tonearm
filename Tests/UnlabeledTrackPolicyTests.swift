import Testing

@testable import TonearmCore

/// My Music's "Unlabeled" scope must surface exactly the tracks that need
/// manual artist/album work — including legacy imports where the filename was
/// copied into an artist/album field — without burying properly tagged music.
@Suite struct UnlabeledTrackPolicyTests {
    @Test func testMissingArtistAndAlbumIsUnlabeled() {
        #expect(UnlabeledTrackPolicy.isUnlabeled(
            row(title: "Song", trackArtist: nil, albumTitle: nil, albumArtist: nil)))
    }

    @Test func testCompletelyLabelledTrackIsNotUnlabeled() {
        #expect(!UnlabeledTrackPolicy.isUnlabeled(
            row(title: "Song", trackArtist: "Artist", albumTitle: "Album",
                albumArtist: "Artist")))
    }

    @Test func testArtistThatRepeatsTheTitleIsUnlabeled() {
        #expect(UnlabeledTrackPolicy.isUnlabeled(
            row(title: "Calming Nature 4k", trackArtist: "Calming Nature 4k",
                albumTitle: "Album", albumArtist: "Calming Nature 4k")))
    }

    /// A title track legitimately has the same name as its album; that alone
    /// is not missing metadata.
    @Test func testTitleTrackWithAMatchingAlbumStaysLabelled() {
        #expect(!UnlabeledTrackPolicy.isUnlabeled(
            row(title: "Calming Nature 4k", trackArtist: "Artist",
                albumTitle: "Calming Nature 4k", albumArtist: "Artist")))
    }

    @Test func testGenericLocalFilesAlbumIsUnlabeled() {
        #expect(UnlabeledTrackPolicy.isUnlabeled(
            row(title: "Song", trackArtist: "Artist", albumTitle: "Local Files",
                albumArtist: "Artist")))
    }

    @Test func testUnknownPlaceholdersAreUnlabeled() {
        #expect(UnlabeledTrackPolicy.isUnlabeled(
            row(title: "Song", trackArtist: "Unknown Artist",
                albumTitle: "Unknown Album", albumArtist: "Unknown Artist")))
    }

    @Test func testRowsAreTitleSortedAndStable() {
        let rows = [
            row(id: 3, title: "Beta", trackArtist: nil, albumTitle: nil, albumArtist: nil),
            row(id: 1, title: "Alpha", trackArtist: nil, albumTitle: nil, albumArtist: nil),
            row(id: 2, title: "Tagged", trackArtist: "Artist", albumTitle: "Album",
                albumArtist: "Artist"),
        ]
        let unlabeled = UnlabeledTrackPolicy.rows(from: rows)
        #expect(unlabeled.map(\.id) == [1, 3])
    }

    private func row(
        id: Int64 = 1,
        title: String,
        trackArtist: String?,
        albumTitle: String?,
        albumArtist: String?
    ) -> TrackRow {
        let album = albumTitle.map {
            Album(id: 1, sourceId: 1, title: $0, artist: albumArtist,
                  albumArtist: albumArtist, genre: nil, year: nil, artworkId: nil)
        }
        let track = Track(id: id, albumId: album?.id, sourceId: 1, title: title,
                          trackNo: nil, discNo: nil, durationSec: 180,
                          codec: nil, sampleRate: nil, bitDepthOrBitrate: nil,
                          sortKey: title)
        let artist = trackArtist.map { Artist(id: 1, name: $0, sortName: $0) }
        return TrackRow(track: track, album: album, source: nil, asset: nil, artist: artist)
    }
}
