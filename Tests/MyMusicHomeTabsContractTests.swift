import Foundation
import Testing

/// Jump Back In and Favorites become first-class My Music scopes, and Listen's
/// shelves can jump straight to Songs/Artists/Albums there.
@Suite struct MyMusicHomeTabsContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testMyMusicScopeHasJumpBackInAndFavorites() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("case jumpBackIn = \"Jump Back In\""))
        #expect(myMusic.contains("case favorites = \"Favorites\""))
        #expect(myMusic.contains("case .jumpBackIn:"))
        #expect(myMusic.contains("case .favorites:"))
        #expect(myMusic.contains("MyMusicTrackCollection("))
        #expect(myMusic.contains("AmbientLibraryPolicy.visibleRows(appState.recentlyPlayed)"))
        #expect(myMusic.contains("AmbientLibraryPolicy.visibleRows(appState.favoriteRows)"))
    }

    @Test func testScopeCanBeRequestedAcrossTabs() throws {
        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("enum MyMusicRoute"))
        #expect(appState.contains("case songs, artists, albums"))
        #expect(appState.contains("pendingMyMusicRoute"))
        #expect(appState.contains("func openMyMusic("))
        #expect(appState.contains("tab = .myMusic"))
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("consumePendingNavigation()"))
        #expect(myMusic.contains("appState.pendingMyMusicRoute"))
    }

    @Test func testArtistAndAlbumTilesRouteIntoMyMusic() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("appState.pendingArtistFilter = rank.name"))
        #expect(listen.contains("appState.pendingAlbumFilter ="))
    }

    @Test func testJumpBackInKeepsItsClearActionInMyMusic() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("showClearRecentConfirm"))
        #expect(myMusic.contains("clearRecentHistory()"))
    }
}
