import Foundation
import Testing
import GRDB
@testable import TonearmCore

@MainActor
@Suite struct DJTrackPrepStoreTests {
    private func makeStoreWithTrack() async throws -> (LibraryStore, Int64) {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(id: nil, kind: .local, iaIdentifier: nil,
                                                         originalURL: nil, title: "DJ", addedAt: Date(),
                                                         lastResolvedAt: nil, followUpdates: false,
                                                         licenseText: nil, memberCapHit: false,
                                                         localIsFolder: false, artworkTrackId: nil))
        let sourceID = try #require(source.id)
        let track = try await store.insertTrack(Track(id: nil, albumId: nil, sourceId: sourceID,
                                                      title: "Prepared", trackNo: 1, discNo: nil,
                                                      durationSec: 180, codec: "wav", sampleRate: 48_000,
                                                      bitDepthOrBitrate: nil, sortKey: "prepared"))
        return (store, try #require(track.id))
    }

    /// `saveDJMarkings`/`saveDJAnalysis`/`saveDJGrid`/`djTrackPrep(trackId:)` (hot cues, loops,
    /// the analysis-payload blob, and its legacy-`UserDefaults` import) were removed as dead
    /// code — the DJ console that wrote them is gone, and `djLoadTrackInfo` (the only real
    /// reader of this table) only ever read `bpm`/`camelotKey`/`bpmOverride`. See
    /// `testLoadBrowserMetadataUsesDJPrepAsFallback` below for that fallback, constructed
    /// directly against the trimmed `DJTrackPrep` row shape instead.
    @Test func testLoadBrowserMetadataUsesDJPrepAsFallback() async throws {
        let (store, trackID) = try await makeStoreWithTrack()
        try await store.dbQueue.write { db in
            var prep = DJTrackPrep(trackId: trackID, bpm: 126, camelotKey: "8A")
            try prep.insert(db)
        }

        let info = try await store.djLoadTrackInfo(trackIds: [trackID])[trackID]
        #expect(info?.bpm == 126)
        #expect(info?.camelotKey == "8A")
    }

    /// Real report: a track shown as analysed in Sound Index still made Keep
    /// Playing fall back to shuffle. Discovery stores the analysis against the
    /// *selected* asset, which is not always the track's first/lowest asset
    /// row; the reader must trust the analysis row instead of demanding that
    /// its asset id equal `MIN(asset.id)`.
    @Test func testLoadBrowserMetadataUsesAnalysisOnANonFirstAsset() async throws {
        let (store, trackID) = try await makeStoreWithTrack()
        _ = try await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .localRef, bookmark: nil,
            relPath: "first.wav", remoteURL: nil, altRemoteURL: nil,
            sizeBytes: 1, unsupportedReason: nil))
        let selectedAsset = try await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .localRef, bookmark: nil,
            relPath: "selected.wav", remoteURL: nil, altRemoteURL: nil,
            sizeBytes: 1, unsupportedReason: nil))
        let selectedAssetID = try #require(selectedAsset.id)
        try await store.dbQueue.write { db in
            var analysis = DiscoveryTrackAnalysis(
                trackId: trackID, assetId: selectedAssetID, assetRevision: 1,
                // 2 == `DiscoveryPipelineVersion.musicalAnalysis`; the Core
                // test target cannot import StarterGeneratorSupport.
                analysisVersion: 2, bpm: 127, key: "2A")
            try analysis.insert(db)
        }

        let info = try await store.djLoadTrackInfo(trackIds: [trackID])[trackID]
        #expect(info?.bpm == 127,
                "Sound Index analysis must be visible to Keep Playing on any selected asset")
        #expect(info?.camelotKey == "2A")
    }

    @Test func testLoadBrowserMetadataPrefersCurrentDiscoveryAnalysisAndOverride() async throws {
        let (store, trackID) = try await makeStoreWithTrack()
        let asset = try await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .localRef, bookmark: nil,
            relPath: "prepared.wav", remoteURL: nil, altRemoteURL: nil,
            sizeBytes: 1, unsupportedReason: nil))
        let assetID = try #require(asset.id)
        try await store.dbQueue.write { db in
            var analysis = DiscoveryTrackAnalysis(
                trackId: trackID, assetId: assetID, assetRevision: 1,
                analysisVersion: 2, bpm: 128, key: "8B")
            try analysis.insert(db)
            var prep = DJTrackPrep(trackId: trackID, bpm: 124, camelotKey: "7A", bpmOverride: 130)
            try prep.insert(db)
        }

        let info = try await store.djLoadTrackInfo(trackIds: [trackID])[trackID]
        #expect(info?.bpm == 130)
        #expect(info?.camelotKey == "8B")
    }

    /// A real Sound Index can hold thousands of tracks. `djLoadTrackInfo`
    /// must not pass every id in one SQL `IN (...)` clause: older SQLite builds
    /// cap host parameters at 999, which made the whole lookup throw, empty
    /// Keep Playing's candidate pool, and label the entire tail
    /// "Shuffled · no match".
    @Test func testLoadBrowserMetadataHandlesA1200TrackSoundIndex() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(
            id: nil, kind: .local, iaIdentifier: nil, originalURL: nil, title: "DJ",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false))
        let sourceID = try #require(source.id)

        let trackIDs = try await store.dbQueue.write { db -> [Int64] in
            var ids: [Int64] = []
            for index in 0..<1_200 {
                var track = Track(
                    id: nil, albumId: nil, sourceId: sourceID, title: "T\(index)",
                    trackNo: index, discNo: nil, durationSec: 180, codec: "wav",
                    sampleRate: 48_000, bitDepthOrBitrate: nil, sortKey: "t\(index)")
                try track.insert(db)
                let trackID = try #require(track.id)

                var asset = Asset(
                    id: nil, trackId: trackID, kind: .localRef, bookmark: nil,
                    relPath: "t\(index).wav", remoteURL: nil, altRemoteURL: nil,
                    sizeBytes: 1, unsupportedReason: nil)
                try asset.insert(db)
                let assetID = try #require(asset.id)

                var analysis = DiscoveryTrackAnalysis(
                    trackId: trackID, assetId: assetID, assetRevision: 1,
                    analysisVersion: 2, bpm: 120 + Double(index % 10), key: "8A")
                try analysis.insert(db)
                ids.append(trackID)
            }
            return ids
        }
        #expect(trackIDs.count == 1_200)

        let info = try await store.djLoadTrackInfo(trackIds: trackIDs)
        #expect(info.count == 1_200)
        #expect(info[trackIDs[0]]?.bpm == 120)
        #expect(info[trackIDs[0]]?.camelotKey == "8A")
        #expect(info[trackIDs[1_199]]?.bpm == 129)
        #expect(info[trackIDs[1_199]]?.camelotKey == "8A")
    }

}
