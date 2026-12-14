import Foundation
import Testing
@testable import TonearmCore
@testable import TonearmDiscovery

/// Keep Playing as an endless one-by-one Sound Index chain: each indexed item
/// matches BPM ±8% and a compatible Camelot key, picks randomly among all
/// valid matches, and becomes the anchor for the next item. Excluded tracks
/// are never repeated.
@Suite struct KeepPlayingMixContinuationTests {
    private func seed(
        _ store: LibraryStore,
        tracks: [(bpm: Double, key: String, genre: String, energy: Double?)]
    ) async throws -> [Int64] {
        try await seedWithDurations(
            store,
            tracks: tracks.map {
                (bpm: $0.bpm, key: $0.key, genre: $0.genre, energy: $0.energy, duration: 200.0)
            })
    }

    private func seedWithDurations(
        _ store: LibraryStore,
        tracks: [(bpm: Double, key: String, genre: String, energy: Double?, duration: Double)]
    ) async throws -> [Int64] {
        let source = try await store.insertSource(Source(
            id: nil, kind: .local, iaIdentifier: nil, originalURL: nil, title: "Test", addedAt: Date(),
            lastResolvedAt: nil, followUpdates: false, licenseText: nil, memberCapHit: false))
        var ids: [Int64] = []
        for (index, spec) in tracks.enumerated() {
            let track = try await store.insertTrack(Track(
                id: nil, albumId: nil, sourceId: source.id!, title: "T\(index)", trackNo: nil, discNo: nil,
                durationSec: spec.duration, codec: "MP3", sampleRate: nil, bitDepthOrBitrate: nil,
                sortKey: "t\(index)", genre: spec.genre, composer: nil, artistId: nil))
            let asset = try await store.insertAsset(Asset(
                id: nil, trackId: track.id!, kind: .remote, bookmark: nil, relPath: nil,
                remoteURL: "https://example.com/\(index).mp3", altRemoteURL: nil, sizeBytes: nil,
                unsupportedReason: nil, persistedArtworkURL: nil))
            try await store.seedBuiltInMusicalAnalysis(
                trackId: track.id!, assetId: asset.id!, analysisVersion: DiscoveryPipelineVersion.musicalAnalysis,
                bpm: spec.bpm, key: spec.key, energy: spec.energy, scopeSeconds: 60, completedAt: Date())
            ids.append(track.id!)
        }
        return ids
    }

    /// A playable track with no BPM/key analysis yet — a just-imported track,
    /// a remote item, or an Apple Music row. It is a real queue predecessor.
    private func insertUnanalyzedTrack(_ store: LibraryStore) async throws -> Int64 {
        let source = try await store.insertSource(Source(
            id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
            title: "Unindexed \(UUID().uuidString)", addedAt: Date(),
            lastResolvedAt: nil, followUpdates: false, licenseText: nil, memberCapHit: false))
        let track = try await store.insertTrack(Track(
            id: nil, albumId: nil, sourceId: source.id!, title: "Unindexed", trackNo: nil,
            discNo: nil, durationSec: 200, codec: "MP3", sampleRate: nil, bitDepthOrBitrate: nil,
            sortKey: "unindexed", genre: "House", composer: nil, artistId: nil))
        _ = try await store.insertAsset(Asset(
            id: nil, trackId: track.id!, kind: .remote, bookmark: nil, relPath: nil,
            remoteURL: "https://example.com/unindexed.mp3", altRemoteURL: nil, sizeBytes: nil,
            unsupportedReason: nil, persistedArtworkURL: nil))
        return track.id!
    }

    @Test func testContinuationFollowsTheRulesOneByOne() async throws {
        let store = try LibraryStore(inMemory: true)
        var specs: [(bpm: Double, key: String, genre: String, energy: Double?)] = []
        for index in 0..<30 { specs.append((120 + Double(index % 5), ["8A", "9A", "8B"][index % 3], "House", 5)) }
        for index in 0..<30 { specs.append((121 + Double(index % 3), "8A", "Techno", 6)) }
        specs.append((60, "3B", "House", 1))  // incompatible: never follows a 120 BPM 8A track
        let ids = try await seed(store, tracks: specs)
        let provider = KeepPlayingMixContinuation(store: store)

        let result = await provider.mixContinuation(after: ids[0], excluding: [ids[1], ids[2]], limit: 8)
        #expect(!result.isRelaxed)
        let next = result.trackIDs
        #expect(next.count == 8)
        #expect(Set(next).count == next.count, "a chain never repeats a track")
        #expect(!(next.contains(ids[1]) || next.contains(ids[2]) || next.contains(ids[0])))
        #expect(!next.contains(ids.last!))
        let byID = Dictionary(uniqueKeysWithValues: zip(ids, specs))
        var previous = byID[ids[0]]!
        for id in next {
            let spec = byID[id]!
            #expect(MixCompatibility.standard.bpmCompatible(previous.bpm, spec.bpm))
            #expect(MixCompatibility.keysCompatible(previous.key, spec.key))
            previous = spec
        }
    }

    // MARK: - Exact one-by-one chain requirements (2026-12-14)

    /// The chain is driven by the requested number of items, never by
    /// MixPlanner's target-duration goal. A long analysed anchor (a DJ mix,
    /// podcast, or long import) used to satisfy the whole duration target by
    /// itself, leaving `dropFirst()` empty and sending the player to Shuffled
    /// even though strict matches existed.
    @Test func testLongAnalysedAnchorStillFillsAStrictChain() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seedWithDurations(store, tracks: [
            (bpm: 120, key: "8A", genre: "House", energy: 5, duration: 3600),
            (bpm: 120, key: "8A", genre: "House", energy: 5, duration: 200),
            (bpm: 121, key: "9A", genre: "House", energy: 4, duration: 200),
            (bpm: 122, key: "8B", genre: "House", energy: 6, duration: 200),
            (bpm: 119, key: "8A", genre: "House", energy: 3, duration: 200),
            (bpm: 123, key: "7A", genre: "House", energy: 7, duration: 200),
            (bpm: 118, key: "8A", genre: "House", energy: 2, duration: 200),
        ])
        let specs: [(bpm: Double, key: String)] = [
            (120, "8A"), (120, "8A"), (121, "9A"), (122, "8B"),
            (119, "8A"), (123, "7A"), (118, "8A"),
        ]
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: ids[0], excluding: [ids[0]], limit: 5)
        #expect(!result.isRelaxed)
        #expect(result.trackIDs.count == 5,
                "a long anchor must still get five strict one-by-one matches")
        #expect(!result.trackIDs.contains(ids[0]))
        let byID = Dictionary(uniqueKeysWithValues: zip(ids, specs))
        var previous = byID[ids[0]]!
        for id in result.trackIDs {
            let spec = try #require(byID[id])
            #expect(MixCompatibility.standard.bpmCompatible(previous.bpm, spec.bpm))
            #expect(MixCompatibility.keysCompatible(previous.key, spec.key))
            previous = spec
        }
    }

    /// Stored Camelot codes are normalized before matching. Lowercase keys
    /// were accepted into the pool by `MixCompatibility.isCamelot` but then
    /// rejected by `CamelotKey(code:)` inside MixPlanner, silently emptying
    /// every continuation.
    @Test func testLowercaseCamelotKeysAreNormalizedBeforeMatching() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8a", "House", 5),
            (121, "9a", "House", 5),
            (122, "9a", "House", 5),
            (123, "9a", "House", 5),
        ])
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: ids[0], excluding: [ids[0]], limit: 3)
        #expect(!result.isRelaxed)
        #expect(result.trackIDs.count == 3)
        #expect(!result.trackIDs.contains(ids[0]))
        for id in result.trackIDs {
            #expect(ids.dropFirst().contains(id))
        }
    }

    /// Every valid match belongs to S and must be eligible for the random
    /// choice. MixPlanner's energy/tempo scoring always picked the same
    /// lowest-energy candidate; the owner's algorithm chooses randomly among
    /// all matching tracks.
    @Test func testEveryValidMatchCanBeChosenRandomly() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),   // anchor
            (120, "8A", "House", 5),   // valid, same energy
            (120, "8A", "House", 1),   // valid, low energy (old planner always picked this? or high)
            (120, "8A", "House", 9),   // valid, high energy
            (120, "8B", "House", 5),   // valid relative-key neighbour
        ])
        let provider = KeepPlayingMixContinuation(store: store)
        var firstPicks = Set<Int64>()
        for _ in 0..<60 {
            let result = await provider.mixContinuation(
                after: ids[0], excluding: [ids[0]], limit: 1)
            if let first = result.trackIDs.first {
                firstPicks.insert(first)
            }
        }
        #expect(firstPicks.count > 1,
                "multiple valid matches must be chosen randomly, not always by energy score")
        #expect(firstPicks.isSubset(of: Set(ids.dropFirst())))
        #expect(!firstPicks.contains(ids[0]))
    }

    /// Owner report: when the now-playing item has no Sound Index row, the
    /// generated tail was all Shuffled even though the analysed library had
    /// strict pairs. The unindexed predecessor starts from a random indexed
    /// seed that can form a chain; the next row strictly matches that seed and
    /// every later row matches the one before it.
    @Test func testUnindexedAnchorPicksAChainableSeedAndTheNextRowMatchesIt() async throws {
        let store = try LibraryStore(inMemory: true)
        // 40 isolated analysed tracks: each BPM is 20% above the previous one,
        // so no pair is within ±8% of any other (a fixed +20 BPM step shrinks
        // below 8% as the base BPM grows).
        var specs: [(bpm: Double, key: String, genre: String, energy: Double?)] = []
        for index in 0..<40 {
            specs.append((60 * pow(1.2, Double(index)), "1A", "Isolated", 5))
        }
        // Three tracks that form one strict chain.
        specs.append((120, "8A", "House", 5))
        specs.append((121, "8A", "House", 5))
        specs.append((122, "8A", "House", 5))
        let ids = try await seed(store, tracks: specs)
        let chainIDs = Set(ids.suffix(3))
        let unindexed = try await insertUnanalyzedTrack(store)
        let provider = KeepPlayingMixContinuation(store: store)

        for attempt in 0..<8 {
            let result = await provider.mixContinuation(
                after: unindexed, excluding: [unindexed], limit: 3)
            #expect(result.trackIDs.count == 3,
                    "attempt \(attempt): unindexed anchor must seed a full strict chain, not shuffle")
            #expect(!result.isRelaxed)
            #expect(Set(result.trackIDs).isSubset(of: chainIDs),
                    "the chain must come from the only strict cluster")
            let byID = Dictionary(uniqueKeysWithValues: zip(ids, specs))
            var previous = try #require(byID[result.trackIDs[0]])
            for id in result.trackIDs.dropFirst() {
                let spec = try #require(byID[id])
                #expect(MixCompatibility.standard.bpmCompatible(previous.bpm, spec.bpm))
                #expect(MixCompatibility.keysCompatible(previous.key, spec.key))
                previous = spec
            }
        }
    }

    /// Owner report: exact-BPM tracks with incompatible Camelot keys were
    /// being chosen as "nearest" matches and queued as if they were mix
    /// matches. A 2A track may only continue to 1A, 3A, or 2B; BPM proximity
    /// never overrides that hard harmonic gate.
    @Test func testNoStrictContinuationReturnsEmptyInsteadOfIncompatibleNearest() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5), (110, "3B", "House", 5), (180, "11B", "Jazz", 5),
        ])
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: ids[0], excluding: [], limit: 5)
        #expect(result.trackIDs.isEmpty,
                "no analysed track is within ±8% and Camelot-compatible; never invent one")
        #expect(!result.isRelaxed)
    }

    /// The owner's exact rule, stated as 2A → 1A/3A/2B. A same-number other
    /// letter or a one-number neighbour is allowed; every other key is not.
    @Test func testTwoAOnlyContinuesToItsHarmonicNeighbours() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "2A", "House", 5),   // anchor
            (121, "1A", "House", 5),   // compatible
            (122, "3A", "House", 5),   // compatible
            (119, "2B", "House", 5),   // compatible
            (120, "7B", "House", 5),   // exact BPM, incompatible
            (120, "2A", "House", 5),   // same key, compatible
        ])
        let compatible = Set([ids[1], ids[2], ids[3], ids[5]])
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: ids[0], excluding: [], limit: 5)
        #expect(!result.trackIDs.isEmpty)
        #expect(Set(result.trackIDs).isSubset(of: compatible),
                "2A may only continue to 1A, 3A, 2B, or 2A")
        #expect(!result.trackIDs.contains(ids[4]),
                "exact BPM does not make an incompatible Camelot key mixable")
    }

    @Test func testExactBpmDoesNotOverrideAnIncompatibleCamelotKey() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),   // anchor
            (120, "1A", "House", 5),   // exact BPM, incompatible key
            (121, "9A", "House", 5),   // within ±8%, compatible key
        ])
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: ids[0], excluding: [], limit: 5)
        #expect(result.trackIDs == [ids[2]],
                "the compatible-key track wins even though its BPM is not exact")
    }

    // MARK: - The player's exclusion set contains the anchor

    /// `AudioPlayer.currentKeepPlayingExclusions()` excludes every queued
    /// track, including the very track the mix must continue from. The anchor
    /// must stay in the provider's candidate set so the strict planner locks
    /// it first; otherwise the chain starts from an arbitrary analysed track
    /// that may be 50 BPM away.
    @Test func testAnchorStillLeadsTheMixWhenThePlayerExcludesEveryQueuedTrack() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),   // anchor
            (170, "3B", "Techno", 5),  // a strict cluster far from the anchor
            (171, "4B", "Techno", 5),
            (172, "3B", "Techno", 5),
        ])
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: ids[0], excluding: [ids[0]], limit: 2)
        #expect(result.trackIDs.isEmpty,
                "no strict ±8% / compatible-key continuation exists from 120 BPM / 8A")
        #expect(!result.trackIDs.contains(ids[0]))
    }

    // MARK: - An unanalysed predecessor must not force a shuffle

    /// Automatic queue completion after a track with no BPM/key analysis (a
    /// just-imported track, a remote row, or Apple Music) used to return
    /// `.empty`, so the player appended a random shuffle marked
    /// "Shuffled · no match". With a large
    /// analysed library the tail must still be a real mix: pick an analysed
    /// seed and chain under the strict rules from it. The first pick cannot
    /// be matched to an unanalysed predecessor; everything after it can.
    @Test func testUnanalysedPredecessorStartsAnAnalysedChainInsteadOfEmpty() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),
            (120, "8A", "House", 5),
            (120, "8A", "House", 5),
            (120, "8A", "House", 5),
        ])
        let unindexed = try await insertUnanalyzedTrack(store)
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: unindexed, excluding: [unindexed], limit: 4)
        #expect(!result.trackIDs.isEmpty,
                "a large analysed library must still continue instead of falling back to a shuffle")
        #expect(!result.isRelaxed, "four 120 BPM / 8A tracks form a strict chain")
        #expect(result.trackIDs.count == 4)
        #expect(!result.trackIDs.contains(unindexed))
        #expect(Set(result.trackIDs).isSubset(of: Set(ids)))
    }

    /// When the analysed library has no strict pair, there is no honest
    /// musical continuation to invent.
    @Test func testUnanalysedPredecessorWithoutStrictPairsReturnsEmpty() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),
            (140, "10B", "House", 5),
            (170, "3B", "Techno", 5),
        ])
        let unindexed = try await insertUnanalyzedTrack(store)
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: unindexed, excluding: [unindexed], limit: 3)
        #expect(result.trackIDs.isEmpty,
                "without a strict pair the honest answer is empty, not an incompatible nearest pick")
        #expect(!result.isRelaxed)
        #expect(!result.trackIDs.contains(unindexed))
        #expect(Set(result.trackIDs).isSubset(of: Set(ids)))
    }

    /// Nothing analysed anywhere: the honest answer is still empty so the
    /// player's visible shuffle fallback can run.
    @Test func testNoAnalysedTracksStillReturnsEmpty() async throws {
        let store = try LibraryStore(inMemory: true)
        let unindexed = try await insertUnanalyzedTrack(store)
        let result = await KeepPlayingMixContinuation(store: store).mixContinuation(
            after: unindexed, excluding: [unindexed], limit: 3)
        #expect(result.trackIDs.isEmpty)
        #expect(!result.isRelaxed)
    }

    // MARK: - Listen recommendations

    /// Listen's "Recommended for you" uses the same analysed pool as Keep
    /// Playing, one pick per top song, and must never recommend a song that is
    /// currently visible in the top-10 list (the caller passes those ids in
    /// `excluding`).
    @Test func testRecommendationsExcludeEveryTopSongAndStayMusical() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),   // top song 1
            (122, "8A", "House", 5),   // already a top song: excluded
            (124, "9A", "House", 5),   // recommendation candidate
            (170, "3B", "Techno", 5),  // musically unrelated
            (126, "8B", "House", 6),   // top song 2
            (127, "8B", "House", 7),   // recommendation candidate
        ])
        let result = await KeepPlayingMixContinuation(store: store).recommendations(
            anchors: [ids[0], ids[4]],
            excluding: [ids[0], ids[1], ids[4]],
            limit: 2)

        #expect(result.trackIDs.count == 2)
        #expect(Set(result.trackIDs).isDisjoint(with: [ids[0], ids[1], ids[4]]),
                "a currently visible top song must never be recommended")
        #expect(!result.trackIDs.contains(ids[3]),
                "the recommendation must come from the analysed BPM/key/energy neighbourhood")
        #expect(Set(result.trackIDs).isSubset(of: [ids[2], ids[5]]))
    }

    /// A top song with no BPM/key analysis cannot anchor a musical
    /// recommendation. It must be skipped, not replaced by a random analysed
    /// seed (that is correct for Keep Playing, wrong for "similar to this").
    @Test func testRecommendationsSkipUnanalysedAnchors() async throws {
        let store = try LibraryStore(inMemory: true)
        let ids = try await seed(store, tracks: [
            (120, "8A", "House", 5),
            (121, "8A", "House", 5),
            (122, "8A", "House", 5),
        ])
        let unindexed = try await insertUnanalyzedTrack(store)
        let result = await KeepPlayingMixContinuation(store: store).recommendations(
            anchors: [unindexed, ids[0]],
            excluding: [ids[0]],
            limit: 2)

        #expect(!result.trackIDs.isEmpty)
        #expect(Set(result.trackIDs).isSubset(of: ids))
        #expect(!result.trackIDs.contains(unindexed))
    }

    @Test func testRecommendationsWithoutAnyAnalysisReturnEmpty() async throws {
        let store = try LibraryStore(inMemory: true)
        let unindexed = try await insertUnanalyzedTrack(store)
        let result = await KeepPlayingMixContinuation(store: store).recommendations(
            anchors: [unindexed], excluding: [], limit: 10)
        #expect(result.trackIDs.isEmpty)
    }
}
