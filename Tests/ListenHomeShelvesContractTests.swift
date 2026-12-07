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
        // Body order: Continue card, then the shelves block, then stats.
        let continueCard = try #require(listen.range(of: "ContinueListeningSlot("))
        let shelves = try #require(listen.range(of: "                shelves\n"))
        let stats = try #require(listen.range(of: "statsCard(appState.listeningStats)"))
        #expect(continueCard.lowerBound < shelves.lowerBound)
        #expect(shelves.lowerBound < stats.lowerBound)

        // Inside the shelves builder, Songs precedes Artists precedes Albums.
        let songs = try #require(listen.range(of: "title: \"Songs\", rowCount: 4"))
        let artists = try #require(listen.range(of: "title: \"Artists\", rowCount: 3"))
        let albums = try #require(listen.range(of: "title: \"Albums\", rowCount: 2"))
        #expect(songs.lowerBound < artists.lowerBound)
        #expect(artists.lowerBound < albums.lowerBound)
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

    @Test func testShelfCellsAreFullWidthAndScrollRight() throws {
        let shelf = try source("Sources/Features/Listen/ListenShelf.swift")
        #expect(shelf.contains("struct ListenShelfCell"))
        #expect(shelf.contains("ArtworkView("))
        #expect(shelf.contains("trackRow: item.artworkRow"))
        #expect(shelf.contains("Text(item.title)"))
        #expect(shelf.contains("Text(item.subtitle)"))
        #expect(shelf.contains("LazyHGrid("))
        #expect(shelf.contains("rows: Array("))
        #expect(shelf.contains(".containerRelativeFrame(.horizontal)"),
                "each entry takes the full shelf width")
        #expect(!shelf.contains(".frame(width: 170"),
                "entries are no longer 170pt cards")
        #expect(shelf.contains("ScrollView(.horizontal"))
        #expect(shelf.contains(".scrollTargetLayout()"))
        #expect(shelf.contains(".scrollTargetBehavior(.viewAligned)"))
        #expect(shelf.contains(".frame(maxWidth: .infinity, alignment: .leading)"))
        #expect(shelf.contains("UIDevice.current.userInterfaceIdiom == .pad"))
        #expect(shelf.contains("LazyVGrid("))
    }

    @Test func testSongAndAlbumEntriesShowPlayCounts() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let plays = listen.components(separatedBy: "String(localized: \"Plays\")").count - 1
        #expect(plays == 3, "songs, artists and albums each show a play count")
    }

    @Test func testListeningStatsDropsTheTopListDisclosure() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("showTopLists"))
        #expect(!listen.contains("listen.stats.showMore"))
        #expect(!listen.contains("listen.stats.showLess"))
        #expect(!listen.contains("topTracksList("))
        #expect(!listen.contains("topArtistsList("))
    }

    @Test func testShelvesShowTopTwentyEach() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("stats.topTracks"))
        #expect(listen.contains("stats.topArtists"))
        #expect(listen.contains("stats.topAlbums"))
        #expect(listen.contains(".prefix(20)"))
        #expect(listen.contains("AmbientLibraryPolicy.isAmbient"),
                "ambient rows stay out of Listen's Songs/Artists/Albums shelves")
        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("rankLimit: 20"),
                "the summary must rank at least 20 so the shelves are not short")
    }

    /// Owner report: the iPhone home screen felt laggy. Listen observed the
    /// whole player object, so its 0.5 s time/cache ticks rebuilt this entire
    /// screen — including the shelf filters and weekly chart — twice a second.
    /// Only the two small subtrees that actually display live playback state
    /// may observe the player now.
    @Test func testListenDoesNotRecomputeTheWholeHomeScreenOnEveryPlayerTick() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("@EnvironmentObject var player: AudioPlayer"))
        #expect(listen.contains("ContinueListeningSlot("))
        #expect(listen.contains("private struct ContinueListeningSlot: View"))
        #expect(listen.contains("private struct TopTrackRow: View"))
        #expect(!listen.contains("DateFormatter()"),
                "weekday labels must not build a DateFormatter on every body evaluation")

        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("ambientArtistNames"))
        #expect(appState.contains("ambientAlbumTitles"))
        #expect(appState.contains("hasVisibleLibraryTracks"))
        #expect(appState.contains("loadedTracks.filter(AmbientLibraryPolicy.isAmbient)"),
                "the all-library ambient scan belongs off the main actor, in loadCoreSnapshot")
    }
}
