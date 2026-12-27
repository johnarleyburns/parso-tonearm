import Foundation
import Testing

/// Owner request: "eliminate search from My Music but integrate into Find, including our Sound
/// Index search where available." Both tabs ran the same search on the same text; there is one
/// search now. SwiftUI screens can't run here, so these pin the shipping source.
@Suite struct SearchLivesInFindContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testMyMusicHasNoSearchOfItsOwn() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        for gone in ["SearchField(", "MyMusicSearchControls(", "UnifiedSearchResultsView(",
                     "FilteredMusicResultsView(", "runUnifiedSearch", "mymusic.search.mode",
                     "appState.searchText"] {
            #expect(!myMusic.contains(gone), "My Music must not carry \(gone)")
        }
    }

    @Test func testMyMusicSearchButtonOpensFindReadyToType() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("appState.openFindSearch()"))
        #expect(myMusic.contains("\"mymusic.openSearch\""))

        let state = try source("Sources/App/AppState.swift")
        #expect(state.contains("func openFindSearch()"))

        let find = try source("Sources/Features/Find/FindView.swift")
        let start = try #require(find.range(of: ".task(id: appState.pendingFindSearch)"))
        let handler = String(find[start.lowerBound...].prefix(900))
        #expect(handler.contains("closeDiscoveryPills()"),
                "an open collection would search that collection instead")
        #expect(handler.contains("queryFocused = true"))
    }

    /// Find's text is shared state. With no field on screen, My Music's Artists, Albums and
    /// Songs must not be filtered by something typed in Find.
    @Test func testABrowseListWithoutASearchFieldIgnoresFindsText() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains("private var query: String { showsSearchField ? appState.searchText : \"\" }"))
        let body = library.components(separatedBy: "private var query: String {").last ?? ""
        let uses = body.components(separatedBy: "appState.searchText").count - 1
        #expect(uses == 2, "only the query itself and the field's own binding may read it, found \(uses)")
    }

    @Test func testFindCombinesTheNameWithBPMKeyAndEnergy() throws {
        let controls = try source("Sources/Features/MyMusic/MyMusicSearchControls.swift")
        #expect(!controls.contains("if mode == .all, showsSearchField"),
                "the name field stays visible beside the BPM, key and energy filters")
        #expect(!controls.contains("appState.searchText = \"\""),
                "switching to the filters must keep what was typed")

        let results = try source("Sources/Features/MyMusic/FilteredMusicResultsView.swift")
        #expect(results.contains("SoundIndexSearch.rows("))
        #expect(results.contains("store.matchingTrackIDs(for: query)"),
                "the name is matched the same way as Find's name search")

        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("case .mix: !filter.isEmpty || LibrarySearchPolicy.shouldSearch(appState.searchText)"))
    }
}
