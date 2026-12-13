import Foundation
import Testing

/// Owner report after testing build 1162: "my music songs, artists and albums
/// are STILL very laggy". The lists live in `LibraryView`, which is outside
/// the SwiftPM target, so these source contracts pin the cold-scroll fixes at
/// the production call sites.
@Suite struct MyMusicScrollPerformanceContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testSongRowsUseTheCheapListThumbnailPolicy() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct TrackRowThumbnail: View"))
        #expect(components.contains("var presentation: ArtworkPresentation = .listRow"))
        #expect(components.contains("presentation: presentation"))

        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains("TrackRowThumbnail(trackRow: entry.rows.first"))
        #expect(library.contains("presentation: .groupedListRow"),
                "album/artist rows may resolve provider artwork once per group")
    }

    @Test func testArtworkSkipsAnalysisWhenACoverResolvedOrTheRowIsAListThumbnail() throws {
        let artwork = try source("Sources/DesignSystem/ArtworkView.swift")
        #expect(artwork.contains("ArtworkLoadPolicy.needsAnalysis("))
        #expect(artwork.contains("hasResolvedArtwork"))
        #expect(artwork.contains("ArtworkLoadPolicy.allowsKeywordArtwork("))
        #expect(artwork.contains("resolvedPresentation"))
        #expect(artwork.contains("cacheVersion: invalidation.version"),
                "custom-art invalidation must bypass an older thumbnail/miss cache")
        #expect(artwork.contains("ArtworkLoadPolicy.defersThumbnailWork("))
        #expect(artwork.contains("Task.sleep(for: .milliseconds("),
                "a fast fling must cancel rows before their artwork chain starts")

        #expect(artwork.contains("case missing"),
                "an unindexed track must be remembered as missing, not re-queried on every appearance")
        let cacheStart = try #require(artwork.range(of: "private actor TrackAnalysisSummaryCache"))
        let cacheEnd = try #require(artwork.range(
            of: "struct ArtworkView: View {",
            range: cacheStart.upperBound..<artwork.endIndex))
        let cacheBody = artwork[cacheStart.lowerBound..<cacheEnd.lowerBound]
        #expect(cacheBody.contains("cache[trackId] = .missing"))
        #expect(cacheBody.contains("return nil"))
    }

    @Test func testThumbnailMissesPersistAndSpeculativeNetworkIsOptIn() throws {
        let service = try source("Sources/Media/ArtworkService.swift")
        #expect(service.contains("allowsNetworkLookup: Bool = true"))
        #expect(service.contains("cacheVersion: Int = 0"))
        #expect(service.contains("readThumbnailMiss"))
        #expect(service.contains("writeThumbnailMiss"))
        #expect(service.contains("removeThumbnailMiss"))
        #expect(service.contains("if allowNetworkLookup, !Task.isCancelled"),
                "list rows must never fan out one iTunes search per song")
        #expect(service.contains("await iTunesArtwork(trackId:"))
        #expect(service.contains("Task.isCancelled"),
                "a row scrolled off screen must stop before the expensive fallbacks")
    }

    @Test func testLibraryRowsDoNotCaptureTheWholePlaybackArray() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(!library.contains("entryRow(entry, playbackRows: renderedPlaybackRows)"))
        #expect(!library.contains("entryRow(_ entry: LibraryBrowse.Entry, playbackRows:"))
    }
}
