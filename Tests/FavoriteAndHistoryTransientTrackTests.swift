import Foundation
import Testing
import GRDB
@testable import TonearmCore

/// Documents the DB-level invariant behind the Google-Drive "favorited and played a track but it
/// never showed up in Favorites or Jump Back In" bug fix: both `favorite.trackId` and
/// `play_history.trackId` have a foreign key to `track(id)`, so writing against a transient,
/// not-yet-persisted id (a browsed-but-never-imported remote row's negative `TrackRow.id`) must
/// fail rather than silently landing on an id that will never become the track's real, lasting
/// one — exactly the same invariant `Tests/CustomArtworkTests.swift` already documents for
/// `custom_artwork.trackId`. This is why `AppState.toggleFavorite` and
/// `SourceDetailView+Remote.swift`'s `playRemote` now persist the row first (see the source-
/// inspection tests in `FavoriteAndHistoryGuardOrderingTests` below for that ordering, since
/// exercising those AppState-level call sites directly would need a live remote provider).
@Suite struct FavoriteAndHistoryTransientTrackTests {
    private func makeStore() throws -> LibraryStore {
        try LibraryStore(inMemory: true)
    }

    private func seedTrack(_ store: LibraryStore, sourceTitle: String = "Src") async throws -> Int64 {
        let source = try await store.insertSource(
            Source(id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
                   title: sourceTitle, addedAt: Date(), lastResolvedAt: nil,
                   followUpdates: false, licenseText: nil, memberCapHit: false,
                   localIsFolder: false, artworkTrackId: nil))
        let sourceId = try #require(source.id)
        let track = try await store.insertTrack(
            Track(id: nil, albumId: nil, sourceId: sourceId, title: "Track",
                  trackNo: 1, discNo: nil, durationSec: nil, codec: nil,
                  sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "a"))
        return try #require(track.id)
    }

    @Test func testRecordPlayFailsForATransientNonExistentTrackId() async throws {
        let store = try makeStore()
        let transientId: Int64 = -1
        do {
            try await store.recordPlay(trackId: transientId)
            Issue.record("expected a foreign-key violation for a transient/non-existent trackId")
        } catch {
            // Expected: GRDB surfaces the FK constraint failure.
        }
        let recent = try await store.recentlyPlayedRows()
        #expect(recent.isEmpty)
    }

    @Test func testSetFavoriteFailsForATransientNonExistentTrackId() async throws {
        let store = try makeStore()
        let transientId: Int64 = -1
        do {
            try await store.setFavorite(trackId: transientId, true)
            Issue.record("expected a foreign-key violation for a transient/non-existent trackId")
        } catch {
            // Expected: GRDB surfaces the FK constraint failure.
        }
        let favorites = try await store.favoriteRows()
        #expect(favorites.isEmpty)
    }

    /// The positive path, once the track is a real, persisted row (exactly what
    /// `persistRemoteTrack` produces before these writes now happen).
    @Test func testRecordPlayAndSetFavoriteSucceedOncePersisted() async throws {
        let store = try makeStore()
        let trackId = try await seedTrack(store)

        try await store.recordPlay(trackId: trackId)
        let recent = try await store.recentlyPlayedRows()
        #expect(recent.map(\.id) == [trackId])

        try await store.setFavorite(trackId: trackId, true)
        let favorites = try await store.favoriteRows()
        #expect(favorites.map(\.id) == [trackId])
    }

    @Test func testClearPlayHistoryEmptiesBothRecentlyPlayedAndTheRawEventLog() async throws {
        let store = try makeStore()
        let trackId = try await seedTrack(store)
        try await store.recordPlay(trackId: trackId)
        try await store.recordPlay(trackId: trackId)
        let recentBefore = try await store.recentlyPlayedRows()
        #expect(!recentBefore.isEmpty)
        let eventsBefore = try await store.allPlayEvents()
        #expect(!eventsBefore.isEmpty)

        try await store.clearPlayHistory()

        let recentAfter = try await store.recentlyPlayedRows()
        #expect(recentAfter.isEmpty, "Jump Back In must be empty after clearing")
        let eventsAfter = try await store.allPlayEvents()
        #expect(eventsAfter.isEmpty, "Listening Stats' event source is also emptied (disclosed side effect)")
    }

    @Test func testClearPlayHistoryLeavesFavoritesAndTracksUntouched() async throws {
        let store = try makeStore()
        let trackId = try await seedTrack(store)
        try await store.recordPlay(trackId: trackId)
        try await store.setFavorite(trackId: trackId, true)
        try await store.clearPlayHistory()
        let favorites = try await store.favoriteRows()
        #expect(favorites.count == 1, "clearing play history must not touch favorites")
    }
}

/// Source-inspection coverage for the two AppState/UI-layer call sites, mirroring the
/// established pattern in `Tests/WatchAVPlayerItemTests.swift` for the same class of bug —
/// exercising these directly would need a live remote provider (Google Drive OAuth, a real
/// folder listing), so this pins the actual persist-before-write/play ordering in source instead,
/// per CLAUDE.md's "narrowest reliable alternative" when full automated coverage isn't practical.
@Suite struct FavoriteAndHistoryGuardOrderingTests {
    @Test func testToggleFavoritePersistsATransientRowFirstAndNeverOptimisticallyUpdatesOnFailure() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/App/AppState+FavoritesPlaylists.swift"),
            encoding: .utf8)
        let persist = try #require(source.range(of: "if target.id < 0 {"))
        let write = try #require(source.range(of: "try await store.setFavorite(trackId: target.id, makeFavorite)"))
        #expect(persist.lowerBound < write.lowerBound,
            "a transient row's id must be persisted before writing the favorite")
        #expect(!source.contains("try? await store.setFavorite"),
            "the write must not swallow a failure and then optimistically update favoriteIds anyway")
    }

    @Test func testPlayRemotePersistsTheStartingTrackBeforeHandingOffToThePlayer() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Sources/SourceDetailView+Remote.swift"),
            encoding: .utf8)
        let persist = try #require(source.range(of: "await appState.persistRemoteTrack(rows[startIndex], prefetchBytes: false)"))
        let play = try #require(source.range(of: "AudioPlayer.shared.play(tracks: rows, startAt: startIndex"))
        #expect(persist.lowerBound < play.lowerBound,
            "the starting track must be persisted before playback begins, so its play history/favorite can be recorded")
    }

    /// Real report: re-browsing to and replaying/favoriting the same remote file in quick
    /// succession (a double-tap, or tapping again before the first attempt's feedback arrives)
    /// could run two `persistRemoteTrack` calls for the same provider node concurrently, neither
    /// seeing the other's not-yet-committed insert — a genuine duplicate track. Pins that a
    /// second call for the same identity key awaits the first one's own in-flight work, rather
    /// than exercising the real race directly (needs a live remote provider + precise timing, per
    /// this file's own established pattern above).
    @Test func testPersistRemoteTrackAwaitsAnInFlightCallForTheSameIdentityInsteadOfRacingIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/App/AppState+Downloads.swift"),
            encoding: .utf8)
        let guardCheck = try #require(source.range(of: "if let inFlight = pendingRemotePersists[identityKey]"))
        let awaitExisting = try #require(source.range(of: "return await inFlight.value"))
        let startNewTask = try #require(source.range(of: "pendingRemotePersists[identityKey] = task"))
        let cleanup = try #require(source.range(of: "pendingRemotePersists[identityKey] = nil"))
        #expect(guardCheck.lowerBound < awaitExisting.lowerBound,
            "an in-flight call for the same identity must be checked and awaited, not re-started")
        #expect(awaitExisting.lowerBound < startNewTask.lowerBound,
            "the in-flight-await branch must come before a new task is ever registered")
        #expect(startNewTask.lowerBound < cleanup.lowerBound,
            "the identity key must be cleared again after the new task finishes, or every later call for it would hang")
    }
}

@Suite struct JumpBackInClearSourceTests {
    private func myMusicSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/Features/MyMusic/MyMusicView.swift"),
                          encoding: .utf8)
    }

    @Test func testJumpBackInClearButtonExistsCallsClearPlayHistoryAndIsConfirmedBeforeDestroying() throws {
        let source = try myMusicSource()
        #expect(source.contains("mymusic.content.jumpBackIn"))
        #expect(source.contains("clearAction: { showClearRecentConfirm = true }"))
        #expect(source.contains("mymusic.jumpBackIn.clearConfirm"))
        #expect(source.contains("store.clearPlayHistory()"))
        #expect(source.contains("role: .destructive"))
        #expect(source.contains(".sensoryFeedback(.warning, trigger: showClearRecentConfirm)"))
        let clearButton = try #require(source.range(of: "clearAction: { showClearRecentConfirm = true }"))
        let destructiveCall = try #require(source.range(of: "store.clearPlayHistory()"))
        #expect(clearButton.lowerBound < destructiveCall.lowerBound)
    }

    @Test func testFavoritesCollectionDoesNotOptIntoClear() throws {
        let source = try myMusicSource()
        // Anchor on the Favorites content itself, not the scope-picker title
        // switch (which also has a `case .favorites:` earlier in the file).
        let contentStart = try #require(source.range(of: "identifier: \"mymusic.content.favorites\""))
        let end = try #require(source.range(of: "case .artists, .albums, .songs, .genres:",
                                            range: contentStart.lowerBound..<source.endIndex))
        #expect(!source[contentStart.lowerBound..<end.lowerBound].contains("clearAction:"))
        #expect(source[contentStart.lowerBound..<end.lowerBound].contains("showNeverRecommend: true"))
    }
}

@Suite struct JumpBackInDismissalTests {
    private func seed(_ store: LibraryStore) async throws -> Int64 {
        let source = try await store.insertSource(
            Source(id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
                   title: "Src", addedAt: Date(), lastResolvedAt: nil,
                   followUpdates: false, licenseText: nil, memberCapHit: false,
                   localIsFolder: false, artworkTrackId: nil))
        let track = try await store.insertTrack(
            Track(id: nil, albumId: nil, sourceId: try #require(source.id), title: "Track",
                  trackNo: 1, discNo: nil, durationSec: nil, codec: nil,
                  sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "a"))
        return try #require(track.id)
    }

    @Test func testDismissedTrackIsExcludedFromJumpBackIn() async throws {
        let store = try LibraryStore(inMemory: true)
        let id = try await seed(store)
        try await store.recordPlay(trackId: id)
        var rows = try await store.recentlyPlayedRows()
        #expect(rows.map(\.id) == [id])
        try await store.dismissFromJumpBackIn(trackId: id)
        rows = try await store.recentlyPlayedRows()
        #expect(rows.isEmpty)
    }

    @Test func testPlayingADismissedTrackAgainBringsItBackToJumpBackIn() async throws {
        let store = try LibraryStore(inMemory: true)
        let id = try await seed(store)
        try await store.recordPlay(trackId: id)
        try await store.dismissFromJumpBackIn(trackId: id)
        try await Task.sleep(nanoseconds: 20_000_000)
        try await store.recordPlay(trackId: id)
        let rows = try await store.recentlyPlayedRows()
        #expect(rows.map(\.id) == [id])
    }

    @Test func testDismissalNeverTouchesPlayHistoryOrListeningStats() async throws {
        let store = try LibraryStore(inMemory: true)
        let id = try await seed(store)
        try await store.recordPlay(trackId: id)
        try await store.recordPlay(trackId: id)
        let before = try await store.allPlayEvents()
        try await store.dismissFromJumpBackIn(trackId: id)
        let after = try await store.allPlayEvents()
        #expect(before == after)
        #expect(after.count == 2)
    }

    @Test func testRedismissingAnAlreadyDismissedTrackUpsertsRatherThanDuplicating() async throws {
        let store = try LibraryStore(inMemory: true)
        let id = try await seed(store)
        try await store.recordPlay(trackId: id)
        try await store.dismissFromJumpBackIn(trackId: id)
        try await store.dismissFromJumpBackIn(trackId: id)
        let count = try await store.dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM jump_back_in_dismissal WHERE trackId = ?",
                             arguments: [id])
        }
        #expect(count == 1)
    }

    @Test func testWiringIsInPlace() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func src(_ p: String) throws -> String { try String(contentsOf: root.appendingPathComponent(p), encoding: .utf8) }
        let app = try src("Sources/App/AppState+FavoritesPlaylists.swift")
        let fn = try #require(app.range(of: "func dismissFromJumpBackIn(_ row: TrackRow) async {"))
        let body = String(app[fn.lowerBound...].prefix(400))
        #expect(body.contains("guard row.id > 0"))
        #expect(body.contains("store.dismissFromJumpBackIn(trackId: row.id)"))
        #expect(body.contains("recentlyPlayed = (try? await store.recentlyPlayedRows())"))
        #expect(!body.contains("reload()"))
        let comp = try src("Sources/Features/Components.swift")
        #expect(comp.contains("showRemoveFromJumpBackIn"))
        #expect(comp.contains("appState.dismissFromJumpBackIn(row)"))
        #expect(comp.contains("listen.recent.removeRow"))
        let myMusic = try src("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("showRemoveFromJumpBackIn: true"))
    }
}
