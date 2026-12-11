import Foundation
import Testing

/// The owner-facing Find contract, pinned as source contracts because the
/// SwiftUI surfaces are app-target files:
/// - no Find tap starts playback;
/// - every tap opens the same Listen-style detail sheet;
/// - the sheet always offers Play Now, Play Next, Add to Queue, and Dismiss;
/// - Find contains no "+" controls.
@Suite struct FindDetailSheetContractTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private static let locales = ["en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans"]

    @Test func testSharedDetailSheetCarriesEveryRequiredFieldAndAction() throws {
        let card = try source("Sources/Features/Listen/TrackDetailCard.swift")

        #expect(card.contains("ArtworkView(trackRow: row"))
        #expect(card.contains("Text(detail.title)"))
        #expect(card.contains("Text(detail.artist"))
        #expect(card.contains("durationAndLocation"))
        #expect(card.contains("Text(durationAndLocation)"))
        #expect(card.contains("\"Play Now\""))
        #expect(card.contains("\"Play Next\""))
        #expect(card.contains("\"Add to Queue\""))
        #expect(card.contains("\"Dismiss\""))
        #expect(!card.contains("text.badge.plus"),
                "Find must not show a + icon anywhere, including the sheet")
    }

    @Test func testEveryFindTapSiteUsesTheSharedSheet() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("remoteTap: .details"))
        #expect(find.contains("tap: .details"),
                "the BPM/key/energy result list must also open the detail sheet")

        let paths = [
            "Sources/Features/Find/AppleMusicFindView.swift",
            "Sources/Features/Find/ArchiveCollectionsFindView.swift",
            "Sources/Features/Find/ClassicalFindView.swift",
            "Sources/Features/Find/CreativeCommonsFindView.swift",
            "Sources/Features/Find/CuratedCollectionsFindView.swift",
            "Sources/Features/Find/PodcastsFindView.swift",
            "Sources/Features/Find/RadioTalkFindView.swift",
            "Sources/Features/MyMusic/UnifiedSearchResultsView.swift",
            "Sources/Features/MyMusic/FilteredMusicResultsView.swift",
        ]
        for path in paths {
            let view = try source(path)
            #expect(view.contains("trackDetailSheet(for:"),
                    "\(path) must present the shared detail sheet")
            #expect(!view.contains("plus.circle"),
                    "\(path) must not contain a + control")
        }
    }

    @Test func testRemoteSheetActionsUseTheUnifiedQueue() throws {
        let factory = try source("Sources/Features/Find/FindTrackDetail.swift")
        #expect(factory.contains("RemoteFindActions.play("))
        #expect(factory.contains("RemoteFindActions.playNext("))
        #expect(factory.contains("RemoteFindActions.addToQueue("))
        #expect(factory.contains("item.displayArtwork"))
    }

    @Test func testAppleMusicRowsNoLongerPlayOrQueueOnTap() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")

        #expect(view.contains("showDetail(song)"))
        #expect(view.contains("showDetail(album)"))
        #expect(view.contains("showDetail(artist)"))
        #expect(!view.contains("addToQueueButton"))
        #expect(!view.contains("addQueueButton"))
        #expect(view.contains("chevron.right"),
                "Apple Music rows use the shared Find disclosure affordance, never a +")
        #expect(try source("Sources/Features/Find/AppleMusicScreenshotView.swift")
            .contains("chevron.right"),
                "the App Store fixture must show the same row affordance as the app")
        #expect(!view.contains("ellipsis.circle"),
                "an action-menu glyph promises a menu these rows never show")
        #expect(view.contains("controller.playNow(songs)"),
                "Play Now is still reachable from the sheet")
        #expect(view.contains("controller.playNext"))
        #expect(view.contains("controller.addToQueue"))
    }

    @Test func testAppleMusicArtworkFallsBackToTaggedLookup() throws {
        let service = try source("Sources/Media/ArtworkService.swift")
        let store = try source("Sources/Data/LibraryStore+AppleMusic.swift")

        #expect(service.contains("let isAppleMusic = assetKind == .appleMusic"))
        #expect(service.contains("isRemote || isAppleMusic"),
                "Apple Music rows must feed artist/album tags into the iTunes fallback")
        #expect(service.contains("static let cacheGeneration = 3"),
                "the artwork cache must drop old not-found results after this fix")
        #expect(store.contains("if let artworkURL = reference.artworkURL, !artworkURL.isEmpty"),
                "a later upsert without artwork must preserve the stored cover")
    }

    @Test func testFindAccessibilityHintIsTranslatedForEveryLocale() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: Any])
        let entry = try #require(strings["Opens track details"] as? [String: Any])
        let localizations = try #require(entry["localizations"] as? [String: Any])
        for locale in Self.locales {
            let localization = try #require(localizations[locale] as? [String: Any],
                                            "Opens track details missing \(locale)")
            let unit = try #require(localization["stringUnit"] as? [String: Any])
            let value = try #require(unit["value"] as? String)
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
