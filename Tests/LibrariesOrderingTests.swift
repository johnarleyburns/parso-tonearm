import Foundation
import Testing
@testable import TonearmCore

/// Field-testing request: Libraries should list local folders alphabetically in "On This
/// Device", and remote providers alphabetically in "Remote" (including Jamendo where its title
/// falls in the order), instead of insertion/catalog order.
@Suite struct LibrariesOrderingTests {
    private func source(_ title: String, id: Int64) -> Source {
        Source(id: id, kind: .local, iaIdentifier: nil, originalURL: nil, title: title,
               addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
               licenseText: nil, memberCapHit: false)
    }

    @Test func testLocalSourcesSortAlphabeticallyCaseInsensitively() {
        let sources = [
            source("Zulu", id: 1),
            source("alpha", id: 2),
            source("Bravo", id: 3),
        ]

        #expect(LibraryCatalogOrder.sortedSources(sources).map(\.title) == [
            "alpha", "Bravo", "Zulu",
        ])
    }

    @Test func testRemoteConnectorsSortAlphabetically() {
        let connectors = LibraryCatalogOrder.sortedConnectors(RemoteConnectorCatalog.all)
        let titles = connectors.map(\.title)

        #expect(titles == titles.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        })
        #expect(titles.first == "archive.org")
        #expect(titles.contains("Google Drive"))
        #expect(titles.contains("Jamendo") == false,
                "Jamendo is a service row, not a RemoteConnector; SourcesView places it itself")
    }

    @Test func testTitlePrecedesSortsJamendoIntoTheRemoteSection() {
        var titles = RemoteConnectorCatalog.all.map(\.title)
        titles.append("Jamendo")
        titles.sort(by: LibraryCatalogOrder.titlePrecedes)

        #expect(titles == [
            "archive.org", "archive.org (Private List)", "Box", "Dropbox", "Emby",
            "Google Drive", "Jamendo", "Jellyfin", "OneDrive", "pCloud", "Plex",
            "SMB", "Subsonic", "WebDAV",
        ])
    }
}
