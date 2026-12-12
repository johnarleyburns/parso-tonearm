import Foundation
import Testing

/// Listen's home shelves: Continue first, then vertical Most Listened to
/// Songs/Artists/Albums lists that expand in place to twenty rows, and no
/// duplicated Jump Back In / Favorites rows now that those live in My Music.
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
        let songs = try #require(listen.range(of: "title: \"Most Listened to Songs\""))
        let artists = try #require(listen.range(of: "title: \"Most Listened to Artists\""))
        let albums = try #require(listen.range(of: "title: \"Most Listened to Albums\""))
        #expect(songs.lowerBound < artists.lowerBound)
        #expect(artists.lowerBound < albums.lowerBound)
    }

    @Test func testShelfShapesAndInlineExpansion() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("title: \"Most Listened to Songs\""))
        #expect(listen.contains("title: \"Most Listened to Artists\""))
        #expect(listen.contains("title: \"Most Listened to Albums\""))
        #expect(listen.contains("moreLabel: \"Show more songs…\""))
        #expect(listen.contains("lessLabel: \"Hide more songs\""))
        #expect(listen.contains("moreLabel: \"Show more artists…\""))
        #expect(listen.contains("lessLabel: \"Hide more artists\""))
        #expect(listen.contains("moreLabel: \"Show more albums…\""))
        #expect(listen.contains("lessLabel: \"Hide more albums\""))
        #expect(!listen.contains("appState.openMyMusic(.songs)"))
        #expect(!listen.contains("appState.openMyMusic(.artists)"))
        #expect(!listen.contains("appState.openMyMusic(.albums)"))
    }

    @Test func testJumpBackInAndFavoritesAreGoneFromListen() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("cardRow(title: \"Jump Back In\""))
        #expect(!listen.contains("cardRow(title: \"Favorites\""))
        #expect(!listen.contains("RecentCard("))
        #expect(!listen.contains("clearRecentHistory"))
    }

    @Test func testShelfCellsAreFullWidthAndVertical() throws {
        let shelf = try source("Sources/Features/Listen/ListenShelf.swift")
        #expect(shelf.contains("struct ListenShelfCell"))
        #expect(shelf.contains("ArtworkView("))
        #expect(shelf.contains("trackRow: item.artworkRow"))
        #expect(shelf.contains("Text(item.title)"))
        #expect(shelf.contains("Text(item.subtitle)"))
        #expect(!shelf.contains("LazyHGrid("))
        #expect(!shelf.contains(".containerRelativeFrame(.horizontal)"))
        #expect(!shelf.contains("ScrollView(.horizontal"))
        #expect(shelf.contains("private let collapsedCount = 4"))
        #expect(shelf.contains("@State private var isExpanded = false"))
        #expect(shelf.contains(".frame(maxWidth: .infinity, alignment: .leading)"))
        #expect(!shelf.contains("UIDevice.current.userInterfaceIdiom"))
        #expect(shelf.contains(".padding(.vertical, Metrics.rowVerticalPadding)"),
                "shelf rows use the shared list row spacing instead of touching artwork")
        #expect(shelf.contains(".frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)"))
        #expect(shelf.contains("Divider().overlay(Palette.hairline)"),
                "shelf rows need the same faint separator as My Music and Find")
        #expect(shelf.contains("HStack(spacing: Metrics.spacingS)"))
        #expect(!shelf.contains("HStack(spacing: 9)"))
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
