import Foundation
import Testing

/// Contracts for the provider-branding pass, the curated archive.org Find
/// collections, and the two 2026-12 layout fixes (Now Playing cover alignment
/// and the watch Home hero).
@Suite struct ProviderBrandingAndFindCollectionsTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testEveryServiceProviderShipsALocalBrandMark() throws {
        let logos = try source("Sources/Remote/ProviderLogo.swift")
        for asset in ["ProviderDropbox", "ProviderGoogleDrive", "ProviderOneDrive",
                      "ProviderPCloud", "ProviderBox", "ProviderSubsonic",
                      "ProviderJellyfin", "ProviderEmby", "ProviderPlex",
                      "ProviderArchiveOrg", "ProviderJamendo"] {
            #expect(logos.contains(asset), "missing mapping for \(asset)")
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for asset in ["ProviderDropbox", "ProviderGoogleDrive", "ProviderOneDrive",
                      "ProviderPCloud", "ProviderBox", "ProviderSubsonic",
                      "ProviderJellyfin", "ProviderEmby", "ProviderPlex",
                      "ProviderArchiveOrg", "ProviderJamendo"] {
            let path = root.appendingPathComponent(
                "Resources/Assets.xcassets/Providers/\(asset).imageset/\(asset).png")
            #expect(FileManager.default.fileExists(atPath: path.path), "missing \(asset).png")
        }

        let connector = try source("Sources/Remote/RemoteConnectorCatalog.swift")
        #expect(connector.contains("public var logoAsset: String?"))
        #expect(connector.contains("case \"dropbox\": return \"ProviderDropbox\""))

        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("if let logoAsset"))
        #expect(components.contains("Image(logoAsset)"))

        let sources = try source("Sources/Features/Sources/SourcesView.swift")
        #expect(sources.contains("ProviderLogo.assetName(for: source.kind)"))
        #expect(sources.contains("logoAsset: connector.logoAsset"))

        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(detail.contains("ProviderLogo.assetName(for: source.kind)"))
    }

    @Test func testCuratedArchiveCollectionsAreAvailableAsFindPills() throws {
        let collections = try source("Sources/Features/Find/CuratedCollectionsFindView.swift")
        for identifier in ["bach-well-tempered-clavier-book-1", "musopen-chopin",
                           "lp_the-complete-piano-sonatas-on-thirteen-dis_ludwig-van-beethoven-artur-schnabel_0",
                           "The_Open_Goldberg_Variations-11823"] {
            #expect(collections.contains(identifier), "missing \(identifier)")
        }
        #expect(collections.contains("SourceService(preferFLAC: false).preview"))
        #expect(collections.contains("RemoteNode("))
        #expect(collections.contains("artworkURL"))
        #expect(collections.contains("archive.org/download/bach-well-tempered-clavier-book-1/cover.jpg"))
        #expect(collections.contains("upload.wikimedia.org/wikipedia/commons"))
        #expect(collections.contains("CuratedCollectionTrackRow("))

        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("ClassicalFindView("))
        #expect(find.contains("CuratedCollectionsFindView("))
        #expect(find.contains("selectedCollection = nil"))

        let classical = try source("Sources/Features/Find/ClassicalFindView.swift")
        #expect(classical.contains("CuratedCollection.all"))
        #expect(classical.contains("FindTrackDetails.remote("),
                "classical rows open the shared detail sheet")
        #expect(classical.contains("playlistName: visible.group.collection.collectionTitle"))

        for asset in ["CollectionBachWTC", "CollectionChopin",
                      "CollectionBeethoven", "CollectionGoldberg"] {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            let path = root.appendingPathComponent(
                "Resources/Assets.xcassets/Collections/\(asset).imageset/\(asset).png")
            #expect(FileManager.default.fileExists(atPath: path.path), "missing \(asset).png")
        }
    }

    @Test func testNowPlayingCoverMatchesTheScrubberWidth() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(!nowPlaying.contains(".frame(maxWidth: 360)"),
                "the 360 pt cap made the cover narrower than the scrubber on large iPhones")
        #expect(nowPlaying.contains("Match the scrubber exactly"))
    }

    @Test func testWatchHomeHeroDropsArtworkAndTheWatchChip() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let home = try String(contentsOf: root.appendingPathComponent("WatchApp/Views/WatchRootView.swift"),
                              encoding: .utf8)
        let start = try #require(home.range(of: "struct WatchHomeHero: View"))
        let end = try #require(home.range(of: "private struct Hero", range: start.upperBound..<home.endIndex))
        let hero = String(home[start.lowerBound..<end.lowerBound])
        #expect(!hero.contains("WatchArtTile"))
        #expect(!hero.contains("WatchTargetChip"))
        #expect(hero.contains(".font(.subheadline.weight(.semibold))"))
        #expect(hero.contains(".frame(width: 28, height: 28)"))
    }
}
