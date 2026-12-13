import Foundation
import Testing

/// Owner rule: tapping any music item in Listen, Find, or My Music opens the
/// shared Play Now / Play Next / Add to Queue sheet; nothing starts playback on
/// the first tap. Resume and Jump Back In are the only exceptions, and every
/// row that opens the sheet shows a > chevron so the behavior is visible
/// before the tap.
@Suite struct TrackTapDetailContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testMyMusicFavoritesOpenDetailsWhileJumpBackInResumes() throws {
        let collection = try source("Sources/Features/MyMusic/MyMusicTrackCollection.swift")
        #expect(collection.contains("detail = TrackDetail(row: row)"),
                "an ordinary My Music row opens the shared sheet")
        #expect(collection.contains("if tapsResumePlayback {"),
                "only the resume exception keeps the old playback path")
        #expect(collection.contains("showsDetailChevron: !tapsResumePlayback"))

        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let switchStart = try #require(myMusic.range(of: "switch scope {"))
        let jump = try #require(myMusic.range(of: "case .jumpBackIn:",
                                              range: switchStart.upperBound..<myMusic.endIndex))
        let favorites = try #require(myMusic.range(of: "case .favorites:",
                                                   range: jump.upperBound..<myMusic.endIndex))
        let jumpBody = myMusic[jump.lowerBound..<favorites.lowerBound]
        #expect(jumpBody.contains("tapsResumePlayback: true"),
                "Jump Back In is the one My Music list that still resumes on tap")
        let rest = myMusic[favorites.lowerBound...]
        #expect(!rest.contains("tapsResumePlayback: true"),
                "Favorites and Unlabeled must open the detail sheet")
        #expect(myMusic.contains("detail = TrackDetail(row: artworkRow)"),
                "an On My Watch row opens the sheet; its own Play button still plays")
    }

    @Test func testLibraryAndPlaylistRowsOpenTheDetailSheet() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains("detail = TrackDetail(row: row)"))
        #expect(library.contains("showsDetailChevron: true"))
        #expect(library.contains(".trackDetailSheet(for: $detail)"))
        #expect(library.contains("func playAll()") || library.contains("playAll"),
                "explicit Play All controls remain, only row taps change")

        let playlists = try source("Sources/Features/Playlists/PlaylistsView.swift")
        #expect(playlists.contains("detail = TrackDetail(row: item.row)"))
        #expect(playlists.contains("showsDetailChevron: true"))
        #expect(playlists.contains(".trackDetailSheet(for: $detail)"))
        #expect(playlists.contains("private func playAll()"),
                "Play Playlist is still an explicit playback control")
    }

    @Test func testSourceAndPodcastRowsOpenTheDetailSheet() throws {
        let sourceDetail = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(sourceDetail.contains("detail = TrackDetail(row: row)"))
        #expect(sourceDetail.contains("showsDetailChevron: true"))
        #expect(sourceDetail.contains(".trackDetailSheet(for: $detail)"))

        let remote = try source("Sources/Features/Sources/SourceDetailView+Remote.swift")
        #expect(remote.contains("detail = FindTrackDetails.remote("),
                "a remote audio row opens the sheet instead of starting the folder")

        let podcasts = try source("Sources/Features/Find/PodcastsFindView.swift")
        let libraryStart = try #require(podcasts.range(of: "struct PodcastsLibraryView: View {"))
        let libraryBody = podcasts[libraryStart.lowerBound...]
        #expect(libraryBody.contains("detail = TrackDetail(row: row)"))
        #expect(!libraryBody.contains("playRecent"),
                "a podcast row must never start playback from the row tap")
        #expect(libraryBody.contains("Opens episode details"))

        let jamendo = try source("Sources/Features/Sources/JamendoBrowseView.swift")
        #expect(jamendo.contains("detail = FindTrackDetails.remote("))
        #expect(!jamendo.contains("await play(node: node"))
    }

    @Test func testListenRowsOpenDetailsAndContinueListeningStillResumes() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("openRecommendationChartTrack(at:"))
        #expect(listen.contains("FindTrackDetails.remote("))
        #expect(listen.contains("accessibilityHint(Text(\"Opens track details\"))"))
        #expect(!listen.contains("Plays this track"),
                "the chart row must not promise immediate playback")
        #expect(listen.contains("player.resumePlayback()"),
                "Continue Listening is the resume exception")
        #expect(listen.contains("ContinueListeningCard(presentation:"))
        #expect(try source("Sources/Features/Listen/ListenShelf.swift")
            .contains("chevron.right"),
            "shelf rows disclose that they open a sheet or another screen")
    }

    @Test func testSearchAndFilteredRowsDefaultToDetails() throws {
        let filtered = try source("Sources/Features/MyMusic/FilteredMusicResultsView.swift")
        #expect(filtered.contains("var tap: FilteredMusicTap = .details"))
        #expect(filtered.contains("showsDetailChevron: tap == .details"))

        let search = try source("Sources/Features/MyMusic/UnifiedSearchResultsView.swift")
        #expect(search.contains("remoteTap == .details ? \"chevron.right\""),
                "a song row that opens the sheet shows the disclosure chevron")
        #expect(try source("Sources/Features/MyMusic/MyMusicView.swift")
            .contains("remoteTap: .details"),
                "My Music search must no longer start playback on tap")
    }

    @Test func testEveryFindDetailRowUsesAChevronNotAnActionMenu() throws {
        let paths = [
            "Sources/Features/Find/AppleMusicFindView.swift",
            "Sources/Features/Find/ArchiveCollectionsFindView.swift",
            "Sources/Features/Find/CreativeCommonsFindView.swift",
            "Sources/Features/Find/CuratedCollectionsFindView.swift",
            "Sources/Features/Find/PodcastsFindView.swift",
            "Sources/Features/Find/RadioTalkFindView.swift",
            "Sources/Features/Find/AppleMusicScreenshotView.swift",
        ]
        for path in paths {
            let view = try source(path)
            #expect(!view.contains("ellipsis.circle"),
                    "\(path) opens a detail sheet, not an action menu")
            #expect(view.contains("chevron.right"),
                    "\(path) must disclose the sheet with a > chevron")
        }
    }

    @Test func testTrackRowViewOwnsTheChevronAndNeverPlays() throws {
        let components = try source("Sources/Features/Components.swift")
        let rowStart = try #require(components.range(of: "struct TrackRowView: View {"))
        let rowEnd = try #require(components.range(
            of: "enum TimeFmt", range: rowStart.upperBound..<components.endIndex))
        let row = components[rowStart.lowerBound..<rowEnd.lowerBound]

        #expect(row.contains("showsDetailChevron"))
        #expect(row.contains("chevron.right"))
        #expect(!row.contains("AudioPlayer"),
                "the row only shows the disclosure; its parent owns the tap action")
    }
}
