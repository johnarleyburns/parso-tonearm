import Foundation
import Testing

/// Listen's December 2026 redesign: one period-scoped Most Played list, one
/// Recommended for you list, and no artist/album shelves or Creative Commons
/// Top 40 block.
@Suite struct ListenTopSongsAndRecommendationsContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testListenOrderAndTheOldShelvesAreGone() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let bodyStart = try #require(listen.range(of: "var body: some View {"))
        let body = listen[bodyStart.upperBound...]

        let continueCard = try #require(body.range(of: "ContinueListeningSlot("))
        let listening = try #require(body.range(of: "yourListening"))
        let mostListened = try #require(body.range(of: "mostListened"))
        let recommended = try #require(body.range(of: "recommendedForYou"))
        let stats = try #require(body.range(of: "statsCard(appState.listeningStats)"))
        #expect(continueCard.lowerBound < listening.lowerBound)
        #expect(listening.lowerBound < mostListened.lowerBound)
        #expect(mostListened.lowerBound < recommended.lowerBound)
        #expect(recommended.lowerBound < stats.lowerBound)

        #expect(!listen.contains("Most Listened to Artists"))
        #expect(!listen.contains("Most Listened to Albums"))
        #expect(!listen.contains("creativeCommonsTop40"))
        #expect(!listen.contains("SectionHeader(title: \"Creative Commons Top 40\")"))
        #expect(!listen.contains("topTracks.prefix(40)"))
        #expect(!listen.contains("ListenShelfSection"),
                "the old expandable shelf container is gone; both lists are plain top-10 rows")
    }

    @Test func testTopSongsUsesThePeriodPickerAndTenRows() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("@AppStorage(\"listen.topSongs.period.v1\")"))
        #expect(listen.contains("private var listenPeriod: ListeningPeriod = .month"),
                "the list defaults to this month")
        #expect(listen.contains("ListeningPeriodMenu(selection: $listenPeriod"))
        #expect(listen.contains("appState.listenTopTracks[listenPeriod]"))
        #expect(listen.contains("ForEach(topTracksForPeriod)"))
        #expect(listen.contains("String(localized: \"Plays\")"))
        #expect(listen.contains("listen.topSongs.period"))
        let menu = try source("Sources/Features/Listen/ListeningPeriodMenu.swift")
        #expect(menu.contains("Menu {"))
        #expect(menu.contains("Text(title(for: selection))"))
        #expect(menu.contains(".font(Typography.caption)"))
        #expect(menu.contains("ForEach(ListeningPeriod.allCases)"))
        for title in ["This Week", "This Month", "This Year", "All Time"] {
            #expect(menu.contains(title), "missing picker label \(title)")
        }

        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("@Published private(set) var listenTopTracks"))
        #expect(appState.contains("ListeningStats.topTracks("))
        #expect(appState.contains(".prefix(10)"),
                "the visible Most Listened list is exactly ten rows")
        #expect(appState.contains("AmbientLibraryPolicy.isAmbient"))
        #expect(appState.contains("AmbientLibraryPolicy.isPodcast"))
    }

    @Test func testRecommendationsExcludeTheVisibleTopTenAndFallBackToTheChart() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("appState.listenRecommendations("))
        #expect(listen.contains("excluding: Set(top.map(\\.row.id))"),
                "every song currently in the top-10 list is excluded from recommendations")
        #expect(listen.contains("recommendationToken"))
        #expect(listen.contains("recommendationChart = Array(nodes.prefix(10))"))
        #expect(listen.contains("JamendoTopTracksStore.shared.snapshot"))
        #expect(listen.contains("excludingRemoteNodeIDs"))
        #expect(listen.contains("openRecommendationChartTrack"))
        #expect(listen.contains("TopTrackRow(node: node, index: index)"))
        #expect(!listen.contains("topTracks.prefix(40)"))

        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("func listenRecommendations("))
        #expect(appState.contains("keepPlayingMixContinuation.recommendations"))
        #expect(appState.contains("store.excludedTrackIDs()"),
                "the durable never-recommend blocklist still applies")

        let mix = try source("Sources/Discovery/Mix/KeepPlayingMixContinuation.swift")
        #expect(mix.contains("public func recommendations("))
        #expect(mix.contains("func recommendations("))
        #expect(mix.contains("includeAnchor: false"))
        #expect(mix.contains("pool.first(where: { $0.trackID == anchorID })"),
                "only analysed top songs can anchor a recommendation")
    }

    @Test func testEmptyPeriodFallsBackToTheCurrentCreativeCommonsTen() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("if top.isEmpty"))
        #expect(listen.contains("await loadRecommendationChart()"))
        #expect(listen.contains("The current Creative Commons top 10."))
        #expect(listen.contains("Based on the songs you listen to most."))
        #expect(listen.contains("No plays in this period yet."))
        #expect(listen.contains("No recommendations right now."))
    }

    @Test func testRecommendationCellsUseTheSharedFullWidthRow() throws {
        let shelf = try source("Sources/Features/Listen/ListenShelf.swift")
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(shelf.contains("struct ListenShelfCell"))
        #expect(shelf.contains("ArtworkView("))
        #expect(shelf.contains("trackRow: item.artworkRow"))
        #expect(shelf.contains("Text(item.title)"))
        #expect(shelf.contains("Text(item.subtitle)"))
        #expect(!shelf.contains("ScrollView(.horizontal"))
        #expect(!shelf.contains("LazyHGrid("))
        #expect(!shelf.contains("ListenShelfSection"))
        #expect(shelf.contains(".frame(maxWidth: .infinity, alignment: .leading)"))
        #expect(shelf.contains(".padding(.vertical, Metrics.rowVerticalPadding)"))
        #expect(shelf.contains(".frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)"))
        #expect(listen.contains("Divider().overlay(Palette.hairline)"),
                "the list separator lives between rows in ListenView")
    }

    /// Owner report: the iPhone home screen felt laggy. Listen observed the
    /// whole player object, so its 0.5 s time/cache ticks rebuilt this entire
    /// screen — including the lists and weekly chart — twice a second. Only
    /// the two small subtrees that actually display live playback state may
    /// observe the player now.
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
