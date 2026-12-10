#if !os(watchOS)
import Foundation
import Testing
@testable import TonearmCore

/// The Watch app is a remote for the Platterhead library. Apple Music rows
/// share the phone's unified queue, so their exclusion has to happen at the
/// snapshot boundary — never by relying on the Watch to ignore them.
@Suite struct WatchAppleMusicExclusionTests {

    @Test func testMixedQueueOmitsAppleMusicRowsAndRemapsTheCurrentIndex() {
        let first = row(id: 1, kind: .remote)
        let apple = row(id: 2, kind: .appleMusic)
        let current = row(id: 3, kind: .remote)

        let projected = WatchPlaybackQueueProjection.project(
            queue: [first, apple, current], index: 2)

        #expect(projected?.queue.map(\.id) == [1, 3])
        #expect(projected?.index == 1)
    }

    @Test func testAppleMusicCurrentItemYieldsNoWatchSession() {
        let local = row(id: 4, kind: .remote)
        let apple = row(id: 5, kind: .appleMusic)

        #expect(WatchPlaybackQueueProjection.project(queue: [local, apple], index: 1) == nil)
        #expect(WatchPlaybackQueueProjection.project(queue: [apple], index: 0) == nil)
    }

    @Test func testQueueWithoutAppleMusicIsUnchanged() {
        let first = row(id: 6, kind: .localRef)
        let second = row(id: 7, kind: .remote)

        let projected = WatchPlaybackQueueProjection.project(
            queue: [first, second], index: 1)

        #expect(projected?.queue.map(\.id) == [6, 7])
        #expect(projected?.index == 1)
    }

    @Test func testEmptyQueueProjectsToAnEmptySession() {
        let projected = WatchPlaybackQueueProjection.project(queue: [], index: 0)
        #expect(projected?.queue.isEmpty == true)
        #expect(projected?.index == 0)
    }

    // MARK: - Fixtures

    private func row(id: Int64, kind: AssetKind) -> TrackRow {
        let sourceKind: SourceKind = kind == .appleMusic ? .appleMusic : .local
        let source = Source(
            id: 700, kind: sourceKind, iaIdentifier: nil, originalURL: nil,
            title: sourceKind == .appleMusic ? "Apple Music" : "Local Files",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false)
        let album = Album(id: 700, sourceId: 700, title: "Album", artist: "Artist")
        let track = Track(
            id: id, albumId: 700, sourceId: 700, title: "Track \(id)",
            trackNo: 1, discNo: nil, durationSec: 120, codec: "MP3",
            sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "track")
        let asset = Asset(
            id: id, trackId: id, kind: kind, bookmark: nil, relPath: nil,
            remoteURL: kind == .appleMusic
                ? "applemusic://song/\(id)"
                : "https://example.com/\(id).mp3",
            altRemoteURL: nil, sizeBytes: nil, unsupportedReason: nil)
        return TrackRow(track: track, album: album, source: source, asset: asset)
    }
}
#endif
