import Foundation
import Testing

/// Owner UI pass for the December 13 TestFlight build. Each test pins one
/// release acceptance criterion from
/// `docs/notes/owner-ui-queue-stats-2026-12-13.md`.
@Suite struct OwnerUIDecember13ContractTests {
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

    @Test func testSectionHeaderAccessoriesShareTheCaptionBaseline() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains("struct SectionHeaderWithAccessory"),
                "the title + control header must be one baseline-aligned row")
        #expect(library.contains("HStack(alignment: .firstTextBaseline"),
                "controls must align to the title's first text baseline")

        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("SectionHeaderWithAccessory(title: \"Most Played\")"))
        #expect(listen.contains("ListeningPeriodMenu("))
        let menu = try source("Sources/Features/Listen/ListeningPeriodMenu.swift")
        #expect(menu.contains(".font(Typography.caption)"),
                "the period control uses the page's smaller font")

        let showMore = try block(listen, from: "Button(\"Show more…\")",
                                 to: "accessibilityIdentifier(\"listen.stats.more\")")
        #expect(showMore.contains(".font(Typography.caption)"),
                "Show more uses the smaller font, not the title size")
    }

    @Test func testListeningStatsTopListsHaveChevronsAndPeriodMenus() throws {
        let stats = try source("Sources/Features/Listen/ListeningStatsDetailView.swift")
        #expect(stats.contains("Image(systemName: \"chevron.right\")"),
                "top songs/albums/artists rows must advertise their push destination")
        #expect(stats.contains("ListeningPeriodMenu("))
        for state in ["songsPeriod", "albumsPeriod", "artistsPeriod"] {
            #expect(stats.contains("@State private var \(state): ListeningPeriod = .week"),
                    "every top list defaults to This Week")
        }
        #expect(stats.contains("appState.listenTopTracks[songsPeriod]"))
        #expect(stats.contains("appState.listenTopArtists[artistsPeriod]"))
        #expect(stats.contains("appState.listenTopAlbums[albumsPeriod]"))
        #expect(stats.contains("ListeningPeriodMenu(selection: period"),
                "each card's menu writes its own period")
        #expect(stats.contains("listen.stats.topSongs.period"))
        #expect(stats.contains("listen.stats.topAlbums.period"))
        #expect(stats.contains("listen.stats.topArtists.period"))
        #expect(stats.contains("pendingSongFilter"))
        #expect(stats.contains("pendingAlbumFilter"))
        #expect(stats.contains("pendingArtistFilter"))

        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("pendingSongFilter"),
                "My Music consumes the top-song intent and pushes that song")
        #expect(myMusic.contains("LibraryBrowse.sections(for: .songs"))

        let state = try source("Sources/App/AppState.swift")
        #expect(state.contains("@Published private(set) var listenTopArtists"))
        #expect(state.contains("@Published private(set) var listenTopAlbums"))
        #expect(state.contains("ListeningStats.topArtists("))
        #expect(state.contains("ListeningStats.topAlbums("))
        #expect(state.contains("let eligible = tracks.filter"),
                "ambient and podcast rows are removed before artist/album ranking")
    }

    @Test func testEnablingKeepPlayingFillsTheQueueWithoutARestart() throws {
        let player = try source("Sources/Audio/AudioPlayer.swift")
        let enable = try block(player, from: "@Published public var keepPlayingEnabled",
                               to: "// Fallback shuffle order")
        #expect(enable.contains("keepPlayingLastExtensionAttemptIndex = nil"))
        #expect(enable.contains("maybeExtendKeepPlayingQueue()"),
                "turning Keep Playing on must extend the current queue immediately")

        let state = try source("Sources/App/AppState.swift")
        #expect(state.contains("AudioPlayer.shared.keepPlayingMixProvider = keepPlayingMixContinuation"),
                "the musical provider must exist before Discovery's launch sequence finishes")
    }

    @Test func testMiniPlayerBodyIsOneTapTarget() throws {
        let accessory = try source("Sources/Features/Chrome/PlayerAccessory.swift")
        let open = try block(accessory, from: "Button { appState.showNowPlaying = true }",
                             to: ".matchedTransitionSource")
        #expect(open.contains("ArtworkView("), "artwork is inside the open-Now-Playing button")
        #expect(open.contains("mini.title"), "the title is inside the same button")
        #expect(open.contains("Spacer(minLength: 6)"),
                "the gap after the title is part of the same tap target")
        #expect(open.contains(".contentShape(Rectangle())"),
                "the whole body, including empty space, must be hittable")
        #expect(!accessory.contains("Button { appState.showNowPlaying = true } label: {\n                ArtworkView"),
                "the old split artwork-only button is gone")
        #expect(accessory.contains("mini.playpause"), "play/pause stays its own control")
    }

    @Test func testSearchKeepsFocusWhenTheResultsHostReplacesTheBrowseHost() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("var focus: FocusState<Bool>.Binding?"),
                "the field must accept focus owned by the page, not only its own @FocusState")
        #expect(components.contains("content.focused(binding)"))
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(myMusic.contains("@FocusState private var isSearchFocused: Bool"))
        #expect(find.contains("@FocusState private var queryFocused: Bool"))
        #expect(myMusic.contains("focus: $isSearchFocused"))
        #expect(find.contains("focus: $queryFocused"))
    }

    @Test func testListeningStatsChartHasDayWeekAndMonthRanges() throws {
        let stats = try source("Sources/Features/Listen/ListeningStatsDetailView.swift")
        #expect(stats.contains("Last 7 Days") || stats.contains("Last 7 days"))
        #expect(stats.contains("Last 7 Weeks"))
        #expect(stats.contains("Last 7 Months"))
        #expect(stats.contains("weekOfYear"))
        #expect(stats.contains("shortMonthSymbols"))
        #expect(stats.contains("veryShortWeekdaySymbols"))
        #expect(stats.contains("@State private var chartRange"))
    }

    @Test func testMyMusicAndFindUseOneLazyPageScroll() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let find = try source("Sources/Features/Find/FindView.swift")
        for (name, text) in [("MyMusic", myMusic), ("Find", find)] {
            #expect(text.contains("pageHeader"),
                    "\(name) must contribute its search/scope chrome to the page's own scroll")
            #expect(text.contains(".environment(\\.pageHeader"),
                    "\(name) injects the header into whichever result/list view is visible")
        }
        #expect(myMusic.contains(".padding(.top, 16)"),
                "My Music's search field gets breathing room below the large title")

        let hosts = [
            "Sources/Features/Library/LibraryView.swift",
            "Sources/Features/MyMusic/MyMusicTrackCollection.swift",
            "Sources/Features/MyMusic/UnifiedSearchResultsView.swift",
            "Sources/Features/MyMusic/FilteredMusicResultsView.swift",
            "Sources/Features/Playlists/PlaylistsView.swift",
            "Sources/Features/Playlists/AmbientPlaylistView.swift",
            "Sources/Features/MyMusic/MyMusicView.swift", // On My Watch
            "Sources/Features/Find/AppleMusicFindView.swift",
            "Sources/Features/Find/PodcastsFindView.swift",
            "Sources/Features/Find/CreativeCommonsFindView.swift",
            "Sources/Features/Find/ArchiveCollectionsFindView.swift",
            "Sources/Features/Find/CuratedCollectionsFindView.swift",
            "Sources/Features/Find/ClassicalFindView.swift",
            "Sources/Features/Find/RadioTalkFindView.swift",
        ]
        for path in hosts {
            let text = try source(path)
            #expect(text.contains("PageHeaderSlot("),
                    "\(path) must place the page header inside its own lazy scroll content")
            #expect(text.contains("LazyVStack(") || text.contains("List {"),
                    "\(path) must keep lazy row layout; do not wrap large lists in an eager VStack")
        }
    }
}
