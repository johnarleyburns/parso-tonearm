import Foundation
import TonearmCore

/// Keep Playing as an endless mix: from the last queued track, the next tracks
/// that Build a Mix's rules allow (±8% BPM, compatible Camelot key, energy as
/// a soft cost), chosen by the same planner — from the anchor's own genre when
/// that genre can continue, otherwise from the whole analysed library.
///
/// If no pair satisfies the strict rule, the nearest analysed tracks by BPM,
/// key and energy are used instead (still a musical pick, not a shuffle), and
/// the result says so so the UI can explain it honestly.
///
/// When the preceding track has no current analysis (a new import, a remote
/// row, or Apple Music), there is no transition to verify. The provider still
/// starts a strict/nearest analysed chain from a library seed rather than
/// returning empty, because an empty result makes the player append a random
/// shuffle — the wrong outcome for an analysed library.
public actor KeepPlayingMixContinuation: KeepPlayingMixProviding {
    /// One analysed pool for both Keep Playing and Listen's recommendations.
    public static let shared = KeepPlayingMixContinuation(store: .shared)

    private let store: LibraryStore
    private var pool: [MixCandidate] = []
    private var genreByID: [Int64: String] = [:]
    private var loadedAt: Date?
    /// The library and its analysis change slowly; reload the pool at most this often.
    static let refreshInterval: TimeInterval = 600

    public init(store: LibraryStore) {
        self.store = store
    }

    public func mixContinuation(
        after trackID: Int64, excluding: Set<Int64>, limit: Int
    ) async -> KeepPlayingMixResult {
        guard limit > 0 else { return .empty }
        await refreshIfNeeded()
        // The player's exclusion set contains every queued track — including
        // the anchor this continuation must follow. Keep that one candidate
        // in the pool so the planner's `lockedFirst` actually holds; dropping
        // it made the chain start from an arbitrary analysed track.
        let anchoredPool = pool.filter {
            $0.trackID == trackID || !excluding.contains($0.trackID)
        }
        guard !anchoredPool.isEmpty else { return .empty }
        let seed = UInt64(Date().timeIntervalSince1970 * 1_000)

        if let anchor = pool.first(where: { $0.trackID == trackID }) {
            return plannedResult(
                anchor: anchor, includeAnchor: false, candidates: anchoredPool,
                limit: limit, seed: seed)
        }

        // The track that will play before this extension has no current
        // BPM/key analysis (a new import, a remote row, Apple Music). There
        // is no transition to verify, but a large analysed library can still
        // supply a coherent analysed chain. Start it from an analysed seed
        // instead of returning empty and letting the player append an
        // arbitrary shuffle. The first pick is the seed; every pick after it
        // follows the strict mixing rules.
        let seedCandidate = anchoredPool[Int(seed % UInt64(anchoredPool.count))]
        return plannedResult(
            anchor: seedCandidate, includeAnchor: true, candidates: anchoredPool,
            limit: limit, seed: seed)
    }

    /// Listen's "Recommended for you": one musical pick per analysed top
    /// song, using the same strict/nearest BPM-key-energy planner as Keep
    /// Playing. Unanalysed anchors are skipped rather than replaced by a
    /// random analysed seed — a recommendation must be explainable by the
    /// song the listener actually played. Every id in `excluding` (the
    /// visible top-10 list, the durable never-recommend blocklist, and picks
    /// already made) is filtered out.
    public func recommendations(
        anchors: [Int64], excluding: Set<Int64>, limit: Int
    ) async -> KeepPlayingMixResult {
        guard limit > 0 else { return .empty }
        await refreshIfNeeded()
        var excluded = excluding
        var picks: [Int64] = []
        var relaxed = false
        let seedBase = UInt64(Date().timeIntervalSince1970 * 1_000)

        for (index, anchorID) in anchors.enumerated() where picks.count < limit {
            guard let anchor = pool.first(where: { $0.trackID == anchorID }) else { continue }
            let candidates = pool.filter {
                $0.trackID == anchorID || !excluded.contains($0.trackID)
            }
            guard candidates.count > 1 else { continue }
            let result = plannedResult(
                anchor: anchor, includeAnchor: false, candidates: candidates,
                limit: 1, seed: seedBase &+ UInt64(index))
            if let pick = result.trackIDs.first(where: {
                $0 != anchorID && !excluded.contains($0)
            }) {
                picks.append(pick)
                excluded.insert(pick)
                relaxed = relaxed || result.isRelaxed
            }
        }
        return KeepPlayingMixResult(trackIDs: picks, isRelaxed: relaxed)
    }

    /// Plans strict (then nearest-analysed) picks after `anchor`. When
    /// `includeAnchor` is true the anchor seeds a new chain and is part of
    /// the result, so the caller appends an analysed track even though the
    /// preceding queue track had no analysis.
    private func plannedResult(
        anchor: MixCandidate, includeAnchor: Bool, candidates: [MixCandidate],
        limit: Int, seed: UInt64
    ) -> KeepPlayingMixResult {
        let averageLength = max(
            120,
            candidates.reduce(0) { $0 + max(0, $1.duration) }
                / Double(max(1, candidates.count)))
        func chain(_ pool: [MixCandidate]) -> [Int64] {
            let plan = MixPlanner.plan(
                MixRequest(
                    candidates: pool, shape: .steady,
                    targetDuration: averageLength * Double(limit + 1),
                    lockedFirst: anchor.trackID, seed: seed, compatibility: .standard))
            let ids = plan.steps.map(\.trackID)
            let continuation = Array(ids.dropFirst())
            return Array(continuation.prefix(includeAnchor ? max(0, limit - 1) : limit))
        }
        var strict: [Int64] = []
        if let genre = genreByID[anchor.trackID], !genre.isEmpty {
            let sameGenre = candidates.filter {
                $0.trackID == anchor.trackID || genreByID[$0.trackID] == genre
            }
            strict = chain(sameGenre)
        }
        if strict.isEmpty { strict = chain(candidates) }
        if !strict.isEmpty {
            let picks = includeAnchor ? [anchor.trackID] + strict : strict
            return KeepPlayingMixResult(trackIDs: Array(picks.prefix(limit)), isRelaxed: false)
        }
        let relaxed = relaxedPicks(
            candidates, anchor: anchor, limit: includeAnchor ? max(0, limit - 1) : limit)
        if !relaxed.isEmpty {
            let picks = includeAnchor ? [anchor.trackID] + relaxed : relaxed
            return KeepPlayingMixResult(trackIDs: Array(picks.prefix(limit)), isRelaxed: true)
        }
        // A seed with no analysed partner is still one honest analysed pick;
        // empty here would send the player back to the shuffle fallback.
        if includeAnchor {
            return KeepPlayingMixResult(trackIDs: [anchor.trackID], isRelaxed: true)
        }
        return .empty
    }

    /// No strict pair exists. Rank every analysed candidate by how close it is
    /// to the anchor musically: BPM difference first, then Camelot relation,
    /// then energy. Missing BPM/key is still excluded (it cannot be mixed or
    /// explained), but nothing analysed is thrown away for being slightly
    /// outside ±8%.
    private func relaxedPicks(
        _ candidates: [MixCandidate], anchor: MixCandidate, limit: Int
    ) -> [Int64] {
        guard let anchorBPM = anchor.bpm, anchorBPM > 0, anchorBPM.isFinite,
            let anchorKey = anchor.camelot, !anchorKey.isEmpty
        else { return [] }
        return
            candidates
            .filter { $0.trackID != anchor.trackID }
            .compactMap { candidate -> (score: Double, id: Int64)? in
                guard let bpm = candidate.bpm, bpm > 0, bpm.isFinite,
                    let key = candidate.camelot, !key.isEmpty
                else { return nil }
                let bpmCost = abs(bpm / anchorBPM - 1) * 100
                let keyCost: Double
                if key == anchorKey {
                    keyCost = 0
                } else if MixCompatibility.keysCompatible(anchorKey, key) {
                    keyCost = 1
                } else {
                    keyCost = 6
                }
                let energyCost: Double
                if let energy = candidate.energy, let anchorEnergy = anchor.energy,
                    energy.isFinite, anchorEnergy.isFinite
                {
                    energyCost = abs(energy - anchorEnergy) / 2
                } else {
                    energyCost = 0
                }
                return (bpmCost + keyCost + energyCost, candidate.trackID)
            }
            .sorted {
                if $0.score != $1.score { return $0.score < $1.score }
                return $0.id < $1.id
            }
            .prefix(limit)
            .map(\.id)
    }

    private func refreshIfNeeded() async {
        if let loadedAt, Date().timeIntervalSince(loadedAt) < Self.refreshInterval, !pool.isEmpty { return }
        guard let tracks = try? await store.allTracks() else { return }
        let ids = tracks.compactMap(\.id)
        let info = (try? await store.djLoadTrackInfo(trackIds: ids)) ?? [:]
        let energies = (try? await store.discoveryEnergies(trackIds: ids)) ?? [:]
        var candidates: [MixCandidate] = []
        var genres: [Int64: String] = [:]
        for track in tracks {
            guard let id = track.id, let bpm = info[id]?.bpm, let key = info[id]?.camelotKey,
                MixCompatibility.isCamelot(key)
            else { continue }
            candidates.append(
                MixCandidate(
                    trackID: id, bpm: bpm, camelot: key, energy: energies[id],
                    artist: track.artistId.map { "artist:\($0)" },
                    albumID: track.albumId, duration: track.durationSec ?? 0))
            if let genre = track.genre?.trimmingCharacters(in: .whitespaces) { genres[id] = genre }
        }
        pool = candidates
        genreByID = genres
        loadedAt = Date()
    }
}
