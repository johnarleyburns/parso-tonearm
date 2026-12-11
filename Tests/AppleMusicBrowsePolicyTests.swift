import Foundation
import Testing
@testable import TonearmCore

/// Find's Apple Music browser searches the catalog when the shared search field
/// has a query. My Music's Apple Music scope shows only the user's own library,
/// so a query must never swap that library for catalog results.
@Suite struct AppleMusicBrowsePolicyTests {
    @Test func testFindSearchesTheCatalogOnlyWhenAQueryExists() {
        #expect(AppleMusicBrowsePolicy.destination(libraryOnly: false, query: "Radiohead")
                == .catalogSearch)
        #expect(AppleMusicBrowsePolicy.showsCatalogSearch(libraryOnly: false, query: "Kid A"))
    }

    @Test func testAnEmptyOrWhitespaceQueryKeepsTheLibrary() {
        #expect(AppleMusicBrowsePolicy.destination(libraryOnly: false, query: "") == .library)
        #expect(AppleMusicBrowsePolicy.destination(libraryOnly: false, query: "   \n")
                == .library)
        #expect(!AppleMusicBrowsePolicy.showsCatalogSearch(libraryOnly: false, query: "  "))
    }

    @Test func testLibraryOnlyNeverLeavesTheUsersOwnAppleMusicLibrary() {
        #expect(AppleMusicBrowsePolicy.destination(libraryOnly: true, query: "Radiohead")
                == .library)
        #expect(!AppleMusicBrowsePolicy.showsCatalogSearch(libraryOnly: true, query: "Kid A"))
    }
}
