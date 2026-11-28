import Foundation
import Testing

/// Listen's home shelves: Continue first, then compact Songs/Artists/Albums
/// grids with a More jump into the matching My Music scope, and no duplicated
/// Jump Back In / Favorites rows now that those live in My Music.
@Suite struct ListenHomeShelvesContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testContinueCardIsFirstThenShelves() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let continueCard = try #require(listen.range(of: "ContinueListeningCard("))
        let songs = try #require(listen.range(of: "title: \"Songs\", rowCount: 4"))
        let artists = try #require(listen.range(of: "title: \"Artists\", rowCount: 3"))
        let albums = try #require(listen.range(of: "title: \"Albums\", rowCount: 2"))
        let stats = try #require(listen.range(of: "statsCard(appState.listeningStats)"))
        #expect(continueCard.lowerBound < songs.lowerBound)
        #expect(songs.lowerBound < artists.lowerBound)
        #expect(artists.lowerBound < albums.lowerBound)
        #expect(albums.lowerBound < stats.lowerBound)
    }

    @Test func testShelfShapesAndMoreDestinations() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("title: \"Songs\", rowCount: 4"))
        #expect(listen.contains("title: \"Artists\", rowCount: 3"))
        #expect(listen.contains("title: \"Albums\", rowCount: 2"))
        #expect(listen.contains("appState.openMyMusic(.songs)"))
        #expect(listen.contains("appState.openMyMusic(.artists)"))
        #expect(listen.contains("appState.openMyMusic(.albums)"))
    }

    @Test func testJumpBackInAndFavoritesAreGoneFromListen() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("cardRow(title: \"Jump Back In\""))
        #expect(!listen.contains("cardRow(title: \"Favorites\""))
        #expect(!listen.contains("RecentCard("))
        #expect(!listen.contains("clearRecentHistory"))
    }

    @Test func testCompactCellShowsArtworkAndTwoTextRows() throws {
        let shelf = try source("Sources/Features/Listen/ListenShelf.swift")
        #expect(shelf.contains("struct CompactShelfCell"))
        #expect(shelf.contains("ArtworkView("))
        #expect(shelf.contains("ArtworkView(trackRow:"))
        #expect(shelf.contains("Text(title)"))
        #expect(shelf.contains("Text(subtitle)"))
        #expect(shelf.contains("LazyHGrid(rows:"))
        #expect(shelf.contains(".frame(width: 170"))
    }
}
