import Foundation
import Testing

/// Owner report: relaunching and opening My Music > Songs showed a blocking
/// "Loading" state for ~10 seconds on a 2,000+ track library. The catalog,
/// queue restore and derived stats were serialized ahead of the first paint.
/// These contracts keep the fast core snapshot separate from derived work and
/// keep whole-library grouping off the MainActor.
@Suite struct MyMusicMainActorAuditTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testCatalogUnblocksBeforeDerivedStats() throws {
        let state = try source("Sources/App/AppState.swift")
        let unblock = try #require(state.range(of: "didLoadLibraryOnce = true\n            WidgetSnapshotPublisher.publish"))
        let derived = try #require(state.range(of: "await loadDerivedData(for: core.tracks)"))
        #expect(unblock.lowerBound < derived.lowerBound)
        #expect(state.contains("nonisolated private static func loadCoreSnapshot"))
        #expect(state.contains("nonisolated private static func loadDerivedSnapshot"))
    }

    @Test func testQueueRestoreNoLongerBlocksLaunchReload() throws {
        let state = try source("Sources/App/AppState.swift")
        let reload = try #require(state.range(of: "await reload()"))
        let restore = try #require(state.range(of: "Task { await AudioPlayer.shared.restorePersistedQueue() }"))
        #expect(reload.lowerBound < restore.lowerBound)
    }

    @Test func testMyMusicNoLongerHidesEveryScopeBehindOneGate() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(!myMusic.contains("if !appState.didLoadLibraryOnce"))
        #expect(!myMusic.contains("\"mymusic.loading\""))
        #expect(myMusic.contains("LibraryView(ownsNavigationStack: false"))
    }

    @Test func testPendingArtistAndAlbumNavigationGroupOffMain() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("LibraryBrowse.sections(for: .artists, rows: rows)"))
        #expect(myMusic.contains("LibraryBrowse.sections(for: .albums, rows: rows)"))
        #expect(myMusic.contains("Task.detached(priority: .userInitiated)"))
    }

    @Test func testLibraryRenderFiltersOffMainAndKeepsExistingRowsVisible() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        let detached = try #require(library.range(of: "Task.detached(priority: .userInitiated)"))
        let visible = try #require(library.range(of: "AmbientLibraryPolicy.visibleRows(source)"))
        #expect(detached.lowerBound < visible.lowerBound)
        #expect(library.contains("if renderedPlaybackRows.isEmpty, isRendering || !appState.didLoadLibraryOnce"))
    }
}
