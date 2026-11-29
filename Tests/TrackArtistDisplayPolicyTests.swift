import Testing

@testable import TonearmCore

/// Real report: imported files with no tags showed their filename as the
/// artist on Listen/My Music. The import fallback is fixed separately, but
/// existing rows may still carry that duplicate in `track.artistId` or the
/// album artist. Display must treat a name that merely repeats the track
/// title as missing, while preserving the intentional "Various Artists"
/// compilation grouping.
@Suite struct TrackArtistDisplayPolicyTests {
    @Test func testAlbumArtistWinsForCompilations() {
        let row = row(title: "Track A", trackArtist: "Track Artist A",
                      albumArtist: "Various Artists")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == "Various Artists")
    }

    @Test func testDuplicateAlbumArtistFallsBackToTheRealTrackArtist() {
        let row = row(title: "Calming Nature 4k", trackArtist: "Real Artist",
                      albumArtist: "Calming Nature 4k")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == "Real Artist")
    }

    /// A shared folder import can have its album artist filled from a
    /// different track's filename. That must never override this track's own
    /// artist after the user edits it.
    @Test func testAlbumArtistFromAnotherTrackDoesNotOverrideTheTrackArtist() {
        let row = row(title: "Track B", trackArtist: "Real Artist B",
                      albumArtist: "Track A Filename")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == "Real Artist B")
    }

    @Test func testGenericImportAlbumArtistIsNotTrusted() {
        let row = row(title: "Song", trackArtist: nil,
                      albumTitle: "Local Files", albumArtist: "First Import Filename")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == nil)
    }

    @Test func testTrackArtistIsUsedWhenTheAlbumHasNoArtist() {
        let row = row(title: "Song", trackArtist: "Track Artist", albumArtist: nil)
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == "Track Artist")
    }

    @Test func testDuplicateNamesAreUnknownRatherThanEchoingTheTitle() {
        let row = row(title: "Calming Nature 4k", trackArtist: "Calming Nature 4k",
                      albumArtist: "Calming Nature 4k")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == nil)
    }

    @Test func testPlaceholderAndCaseVariantsCountAsMissing() {
        let row = row(title: "Calming Nature 4K", trackArtist: "unknown artist",
                      albumArtist: "calming nature 4k")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == nil)
    }

    @Test func testMissingEverythingIsNil() {
        let row = row(title: "Song", trackArtist: nil, albumArtist: nil)
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == nil)
    }

    private func row(
        title: String, trackArtist: String?, albumTitle: String = "Album",
        albumArtist: String?
    ) -> TrackRow {
        let album = Album(id: 1, sourceId: 1, title: albumTitle, artist: albumArtist,
                          albumArtist: albumArtist, genre: nil, year: nil, artworkId: nil)
        let track = Track(id: 1, albumId: 1, sourceId: 1, title: title,
                          trackNo: nil, discNo: nil, durationSec: 180,
                          codec: nil, sampleRate: nil, bitDepthOrBitrate: nil,
                          sortKey: title)
        let artist = trackArtist.map { Artist(id: 1, name: $0, sortName: $0) }
        return TrackRow(track: track, album: album, source: nil, asset: nil, artist: artist)
    }
}
