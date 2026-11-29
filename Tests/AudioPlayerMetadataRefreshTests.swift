import Foundation
import Testing

@testable import TonearmCore

/// Real report: editing a track's title/artist/album updated My Music but the
/// live queue, Now Playing and the Listen "Continue your …" card kept the old
/// snapshot — sometimes pairing the current track with another queue row's
/// album name. Refreshing the queue has to preserve each slot's occurrence
/// identity/origin and playback-only asset data while replacing library
/// metadata immediately.
@MainActor
@Suite struct AudioPlayerMetadataRefreshTests {
    @Test func testRefreshUpdatesEveryQueueOccurrenceAndKeepsPlaybackIdentity() {
        let player = AudioPlayer.makeForTesting()
        let firstAsset = asset(trackID: 1, url: "https://example.com/first.mp3")
        let first = row(
            id: 1, title: "Old Title", albumID: 10, albumTitle: "Old Album",
            artist: "Old Artist", asset: firstAsset)
        let second = row(
            id: 2, title: "Other Song", albumID: 10, albumTitle: "Old Album",
            artist: "Old Artist")
        player.queue = [first, second]
        let occurrences = player.queueOccurrences

        let refreshed = row(
            id: 1, title: "New Title", albumID: 11, albumTitle: "New Album",
            artist: "New Artist")
        player.applyMetadataUpdates([refreshed])

        #expect(player.queue[0].track.title == "New Title")
        #expect(player.queue[0].album?.title == "New Album")
        #expect(player.queue[0].artist?.name == "New Artist")
        #expect(player.queue[1].track.title == "Other Song",
                "editing one track must not touch another queue row")
        #expect(player.queueOccurrences == occurrences,
                "refreshing metadata must not change queue slot identities")
        #expect(player.queueEntries[0].origin == .context)
        #expect(player.queue[0].asset?.remoteURL == firstAsset.remoteURL,
                "the playing asset's resolved URL/headers must survive a metadata refresh")
    }

    @Test func testContinueListeningUsesTheRefreshedTrackAndDoesNotMixAlbumNames() throws {
        let player = AudioPlayer.makeForTesting()
        player.queue = [
            row(id: 1, title: "Old Title", albumID: 10, albumTitle: "Old Album",
                artist: "Old Artist"),
            row(id: 2, title: "Other Song", albumID: 10, albumTitle: "Old Album",
                artist: "Old Artist"),
        ]
        player.index = 0
        player.currentTime = 30
        player.duration = 200
        player.isPlaying = false

        let before = try #require(player.continueListeningPresentation)
        #expect(before.context == .album("Old Album"))

        player.applyMetadataUpdates([
            row(id: 1, title: "New Title", albumID: 11, albumTitle: "New Album",
                artist: "New Artist")
        ])

        let after = try #require(player.continueListeningPresentation)
        #expect(after.currentTrack.track.title == "New Title")
        #expect(after.currentTrack.album?.title == "New Album")
        #expect(after.currentTrack.artist?.name == "New Artist")
        #expect(after.context == .queue,
                "the queue now spans two albums, so it must not claim either album as its context")
    }

    private func asset(trackID: Int64, url: String) -> Asset {
        Asset(id: 1, trackId: trackID, kind: .remote, bookmark: nil, relPath: nil,
              remoteURL: url, altRemoteURL: nil, sizeBytes: 1024,
              contentSampleHash: nil, unsupportedReason: nil)
    }

    private func row(
        id: Int64, title: String, albumID: Int64, albumTitle: String,
        artist: String, asset: Asset? = nil
    ) -> TrackRow {
        let track = Track(
            id: id, albumId: albumID, sourceId: 1, title: title,
            trackNo: Int(id), discNo: nil, durationSec: 240, codec: "MP3",
            sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "\(id)",
            artistId: id)
        let album = Album(
            id: albumID, sourceId: 1, title: albumTitle, artist: artist,
            albumArtist: artist, genre: nil, year: nil, artworkId: nil)
        let artistRow = Artist(id: id, name: artist, sortName: artist)
        return TrackRow(
            track: track, album: album,
            source: Source(
                id: 1, kind: .local, iaIdentifier: nil, originalURL: nil,
                title: "Library", addedAt: Date(timeIntervalSince1970: 1),
                lastResolvedAt: nil, followUpdates: false, licenseText: nil,
                memberCapHit: false),
            asset: asset, artist: artistRow)
    }
}
