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

    @Test func testFindOrdersJamendoThenArchiveCollectionsThenCurated() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let find = try String(contentsOf: root.appendingPathComponent("Sources/Features/Find/FindView.swift"),
                              encoding: .utf8)
        let jamendo = try #require(find.range(of: "\"Jamendo\""))
        let live = try #require(find.range(of: "ForEach(ArchiveCollection.all)"))
        let curated = try #require(find.range(of: "ForEach(CuratedCollection.all)"))
        #expect(jamendo.lowerBound < live.lowerBound)
        #expect(live.lowerBound < curated.lowerBound)
        #expect(find.contains("find.scope.jamendo"))
        #expect(find.contains("find.scope.archive.\\(collection.id)"),
                "archive pill identifiers are built from each collection's stable id")

        let archive = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Find/ArchiveCollectionsFindView.swift"),
            encoding: .utf8)
        let liveID = try #require(archive.range(of: "id: \"live-music-archive\""))
        let rpmID = try #require(archive.range(of: "id: \"78rpm\""))
        #expect(liveID.lowerBound < rpmID.lowerBound,
                "Live Music Archive is more popular than 78 RPM, so its pill comes first")
        #expect(find.contains("CreativeCommonsFindView(query: appState.searchText)"))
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
        #expect(!browser.contains("Image(systemName: \"chevron.right\")"),
                "NavigationLink already draws its chevron; a manual one doubles it")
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
        #expect(browser.contains("remoteFindActionDialog"))
    }
}
