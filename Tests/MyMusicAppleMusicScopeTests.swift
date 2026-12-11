import Foundation
import Testing

/// Owner request: My Music's scope rail ends with Podcasts, followed by a new
/// Apple Music scope that reuses Find's browser but is limited to the user's
/// own Apple Music library.
@Suite struct MyMusicAppleMusicScopeTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testPodcastsIsTheLastPreexistingScope() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let podcasts = try #require(myMusic.range(of: "case podcasts = \"Podcasts\""))
        let earlierScopes = [
            "case playlists = \"Playlists\"",
            "#if os(iOS)\n        case onMyWatch = \"On My Watch\"",
            "case jumpBackIn = \"Jump Back In\"",
            "case favorites = \"Favorites\"",
            "case artists = \"Artists\"",
            "case albums = \"Albums\"",
            "case songs = \"Songs\"",
            "case ambient = \"Ambient\"",
            "case genres = \"Genres\"",
            "case unlabeled = \"Unlabeled\"",
        ]

        for scope in earlierScopes {
            let range = try #require(myMusic.range(of: scope),
                                      "missing My Music scope declaration: \(scope)")
            #expect(range.lowerBound < podcasts.lowerBound,
                    "Podcasts must move after \(scope) in the scope rail")
        }
    }

    @Test func testAppleMusicFollowsPodcastsAsTheFinalScope() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let podcasts = try #require(myMusic.range(of: "case podcasts = \"Podcasts\""))
        let appleMusic = try #require(myMusic.range(of: "case appleMusic = \"Apple Music\""))
        #expect(podcasts.lowerBound < appleMusic.lowerBound,
                "the Apple Music chip must sit after Podcasts at the end of the rail")
    }

    @Test func testMyMusicAppleMusicScopeReusesTheLibraryOnlyFinder() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        // Anchor inside the content switch: `case .appleMusic:` also appears in
        // `Scope.libraryMode`, which is not the scope's rendered content.
        let switchStart = try #require(myMusic.range(of: "switch scope {"))
        let appleCase = try #require(myMusic.range(of: "case .appleMusic:",
                                                   range: switchStart.upperBound..<myMusic.endIndex))
        let nextCase = try #require(
            myMusic.range(of: "case .artists, .albums, .songs, .genres:",
                          range: appleCase.upperBound..<myMusic.endIndex))
        let body = myMusic[appleCase.upperBound..<nextCase.lowerBound]

        #expect(body.contains("AppleMusicFindView(libraryOnly: true"),
                "My Music must reuse Find's Apple Music browser in library-only mode")
        #expect(body.contains("mymusic.content.appleMusic"))
        #expect(!body.contains("PodcastsLibraryView()"),
                "the Apple Music scope must not fall through to the Podcasts view")
    }

    @Test func testTheSharedBrowserHonorsLibraryOnlyMode() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")

        #expect(view.contains("var libraryOnly = false"),
                "Find keeps catalog search by default; My Music opts into library-only")
        #expect(view.contains("AppleMusicBrowsePolicy.destination(libraryOnly: libraryOnly"),
                "the catalog/library decision must come from the tested policy")
        #expect(view.contains("guard !libraryOnly else { return }"),
                "a library-only browser must never run the catalog search task")
        #expect(view.contains("AppleMusicInfoSheet(libraryOnly: libraryOnly)"),
                "the info sheet must not promise catalog search in library-only mode")
    }
}
