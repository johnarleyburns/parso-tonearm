import Foundation
import Testing
@testable import TonearmCore

/// Owner request: connected remote libraries should show the provider's own
/// artwork in the Libraries list and on the library's detail hero, instead of
/// the same plain server glyph.
@Suite struct RemoteProviderArtworkTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testPlexAndEmbyUseDistinctOfficialArtwork() throws {
        let plex = try #require(RemoteConnectorCatalog.connector(for: .plex))
        let emby = try #require(RemoteConnectorCatalog.connector(for: .emby))
        #expect(plex.artworkURL == "https://www.plex.tv/icons/icon-192x192.png")
        #expect(emby.artworkURL == "https://emby.media/android-chrome-192x192.png")
        #expect(plex.artworkURL != emby.artworkURL)

        // WebDAV has no single product website; it keeps the distinct
        // external-drive glyph rather than looking like Plex/Emby.
        let webdav = try #require(RemoteConnectorCatalog.connector(for: .webDAV))
        #expect(webdav.artworkURL == nil)
        #expect(webdav.icon == "externaldrive.connected.to.line.below")
    }

    @Test func testSourceListAndDetailUseProviderArtwork() throws {
        let sources = try source("Sources/Features/Sources/SourcesView.swift")
        #expect(sources.contains("RemoteProviderIconView(connector: connector, cornerRadius: Metrics.cornerIcon)"))
        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(detail.contains("RemoteProviderIconView(connector: connector, cornerRadius: Metrics.glassCornerRadius)"))
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("AsyncImage(url: url)"))
        #expect(components.contains("connector.artworkURL"))
    }
}
