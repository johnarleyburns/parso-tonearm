import Foundation
import Testing

@testable import TonearmCore

@Suite struct CreativeCommonsFindTests {
    private func track(title: String, artist: String, genres: [String]) -> JamendoTrack {
        JamendoTrack(
            id: title,
            name: title,
            duration: 180,
            artistID: nil,
            artistName: artist,
            albumName: "Album",
            albumID: nil,
            licenseCcurl: nil,
            audio: "https://example.test/\(title).mp3",
            audiodownload: nil,
            audiodownloadAllowed: true,
            albumImage: nil,
            musicinfo: .init(tags: .init(genres: genres)))
    }

    @Test func testChartTagMapsSupportedRootsIncludingSubgenres() {
        let electronic = JamendoGenreNode(name: "Electronic", path: "electronic")
        let techno = JamendoGenreNode(name: "Techno", path: "electronic/techno")
        let soul = JamendoGenreNode(name: "Soul", path: "soul")

        #expect(CreativeCommonsFindPolicy.chartTag(for: electronic) == "electronic")
        #expect(CreativeCommonsFindPolicy.chartTag(for: techno) == "electronic")
        #expect(CreativeCommonsFindPolicy.chartTag(for: soul) == nil)
        #expect(CreativeCommonsFindPolicy.chartTag(for: nil) == nil)
    }

    @Test func testQueryAndSubgenreFiltering() {
        let techno = JamendoGenreNode(name: "Techno", path: "electronic/techno")
        let house = JamendoGenreNode(name: "House", path: "electronic/house")
        let matching = track(title: "Night Drive", artist: "Nova", genres: ["techno", "electronic"])
        let other = track(title: "Night Drive", artist: "Nova", genres: ["house"])
        let untaggedTechno = track(title: "Late Set", artist: "Nova", genres: [])

        #expect(CreativeCommonsFindPolicy.matches(matching, query: "night", genre: techno))
        #expect(CreativeCommonsFindPolicy.matches(matching, query: "nova", genre: techno))
        #expect(!CreativeCommonsFindPolicy.matches(other, query: "night", genre: techno))
        #expect(CreativeCommonsFindPolicy.matches(other, query: "night", genre: house))
        #expect(!CreativeCommonsFindPolicy.matches(matching, query: "missing", genre: nil))
        #expect(CreativeCommonsFindPolicy.matches(
            untaggedTechno, query: "", genre: techno, artistGenres: ["techno"]),
            "artist-level tags cover chart detail rows without musicinfo")
    }

    @Test func testArtistTagsResolveChartRowsWithoutMusicinfo() {
        let electronic = JamendoGenreNode(name: "Electronic", path: "electronic")
        let untagged = track(title: "Night Drive", artist: "Nova", genres: [])
        // Chart detail rows omit per-track musicinfo; the artist-level tags
        // stand in for them.
        #expect(CreativeCommonsFindPolicy.matches(
            untagged, query: "", genre: electronic, artistGenres: ["electronic"]))
        #expect(!CreativeCommonsFindPolicy.matches(
            untagged, query: "", genre: electronic))
    }

    @Test func testFindOrdersJamendoRadioClassicalThen78RPMThenPodcastsAndAppleMusic() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let find = try String(contentsOf: root.appendingPathComponent("Sources/Features/Find/FindView.swift"),
                              encoding: .utf8)
        let jamendo = try #require(find.range(of: "\"Jamendo\""))
        let radio = try #require(find.range(of: "\"Radio & Talk\""))
        let classical = try #require(find.range(of: "\"Classical\""))
        let archive = try #require(find.range(of: "ForEach(ArchiveCollection.all)"))
        let podcasts = try #require(find.range(of: "\"Podcasts\""))
        let appleMusic = try #require(find.range(of: "\"Apple Music\""))
        #expect(jamendo.lowerBound < radio.lowerBound)
        #expect(radio.lowerBound < classical.lowerBound)
        #expect(classical.lowerBound < archive.lowerBound)
        #expect(archive.lowerBound < podcasts.lowerBound,
                "Podcasts must sit at the far right, after the archive collections")
        #expect(podcasts.lowerBound < appleMusic.lowerBound,
                "Apple Music must follow Podcasts as the final Find pill, matching My Music")
        #expect(find.contains("find.scope.jamendo"))
        #expect(find.contains("find.scope.podcasts"))
        #expect(find.contains("find.scope.radioTalk"))
        #expect(find.contains("find.scope.classical"))
        #expect(find.contains("find.scope.archive.\\(collection.id)"),
                "archive pill identifiers are built from each collection's stable id")
        #expect(!find.contains("live-music-archive"))
        #expect(!find.contains("Live Music Archive"))

        let archiveSource = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Find/ArchiveCollectionsFindView.swift"),
            encoding: .utf8)
        #expect(!archiveSource.contains("live-music-archive"))
        #expect(!archiveSource.contains("etree"))
        #expect(archiveSource.contains("id: \"78rpm\""))
        #expect(archiveSource.contains("georgeblood"))
        #expect(archiveSource.contains("unlockedrecordings"))
        #expect(archiveSource.contains("publicDomainOrPre1926"))
        #expect(archiveSource.contains("1925-12-31"))
        #expect(find.contains("CreativeCommonsFindView(query: appState.searchText)"))
        #expect(find.contains("RadioTalkFindView("))
        #expect(find.contains("ClassicalFindView("))
        #expect(find.contains("ArchiveCollectionFindView("))
        #expect(find.contains("UnifiedSearchResultsView("))
        #expect(!find.contains("ForEach(findScopeOptions)"))
        #expect(find.contains("ScrollViewReader"),
                "the last scope chip must scroll fully into view on a compact iPhone")
        #expect(find.contains("proxy.scrollTo(\"find.scope.jamendo\""))

        let browser = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Find/CreativeCommonsFindView.swift"),
            encoding: .utf8)
        #expect(browser.contains("api.search(query:"))
        #expect(browser.contains("api.chartTracks("))
        #expect(browser.contains("api.recentTracks("))
        #expect(browser.contains("CreativeCommonsFindPolicy.matching"))
        #expect(browser.contains("api.tracks(tag: genre.tag"),
                "a selected genre/subgenre must use Jamendo's tag endpoint directly")
        #expect(browser.contains("resolvedClientID"),
                "the Keychain-backed Jamendo key must resolve off the main actor")
        #expect(!browser.contains("private let api = JamendoAPI"),
                "a View initializer must not read the Keychain while the sheet renders")
        #expect(browser.components(separatedBy: "Image(systemName: \"chevron.right\")").count == 2,
                "the detail-sheet track row draws its own disclosure; NavigationLink rows keep the system chevron")
        #expect(browser.contains("find.jamendo.genre"))
        #expect(browser.contains("Button {\n                select(node)"),
                "tapping a genre row must select/dismiss immediately, not navigate")
        #expect(browser.contains("NavigationLink(value: node)"),
                "parents still expose a separate Subgenres drill-down")
        #expect(browser.contains("showGenrePicker = false"))
        #expect(browser.contains("UIDevice.current.userInterfaceIdiom == .pad"),
                "iPad Find results use two columns")
        #expect(browser.contains("LazyVGrid("))
        #expect(browser.contains("Already in library"))
        #expect(browser.contains("trackDetailSheet(for: $detail)"),
                "Find taps open the shared detail sheet instead of playing")
        #expect(browser.contains("FindTrackDetails.remote"))
        #expect(!browser.contains("plus.circle"),
                "Jamendo rows must not show a + control")
    }
}
