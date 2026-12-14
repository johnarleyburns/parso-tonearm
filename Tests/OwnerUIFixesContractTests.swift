import Foundation
import Testing

/// Contracts for the owner's December 2026 UI report. Each test pins one
/// requested behavior so a later layout pass cannot silently undo it.
@Suite struct OwnerUIFixesContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func block(_ text: String, from startMarker: String, to endMarker: String) throws -> Substring {
        let start = try #require(text.range(of: startMarker))
        let end = try #require(text.range(of: endMarker, range: start.upperBound..<text.endIndex))
        return text[start.lowerBound..<end.lowerBound]
    }

    // MARK: - Continue card

    @Test func testContinueCardAllowsTwoTitleLines() throws {
        let card = try source("Sources/Features/Listen/ContinueListeningCard.swift")
        let titleBlock = try block(
            card,
            from: "Text(presentation.currentTrack.track.title)",
            to: "Text(artistText)")
        #expect(titleBlock.contains(".lineLimit(2)"),
                "the Continue queue title needs two lines so long song names stay readable")
    }

    // MARK: - Listen lists

    @Test func testListenHasOnePeriodTopTenAndOneRecommendationList() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("title: \"Most Played\""))
        #expect(!listen.contains("title: \"Most Listened to Artists\""))
        #expect(!listen.contains("title: \"Most Listened to Albums\""))
        #expect(!listen.contains("rowCount:"), "the shelves no longer page by row count")
        #expect(!listen.contains("onMore:"), "there is no More jump to another tab")
        #expect(!listen.contains("moreLabel:"))
        #expect(!listen.contains("lessLabel:"))
        #expect(listen.contains("ListeningPeriodMenu(selection: $listenPeriod"))
        #expect(listen.contains("listen.topSongs.period"))
        #expect(listen.contains("ForEach(topTracksForPeriod)"))
        let menu = try source("Sources/Features/Listen/ListeningPeriodMenu.swift")
        #expect(menu.contains("Menu {"))
        #expect(menu.contains("Text(title(for: selection))"))
        #expect(menu.contains("ForEach(ListeningPeriod.allCases)"))

        let shelf = try source("Sources/Features/Listen/ListenShelf.swift")
        #expect(!shelf.contains("ScrollView(.horizontal"))
        #expect(!shelf.contains("LazyHGrid("))
        #expect(!shelf.contains("containerRelativeFrame"))
        #expect(!shelf.contains("UIDevice.current.userInterfaceIdiom"))
        #expect(!shelf.contains("ListenShelfSection"))
        #expect(shelf.contains("struct ListenShelfCell"))
    }

    @Test func testRecommendationsCarryTenRowsAndNoTopFortyJump() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("topTracks.prefix(40)"))
        #expect(!listen.contains("listen.top40.more"))
        #expect(listen.contains("recommendationChart = Array(nodes.prefix(10))"))
        #expect(listen.contains("SectionHeader(title: \"Recommended for you\")"))
        let recommended = try block(listen,
                                    from: "private var recommendedForYou: some View",
                                    to: "private func retryRecommendations")
        #expect(recommended.contains("appState.listenRecommendations("))
        #expect(recommended.contains("excluding: Set(top.map(\\.row.id))"))
        #expect(recommended.contains("loadRecommendationChart("))
    }

    // MARK: - Pill consistency

    @Test func testAppleMusicLibraryScopesUseTheSharedPill() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")
        #expect(!view.contains(".pickerStyle(.segmented)"))
        #expect(view.contains("FilterPillLabel(selected:"))
        #expect(view.contains("ForEach(AppleMusicController.BrowseScope.allCases)"))
    }

    @Test func testJamendoGenrePickerUsesTheSharedPill() throws {
        let view = try source("Sources/Features/Sources/JamendoBrowseView.swift")
        let picker = try block(view,
                               from: "private var genrePicker: some View",
                               to: "@ViewBuilder\n    private var content")
        #expect(picker.contains("FilterPillLabel(selected: false)"))
        #expect(!picker.contains(".glassSurface"),
                "the All genres control must look like the other Find scope pills")
    }

    // MARK: - Menus

    @Test func testNowPlayingMenuIsStableAndGroupedToFitWithoutScrolling() throws {
        let view = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(view.contains("NowPlayingTopBar"))
        #expect(!view.contains("NowPlayingToolbarHost"),
                "the playback-observing screen must not rebuild the toolbar host every tick")
        #expect(view.contains("Phone & Watch"))
        #expect(view.contains("Artwork & EQ"))
        #expect(view.contains(".safeAreaInset(edge: .top"),
                "the top bar is a normal stable view, not a navigation-bar preference rebuilt each tick")
        #expect(view.contains("extension NowPlayingTopBar: @MainActor Equatable"))
    }

    // MARK: - Settings

    @Test func testSettingsRootDoesNotObserveAppStateAndPlaybackOwnsItsObservation() throws {
        let root = try source("Sources/Features/Settings/SettingsView.swift")
        #expect(!root.contains("@EnvironmentObject var appState"),
                "the Settings scroll view must not be re-evaluated by every AppState publish")
        #expect(root.contains("CloudDownloadRepairCard()"))
        #expect(root.contains("playbackSection"))

        let playback = try source("Sources/Features/Settings/SettingsView+LibrarySections.swift")
        #expect(playback.contains("struct PlaybackSettingsView: View"))
        #expect(playback.contains("PlaybackSettingsView()"))
        #expect(playback.contains("@EnvironmentObject private var appState: AppState"))

        let account = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        #expect(account.contains("struct CloudDownloadRepairCard: View"))
        #expect(!account.contains("@EnvironmentObject"),
                "the repair card reads AppState.shared after the action; it does not subscribe")
    }

    // MARK: - EQ

    @Test func testEQBandLayoutFitsTheAvailableWidth() throws {
        let view = try source("Sources/Features/Settings/EQView.swift")
        let bands = try block(view,
                              from: "private var bands: some View",
                              to: "private var savePreset")
        #expect(bands.contains("GeometryReader"))
        #expect(bands.contains("bandWidth"))
        #expect(!bands.contains(".frame(width: 30, height: 150)"))
        #expect(!bands.contains(".frame(minWidth: 34)"))
    }
}
