import Testing
@testable import TonearmCore

/// Owner report: My Music's Songs/Artists/Albums lists still stuttered on a
/// large library after the first row-observation fix. Each row was allowed to
/// run the full artwork fallback chain — a per-track analysis SQLite query, a
/// speculative iTunes network search, and a main-actor Core Image duotone —
/// during a scroll. A list thumbnail must only do work that can pay off on
/// screen; the rich fallbacks stay on full-size artwork.
@Suite struct ArtworkLoadPolicyTests {
    @Test func testListRowsAvoidSpeculativeWork() {
        #expect(!ArtworkLoadPolicy.allowsSpeculativeNetworkLookup(.listRow))
        #expect(!ArtworkLoadPolicy.needsAnalysis(.listRow, hasResolvedArtwork: false))
        #expect(!ArtworkLoadPolicy.allowsKeywordArtwork(.listRow))
        #expect(ArtworkLoadPolicy.defersThumbnailWork(.listRow))
    }

    @Test func testGroupedRowsMayResolveArtworkButStayCheapPerTrack() {
        #expect(ArtworkLoadPolicy.allowsSpeculativeNetworkLookup(.groupedListRow),
                "albums/artists are far fewer rows; one iTunes match per group is affordable")
        #expect(!ArtworkLoadPolicy.needsAnalysis(.groupedListRow, hasResolvedArtwork: false),
                "group rows still never run the per-track analysis query")
        #expect(!ArtworkLoadPolicy.allowsKeywordArtwork(.groupedListRow),
                "group rows never run the main-actor duotone")
    }

    @Test func testFullArtworkKeepsTheRichFallback() {
        #expect(ArtworkLoadPolicy.allowsSpeculativeNetworkLookup(.full))
        #expect(ArtworkLoadPolicy.needsAnalysis(.full, hasResolvedArtwork: false))
        #expect(!ArtworkLoadPolicy.needsAnalysis(.full, hasResolvedArtwork: true),
                "real artwork wins; never query analysis just to tint a cover that is already showing")
        #expect(ArtworkLoadPolicy.allowsKeywordArtwork(.full))
        #expect(!ArtworkLoadPolicy.defersThumbnailWork(.full))
    }
}
