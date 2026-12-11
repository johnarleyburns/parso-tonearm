#if !os(watchOS)
import AVFoundation
import Foundation
import Testing
@testable import TonearmCore

/// The unified Apple Music contract: MusicKit items are queue/playlist members,
/// not a parallel session. These tests cover the pure model, the hidden
/// persistence rows, and AudioPlayer's engine routing with a fake engine.
@Suite struct UnifiedAppleMusicIntegrationTests {

    // MARK: - Reference model

    @Test func testAppleMusicReferenceRoundTripsThroughItsLocator() throws {
        let reference = AppleMusicTrackReference(
            songID: "1440833098",
            title: "Everything In Its Right Place",
            artistName: "Radiohead",
            albumTitle: "Kid A",
            albumID: "1097861387",
            artistID: "657515",
            artworkURL: "https://is1-ssl.mzstatic.com/image/thumb/example/600x600bb.jpg",
            duration: 251)

        let restored = try #require(AppleMusicTrackReference(locator: reference.locator))
        #expect(restored.songID == reference.songID)
        #expect(restored.locator == "applemusic://song/1440833098")
        #expect(restored.id == "1440833098")
        #expect(reference.locator == "applemusic://song/1440833098")
        #expect(reference.duration == 251)
    }

    @Test func testAppleMusicReferenceRejectsForeignAndEmptyLocators() {
        #expect(AppleMusicTrackReference(locator: "") == nil)
        #expect(AppleMusicTrackReference(locator: "https://music.apple.com/song/1") == nil)
        #expect(AppleMusicTrackReference(locator: "applemusic://album/1") == nil)
        #expect(AppleMusicTrackReference(locator: "applemusic://song/") == nil)
        #expect(AppleMusicTrackReference(locator: "applemusic://song/%20") == nil)
        #expect(AppleMusicTrackReference.songID(fromLocator: "applemusic://song/a%20b") == "a b")
    }

    @Test func testAppleMusicAvailabilityOnlyRejectsUnresolvedOrUnauthorizedItems() {
        #expect(AppleMusicAvailabilityPolicy.availability(
            isAuthorized: false,
            resolvedFromCatalog: false, resolvedFromLibrary: false) == .notAuthorized)
        #expect(AppleMusicAvailabilityPolicy.availability(
            isAuthorized: true,
            resolvedFromCatalog: true, resolvedFromLibrary: false) == .playable,
                "a catalog match may be an owned purchase; MusicKit decides at play time")
        #expect(AppleMusicAvailabilityPolicy.availability(
            isAuthorized: true,
            resolvedFromCatalog: false, resolvedFromLibrary: false) == .unavailable)
        #expect(AppleMusicAvailabilityPolicy.availability(
            isAuthorized: true,
            resolvedFromCatalog: false, resolvedFromLibrary: true) == .playable)
        #expect(AppleMusicAvailabilityPolicy.availability(
            isAuthorized: true,
            resolvedFromCatalog: true, resolvedFromLibrary: true) == .playable)
    }

    @Test func testUnavailableCopyIsExplicitAndNamesTheTrack() {
        let notice = PlaybackNotice.unavailableAppleMusic(
            title: "Removed Song", reason: .unavailable)
        #expect(notice.title.contains("Removed Song"))
        #expect(notice.message.contains("no longer available"))
        #expect(!notice.message.isEmpty)

        let lapsed = PlaybackNotice.unavailableAppleMusic(
            title: "Catalog Song", reason: .subscriptionRequired)
        #expect(lapsed.message.contains("subscription"))

        let denied = PlaybackNotice.unavailableAppleMusic(
            title: "Any Song", reason: .notAuthorized)
        #expect(denied.message.contains("Apple Music access"))
    }

    // MARK: - Hidden rows and mixed playlists

    @Test func testAppleMusicUpsertIsHiddenFromTheLibraryButVisibleToPlaylists() async throws {
        let store = try LibraryStore(inMemory: true)
        let reference = Self.reference(id: "42", title: "Mixed In", album: "Shared Album")

        let first = try await store.upsertAppleMusicTrack(reference)
        let second = try await store.upsertAppleMusicTrack(reference)

        #expect(first.id == second.id, "the same Apple Music song must not create duplicate rows")
        #expect(first.track.syncID == "applemusic:song/42")
        #expect(first.asset?.kind == .appleMusic)
        #expect(first.asset?.remoteURL == reference.locator)
        #expect(first.asset?.persistedArtworkURL == reference.artworkURL)
        #expect(first.album?.title == "Shared Album")
        #expect(first.source?.kind == .appleMusic)

        // Hidden from every library projection.
        let catalogRows = try await store.allTrackRows()
        let recentlyAdded = try await store.recentlyAddedRows()
        let searchHits = try await store.search("Mixed In")
        let genres = try await store.genres()
        #expect(catalogRows.isEmpty)
        #expect(recentlyAdded.isEmpty)
        #expect(searchHits.isEmpty)
        #expect(genres.isEmpty)

        // Still available for queue/playlist hydration by id.
        let hydrated = try #require(try await store.trackRow(id: first.id))
        #expect(hydrated.track.title == "Mixed In")

        // A mixed playlist keeps the Apple Music row.
        var playlist = Playlist(id: nil, title: "Mixed", kind: .manual, folderBookmark: nil,
                                watch: false)
        playlist = try await store.insertPlaylist(playlist)
        try await store.addToPlaylist(playlistId: try #require(playlist.id), trackId: first.id)
        let items = try await store.playlistItems(playlistId: try #require(playlist.id))
        #expect(items.map(\.id) == [first.id])
    }

    @Test func testAppleMusicUpsertRefreshesMetadataInPlace() async throws {
        let store = try LibraryStore(inMemory: true)
        let original = try await store.upsertAppleMusicTrack(
            Self.reference(id: "77", title: "Old Title", album: "Old Album"))
        let refreshed = try await store.upsertAppleMusicTrack(
            Self.reference(id: "77", title: "New Title", album: "New Album"))

        #expect(refreshed.id == original.id)
        #expect(refreshed.track.title == "New Title")
        #expect(refreshed.album?.title == "New Album")
        let rows = try await store.allTrackRows()
        #expect(rows.isEmpty)
    }

    @Test func testAppleMusicUpsertNeverErasesRememberedArtwork() async throws {
        let store = try LibraryStore(inMemory: true)
        let withArtwork = Self.reference(id: "78", title: "Covered", album: "Album")
        let first = try await store.upsertAppleMusicTrack(withArtwork)
        #expect(first.asset?.persistedArtworkURL == withArtwork.artworkURL)

        let noArtwork = AppleMusicTrackReference(
            songID: "78",
            title: "Covered",
            artistName: "Test Artist",
            albumTitle: "Album",
            artworkURL: nil,
            duration: 200)
        let refreshed = try await store.upsertAppleMusicTrack(noArtwork)
        #expect(refreshed.asset?.persistedArtworkURL == withArtwork.artworkURL,
                "a later MusicKit response without artwork must not erase the stored cover")
    }

    @Test func testHiddenAppleMusicRowNeverEntersSourceManagement() async throws {
        let store = try LibraryStore(inMemory: true)
        _ = try await store.upsertAppleMusicTrack(Self.reference(id: "1", title: "One", album: "A"))
        _ = try await store.upsertAppleMusicTrack(Self.reference(id: "2", title: "Two", album: "A"))

        let sources = try await store.allSources()
        let rows = try await store.allTrackRows()
        #expect(sources.isEmpty)
        #expect(rows.isEmpty)
    }

    // MARK: - Engine routing

    @MainActor
    @Test func testAppleMusicQueueItemStartsTheAppleMusicEngine() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false

        player.play(tracks: [Self.appleMusicRow(id: "10")], startAt: 0)
        await eventually { engine.playCalls.count == 1 && player.isPlaying }

        #expect(engine.playCalls == ["10@0.0"])
        #expect(player.isPlaying)
        #expect(player.queue.count == 1)
        #expect(player.currentTrack?.asset?.kind == .appleMusic)
        #expect(player.duration == 200)
        #expect(player.playbackStartGeneration == 1)
    }

    @MainActor
    @Test func testPauseResumeAndSeekRouteToTheAppleMusicEngine() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false

        player.play(tracks: [Self.appleMusicRow(id: "11")], startAt: 0)
        await eventually { engine.playCalls.count == 1 }

        player.pausePlayback()
        #expect(engine.pauseCount == 1)
        #expect(!player.isPlaying)

        player.resumePlayback()
        await eventually { engine.resumeCount == 1 && player.isPlaying }
        #expect(player.isPlaying)

        player.seek(to: 42.5)
        #expect(engine.seekCalls == [42.5])
        #expect(abs(player.currentTime - 42.5) < 0.001)

        // The engine reports real elapsed time back into the unified state.
        player.appleMusicPlaybackProgress(time: 55, duration: 200)
        #expect(abs(player.currentTime - 55) < 0.001)
        #expect(player.duration == 200)
    }

    @MainActor
    @Test func testStartingALocalItemStopsAppleMusicAndRelaunchesTheLocalEngine() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false
        player.prefetchDepth = 0
        player.prefetchLoaderEnabled = false
        player.ordinaryBuildItemHook = { _ in
            (AVPlayerItem(url: URL(fileURLWithPath: "/tmp/tonearm-apple-music-test.mp3")), nil)
        }

        player.play(tracks: [Self.appleMusicRow(id: "12")], startAt: 0)
        await eventually { engine.playCalls.count == 1 }

        player.appendToQueue(Self.localRow(id: 900))
        player.next()
        #expect(engine.stopCount >= 1)
        #expect(player.currentTrack?.id == 900)
        #expect(player.currentTrack?.asset?.kind == .remote)
    }

    @MainActor
    @Test func testAppleMusicEndAdvancesTheUnifiedQueueExactlyOnce() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false
        player.prefetchDepth = 0
        player.prefetchLoaderEnabled = false
        player.ordinaryBuildItemHook = { _ in
            (AVPlayerItem(url: URL(fileURLWithPath: "/tmp/tonearm-apple-music-test.mp3")), nil)
        }

        player.play(tracks: [Self.appleMusicRow(id: "13"), Self.localRow(id: 901)], startAt: 0)
        await eventually { engine.playCalls.count == 1 }

        player.appleMusicPlaybackEnded()
        player.appleMusicPlaybackEnded()
        #expect(player.index == 1)
        #expect(player.currentTrack?.id == 901)
        #expect(engine.stopCount >= 1)
    }

    @MainActor
    @Test func testUnplayableAppleMusicItemNotifiesWithoutAdvancingTheQueue() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        engine.playError = .trackUnavailable
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false

        player.play(tracks: [Self.appleMusicRow(id: "14"), Self.localRow(id: 902)], startAt: 0)
        await eventually { player.playbackNotice != nil }

        #expect(player.index == 0)
        #expect(!player.isPlaying)
        #expect(player.playbackNotice?.title.contains("Gone Song") == true)
        #expect(player.playbackNotice?.message.contains("no longer available") == true)
        #expect(engine.playCalls.count == 1, "a failed attempt must not silently skip to the next row")
        #expect(engine.stopCount >= 1, "a failed attempt must silence MusicKit")

        // A late MusicKit state/progress callback from the failed attempt must
        // not make the transport claim playback started behind the alert.
        player.appleMusicPlaybackStateChanged(isPlaying: true)
        player.appleMusicPlaybackProgress(time: 30, duration: 200)
        #expect(!player.isPlaying)
        #expect(player.currentTime == 0)
    }

    @MainActor
    @Test func testPausedRestoreDoesNotContactTheAppleMusicEngineUntilResume() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false

        player.queue = [Self.appleMusicRow(id: "15")]
        player.loadCurrent(autoplay: false)

        #expect(engine.playCalls.isEmpty)
        #expect(!player.isPlaying)
        #expect(player.currentTrack?.asset?.kind == .appleMusic)
        #expect(player.duration == 200)

        player.resumePlayback()
        await eventually { engine.playCalls.count == 1 && player.isPlaying }
        #expect(player.isPlaying)
    }

    @MainActor
    @Test func testFailedRestoreAttemptIsReportedOnlyWhenPlaybackIsRequested() async throws {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        engine.playError = .subscriptionRequired
        player.appleMusicEngine = engine
        player.keepPlayingEnabled = false

        player.queue = [Self.appleMusicRow(id: "16")]
        player.loadCurrent(autoplay: false)
        #expect(player.playbackNotice == nil, "restoring a paused queue is not a play attempt")

        player.resumePlayback()
        await eventually { player.playbackNotice != nil }
        #expect(player.playbackNotice?.message.contains("subscription") == true)
        #expect(!player.isPlaying)
    }

    @MainActor
    @Test func testMixedQueueSnapshotKeepsAppleMusicAndLocalOccurrences() throws {
        let player = AudioPlayer.makeForTesting()
        let persistence = InMemoryPlaybackStatePersistence()
        player.persistor = PlaybackPositionPersistor(stateStore: persistence)
        player.keepPlayingEnabled = false

        player.queue = [Self.appleMusicRow(id: "17"), Self.localRow(id: 903)]
        player.persist(reason: .transportEvent)

        let snapshot = try #require(persistence.load())
        #expect(snapshot.trackIDs == [17, 903])
        #expect(snapshot.currentIndex == 0)
    }

    // MARK: - Queue continuation after an Apple Music track

    /// Regression: `maybeExtendKeepPlayingQueue()` used to return immediately
    /// for any queue containing an Apple Music row, so a one-song Play Now had
    /// no context and ended in dead air. Keep Playing now extends it exactly
    /// like any other queue.
    @MainActor
    @Test func testKeepPlayingExtendsAQueueAfterAnAppleMusicTrack() async {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.prefetchDepth = 0
        player.prefetchLoaderEnabled = false
        player.ordinaryBuildItemHook = { _ in
            (AVPlayerItem(url: URL(fileURLWithPath: "/tmp/tonearm-apple-music-test.mp3")), nil)
        }
        player.keepPlayingFallbackOrder = { $0 }
        player.keepPlayingLibrary = Self.keepPlayingLibrary(
            [Self.localRow(id: 950), Self.localRow(id: 951)])

        player.keepPlayingEnabled = false
        player.play(tracks: [Self.appleMusicRow(id: "20")], startAt: 0, source: .library)
        player.keepPlayingEnabled = true
        await player.extendKeepPlayingQueueForTesting()

        #expect(player.queue.map(\.id) == [20, 950, 951])
        let tailIsKeepPlaying = player.queueEntries.dropFirst().allSatisfy {
            $0.origin.isKeepPlaying
        }
        #expect(tailIsKeepPlaying)
    }

    /// Loading an Apple Music row must arm Keep Playing immediately. MusicKit
    /// reports no end-of-song event, so an extension that only started when
    /// the song ended would always miss the boundary.
    @MainActor
    @Test func testLoadingAnAppleMusicTrackArmsKeepPlayingBeforeTheSongEnds() async {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.prefetchDepth = 0
        player.prefetchLoaderEnabled = false
        player.ordinaryBuildItemHook = { _ in
            (AVPlayerItem(url: URL(fileURLWithPath: "/tmp/tonearm-apple-music-test.mp3")), nil)
        }
        player.keepPlayingFallbackOrder = { $0 }
        player.keepPlayingLibrary = Self.keepPlayingLibrary(
            [Self.localRow(id: 950), Self.localRow(id: 951)])
        player.keepPlayingEnabled = true

        player.play(tracks: [Self.appleMusicRow(id: "21")], startAt: 0, source: .library)

        await eventually { player.queue.map(\.id) == [21, 950, 951] }
        #expect(player.playbackNotice == nil, "the continuation is not a failure")
    }

    /// Manual entries always come before Keep Playing's tail, including after
    /// an Apple Music song: choosing something yourself is never queued behind
    /// automatic picks.
    @MainActor
    @Test func testManualQueueEntriesPlayBeforeKeepPlayingAfterAnAppleMusicTrack() async {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.prefetchDepth = 0
        player.prefetchLoaderEnabled = false
        player.ordinaryBuildItemHook = { _ in
            (AVPlayerItem(url: URL(fileURLWithPath: "/tmp/tonearm-apple-music-test.mp3")), nil)
        }
        player.keepPlayingFallbackOrder = { $0 }
        player.keepPlayingLibrary = Self.keepPlayingLibrary(
            [Self.localRow(id: 950), Self.localRow(id: 951)])

        player.keepPlayingEnabled = false
        player.play(tracks: [Self.appleMusicRow(id: "22")], startAt: 0, source: .library)
        player.keepPlayingEnabled = true
        await player.extendKeepPlayingQueueForTesting()
        #expect(player.queue.map(\.id) == [22, 950, 951])

        player.appendToQueue(Self.localRow(id: 970))
        #expect(player.queue.map(\.id) == [22, 970, 950, 951],
                "Add to Queue must land ahead of the automatic tail")

        player.next()
        #expect(player.currentTrack?.id == 970)
    }

    /// The boundary itself must never be dead air: if no continuation was
    /// appended yet, `next()` waits for the in-flight extension and resumes
    /// as soon as real rows land.
    @MainActor
    @Test func testAppleMusicQueueBoundaryWaitsForKeepPlayingInsteadOfGoingSilent() async {
        let player = AudioPlayer.makeForTesting()
        let engine = FakeAppleMusicEngine()
        player.appleMusicEngine = engine
        player.prefetchDepth = 0
        player.prefetchLoaderEnabled = false
        player.ordinaryBuildItemHook = { _ in
            (AVPlayerItem(url: URL(fileURLWithPath: "/tmp/tonearm-apple-music-test.mp3")), nil)
        }
        player.keepPlayingFallbackOrder = { $0 }
        player.keepPlayingLibrary = Self.keepPlayingLibrary(
            [Self.localRow(id: 950), Self.localRow(id: 951)])

        player.keepPlayingEnabled = false
        player.play(tracks: [Self.appleMusicRow(id: "23")], startAt: 0, source: .library)
        await eventually { engine.playCalls.count == 1 && player.isPlaying }
        player.keepPlayingEnabled = true

        player.appleMusicPlaybackEnded()

        await eventually { player.currentTrack?.id == 950 && player.isPlaying }
        #expect(player.index == 1)
        #expect(player.queue.map(\.id) == [23, 950, 951])
    }

    // MARK: - Fixtures

    /// A Keep Playing library backed by exactly these rows, so the Apple Music
    /// continuation tests never depend on the shared on-disk store.
    private static func keepPlayingLibrary(_ rows: [TrackRow]) -> KeepPlayingLibrary {
        KeepPlayingLibrary(
            allTrackRows: { rows },
            tracksForSource: { _ in rows },
            trackRow: { id in rows.first { $0.track.id == id } },
            excludedTrackIDs: { [] },
            djLoadTrackInfo: { _ in [:] })
    }

    private static func reference(id: String, title: String, album: String) -> AppleMusicTrackReference {
        AppleMusicTrackReference(
            songID: id,
            title: title,
            artistName: "Test Artist",
            albumTitle: album,
            albumID: "album-\(id)",
            artistID: "artist-1",
            artworkURL: "https://example.com/\(id).jpg",
            duration: 200)
    }

    private static func appleMusicRow(id: String) -> TrackRow {
        let trackID = Int64(id) ?? 1
        let source = Source(
            id: 500, kind: .appleMusic, iaIdentifier: nil, originalURL: nil,
            title: "Apple Music", addedAt: Date(), lastResolvedAt: nil,
            followUpdates: false, licenseText: nil, memberCapHit: false)
        let album = Album(id: 500, sourceId: 500, title: "Kid A", artist: "Test Artist")
        let track = Track(
            id: trackID, albumId: 500, sourceId: 500, title: "Gone Song",
            trackNo: 1, discNo: nil, durationSec: 200, codec: nil, sampleRate: nil,
            bitDepthOrBitrate: nil, sortKey: "gone", artistId: nil,
            syncID: "applemusic:song/\(id)")
        let asset = Asset(
            id: trackID, trackId: trackID, kind: .appleMusic, bookmark: nil,
            relPath: nil, remoteURL: "applemusic://song/\(id)", altRemoteURL: nil,
            sizeBytes: nil, unsupportedReason: nil,
            persistedArtworkURL: "https://example.com/\(id).jpg")
        return TrackRow(track: track, album: album, source: source, asset: asset)
    }

    private static func localRow(id: Int64) -> TrackRow {
        let source = Source(
            id: 600, kind: .local, iaIdentifier: nil, originalURL: nil,
            title: "Local Files", addedAt: Date(), lastResolvedAt: nil,
            followUpdates: false, licenseText: nil, memberCapHit: false)
        let album = Album(id: 600, sourceId: 600, title: "Local", artist: "Artist")
        let track = Track(
            id: id, albumId: 600, sourceId: 600, title: "Local \(id)",
            trackNo: 1, discNo: nil, durationSec: 120, codec: "MP3", sampleRate: nil,
            bitDepthOrBitrate: nil, sortKey: "local")
        let asset = Asset(
            id: id, trackId: id, kind: .remote, bookmark: nil, relPath: nil,
            remoteURL: "https://example.com/local\(id).mp3", altRemoteURL: nil,
            sizeBytes: nil, unsupportedReason: nil)
        return TrackRow(track: track, album: album, source: source, asset: asset)
    }

    @MainActor
    private func eventually(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            await Task.yield()
        }
        Issue.record("condition was never satisfied")
    }
}

@MainActor
private final class FakeAppleMusicEngine: AppleMusicPlaybackEngine {
    var appleMusicIsAuthorized = true
    var appleMusicCanPlayCatalogContent = true
    var playError: AppleMusicPlaybackError?
    private(set) var playCalls: [String] = []
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0
    private(set) var stopCount = 0
    private(set) var seekCalls: [Double] = []

    func playAppleMusic(_ reference: AppleMusicTrackReference, startAt: Double) async throws {
        playCalls.append("\(reference.songID)@\(startAt)")
        if let playError { throw playError }
    }

    func pauseAppleMusic() { pauseCount += 1 }

    func resumeAppleMusic() async throws {
        if let playError { throw playError }
        resumeCount += 1
    }

    func stopAppleMusic() { stopCount += 1 }

    func seekAppleMusic(to seconds: Double) { seekCalls.append(seconds) }
}
#endif
