import Testing

@testable import TonearmCore

/// The edit sheet must start from the track's own metadata, never quietly
/// copy an album-level artist into the track when the user saves an
/// unrelated title fix.
@Suite struct TrackMetadataEditDraftTests {
    @Test func testDraftDoesNotBorrowTheAlbumArtist() {
        let row = row(title: "Calming Nature 4k", trackArtist: nil,
                      albumTitle: "Local Files", albumArtist: "Calming Nature 4k")
        let draft = TrackMetadataEditDraft(row: row)
        #expect(draft.title == "Calming Nature 4k")
        #expect(draft.artist == "")
        #expect(draft.album == "Local Files")
    }

    @Test func testDraftPrefersTheTrackArtist() {
        let row = row(title: "Song", trackArtist: "Track Artist",
                      albumTitle: "Album", albumArtist: "Album Artist")
        let draft = TrackMetadataEditDraft(row: row)
        #expect(draft.artist == "Track Artist")
        #expect(draft.album == "Album")
    }

    private func row(
        title: String,
        trackArtist: String?,
        albumTitle: String?,
        albumArtist: String?
    ) -> TrackRow {
        let album = albumTitle.map {
            Album(id: 1, sourceId: 1, title: $0, artist: albumArtist,
                  albumArtist: albumArtist, genre: nil, year: nil, artworkId: nil)
        }
        let track = Track(id: 1, albumId: album?.id, sourceId: 1, title: title,
                          trackNo: nil, discNo: nil, durationSec: 180,
                          codec: nil, sampleRate: nil, bitDepthOrBitrate: nil,
                          sortKey: title)
        let artist = trackArtist.map { Artist(id: 1, name: $0, sortName: $0) }
        return TrackRow(track: track, album: album, source: nil, asset: nil, artist: artist)
    }
}
