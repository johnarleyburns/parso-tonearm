import Foundation
import Testing
@testable import TonearmCore

/// Source-level contract checks for the Podcasts MVP wiring. These catch the
/// cheap regressions a backend test cannot see: a pill renamed off the
/// `find.scope.podcasts` identifier, the My Music scope dropping out of the
/// rail, or the required Apple catalog attribution disappearing.
@Suite struct PodcastWiringContractTests {
    private func source(_ path: String) throws -> String {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testFindExposesPodcastsPillAndRoutesToTheCatalogScope() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("title: \"Podcasts\""))
        #expect(find.contains("identifier: \"find.scope.podcasts\""))
        #expect(find.contains("PodcastsFindView(query: appState.searchText)"))
        #expect(find.contains("appState.pendingFindPodcasts"))
        #expect(find.contains("podcastActive = false"))
    }

    @Test func testMyMusicExposesLocalPodcastsScope() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("case podcasts = \"Podcasts\""))
        #expect(myMusic.contains("PodcastsLibraryView()"))
        #expect(myMusic.contains("mymusic.content.podcasts"))

        let library = try source("Sources/Features/Find/PodcastsFindView.swift")
        #expect(library.contains("appState.pendingFindPodcasts = true"))
        #expect(library.contains("Follow"))
        #expect(library.contains("Unfollow"))
        #expect(library.contains("Latest Episodes"))
    }

    @Test func testPodcastsSurfaceCarriesRequiredAttributionAndLink() throws {
        let podcasts = try source("Sources/Features/Find/PodcastsFindView.swift")
        #expect(podcasts.contains("Catalog from Apple Podcasts"))
        #expect(podcasts.contains("Apple and Apple Podcasts are trademarks of Apple Inc."))
        #expect(podcasts.contains("Listen on Apple Podcasts"))
        #expect(podcasts.contains("podcasts.apple.com/podcast/id\\(show.id)"),
                "the show page keeps an outbound Apple Podcasts link")
    }

    @Test func testPodcastRowsStayOutOfMusicBrowseScopes() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains("AmbientLibraryPolicy.musicRows("))

        let policy = try source("Sources/Domain/AmbientLibraryPolicy.swift")
        #expect(policy.contains("public static func isPodcast("))
        #expect(policy.contains("row.source?.kind == .podcast"))
    }
}
