import Foundation
import Testing
import GRDB
@testable import TonearmCore

@Suite struct RecommendationExclusionTests {

    private func seed(_ store: LibraryStore, nodeID: String) async throws -> Int64 {
        let source = try await store.insertSource(
            Source(id: nil, kind: .jamendoGenre, iaIdentifier: nil, originalURL: nil,
                   title: "Src", addedAt: Date(), lastResolvedAt: nil,
                   followUpdates: false, licenseText: nil, memberCapHit: false,
                   localIsFolder: false, artworkTrackId: nil))
        let track = try await store.insertTrack(
            Track(id: nil, albumId: nil, sourceId: try #require(source.id), title: "T",
                  trackNo: 1, discNo: nil, durationSec: nil, codec: nil,
                  sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "a"))
        let trackId = try #require(track.id)
        _ = try await store.insertAsset(
            Asset(id: nil, trackId: trackId, kind: .remote, bookmark: nil, relPath: nil,
                  remoteURL: "https://x/\(nodeID)", altRemoteURL: nil, sizeBytes: nil,
                  unsupportedReason: nil, remoteNodeID: nodeID))
        return trackId
    }

    @Test func testExcludeAndLookup() async throws {
        let store = try LibraryStore(inMemory: true)
        try await store.excludeFromRecommendations(sourceKind: .jamendoGenre, remoteNodeID: "abc",
                                                   reason: "neverRecommend")
        let hit = try await store.isExcludedFromRecommendations(sourceKind: .jamendoGenre, remoteNodeID: "abc")
        let otherNode = try await store.isExcludedFromRecommendations(sourceKind: .jamendoGenre, remoteNodeID: "z")
        let otherKind = try await store.isExcludedFromRecommendations(sourceKind: .plex, remoteNodeID: "abc")
        #expect(hit)
        #expect(!otherNode)
        #expect(!otherKind)
        let ids = try await store.excludedRemoteNodeIDs(sourceKind: .jamendoGenre)
        #expect(ids == ["abc"])
    }

    @Test func testDeleteWritesSurvivingExclusionAndReAddStaysExcluded() async throws {
        let store = try LibraryStore(inMemory: true)
        let oldId = try await seed(store, nodeID: "n1")
        try await store.deleteTrack(id: oldId)
        let excluded = try await store.isExcludedFromRecommendations(sourceKind: .jamendoGenre, remoteNodeID: "n1")
        #expect(excluded)
        let reason = try await store.dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT reason FROM recommendation_exclusion WHERE remoteNodeID = 'n1'")
        }
        #expect(reason == "removedFromLibrary")

        let newId = try await seed(store, nodeID: "n1")
        #expect(newId != oldId)
        let ids = try await store.excludedTrackIDs()
        #expect(ids == [newId])
    }

    @Test func testFindBlocklistStoresMetadataAndCanBeEdited() async throws {
        let store = try LibraryStore(inMemory: true)
        try await store.excludeFromRecommendations(
            sourceKind: .jamendoGenre, remoteNodeID: "track-9", reason: "notInterested",
            displayTitle: "Night Drive", displayArtist: "Nova", displayAlbum: "Neon",
            sourceTitle: "Jamendo", artworkURL: "https://img.example/neon.jpg")

        let entries = try await store.recommendationExclusions()
        #expect(entries.count == 1)
        #expect(entries.first?.displayTitle == "Night Drive")
        #expect(entries.first?.displayArtist == "Nova")
        #expect(entries.first?.sourceTitle == "Jamendo")
        #expect(entries.first?.reason == "notInterested")

        let exclusion = try #require(entries.first)
        try await store.removeRecommendationExclusion(
            sourceKind: exclusion.sourceKind, remoteNodeID: exclusion.remoteNodeID)
        let remaining = try await store.recommendationExclusions()
        #expect(remaining.isEmpty)

        try await store.excludeFromRecommendations(
            sourceKind: .jamendoGenre, remoteNodeID: "track-9", reason: "notInterested")
        try await store.clearRecommendationExclusions()
        let cleared = try await store.recommendationExclusions()
        #expect(cleared.isEmpty)
    }

    @Test func testRemoteNodeIDsInLibraryAreSourceScoped() async throws {
        let store = try LibraryStore(inMemory: true)
        _ = try await seed(store, nodeID: "track-1")
        _ = try await seed(store, nodeID: "track-2")
        let found = try await store.remoteNodeIDsInLibrary(
            sourceKind: .jamendoGenre, nodeIDs: ["track-1", "track-2", "track-3"])
        #expect(found == ["track-1", "track-2"])
        let other = try await store.remoteNodeIDsInLibrary(
            sourceKind: .plex, nodeIDs: ["track-1"])
        #expect(other.isEmpty)
    }

    @Test func testViewWiringIsPinned() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let comps = try String(contentsOf: root.appendingPathComponent("Sources/Features/Components.swift"))
        #expect(comps.contains("if showNeverRecommend"))
        #expect(comps.contains("excludeFromRecommendations(row)"))
        let myMusic = try String(contentsOf: root.appendingPathComponent("Sources/Features/MyMusic/MyMusicView.swift"))
        #expect(myMusic.contains("showNeverRecommend: true"))
    }
}
