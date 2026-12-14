import Foundation
import TonearmCore

/// Keep Playing as an endless one-by-one Sound Index chain.
///
/// For the last queued item N, if N is in the Sound Index, the match set S is
/// every unused analysed track within ±8% BPM with a compatible Camelot key
/// (same key, same letter ±1 on the wheel with 12 wrapping to 1, or same
/// number with the other letter). One track from S is chosen uniformly at
/// random and appended as N + 1; that chosen track is then the anchor for
/// N + 2, continuing one by one until the requested queue length is reached or
/// S is empty. A 2A track may only continue to 1A, 3A, 2B or 2A; exact BPM
/// never overrides an incompatible key and no "nearest" analysed track is
/// substituted when no strict match exists.
///
/// When the preceding track has no current analysis (a new import, a remote
/// row, or Apple Music), there is no transition to verify for it: a random
/// indexed seed that can start a strict chain is appended first and the next
/// item strictly matches that seed. If no strict continuation exists the
/// result is empty and the player's visible shuffle fallback runs (label:
/// "Shuffled · no match").
public actor KeepPlayingMixContinuation: KeepPlayingMixProviding {
    /// One analysed pool for both Keep Playing and Listen's recommendations.
    public static let shared = KeepPlayingMixContinuation(store: .shared)

    private let store: LibraryStore
    private var pool: [MixCandidate] = []
    private var genreByID: [Int64: String] = [:]
    private var loadedAt: Date?
    private var rng: KeepPlayingMixChain.SplitMix64
    /// The library and its analysis change slowly; reload the pool at most this often.
    static let refreshInterval: TimeInterval = 600

    public init(store: LibraryStore) {
        self.store = store
        self.rng = KeepPlayingMixChain.SplitMix64(
            seed: UInt64.random(in: UInt64.min...UInt64.max))
    }

    /// Deterministic RNG seam for tests that pin a chain sequence.
    init(store: LibraryStore, seed: UInt64) {
        self.store = store
        self.rng = KeepPlayingMixChain.SplitMix64(seed: seed)
    }

    public func mixContinuation(
        after trackID: Int64, excluding: Set<Int64>, limit: Int
    ) async -> KeepPlayingMixResult {
        guard limit > 0 else { return .empty }
        await refreshIfNeeded()
        let chainTracks = pool.compactMap { candidate -> KeepPlayingMixChain.Track? in
            guard let bpm = candidate.bpm, bpm.isFinite, bpm > 0,
                  let camelot = candidate.camelot
            else { return nil }
            return KeepPlayingMixChain.Track(
                id: candidate.trackID, bpm: bpm, camelot: camelot,
                genre: genreByID[candidate.trackID])
        }
        let ids = KeepPlayingMixChain.continuation(
            after: trackID, tracks: chainTracks, excluding: excluding,
            limit: limit, rng: &rng)
        guard !ids.isEmpty else { return .empty }
        return KeepPlayingMixResult(trackIDs: ids, isRelaxed: false)
    }

    /// Listen's "Recommended for you": one musical pick per analysed top
    /// song, using the same strict BPM-key-energy planner as Keep Playing.
    /// Unanalysed anchors are skipped rather than replaced by a random
    /// analysed seed — a recommendation must be explainable by the song the
    /// listener actually played. Every id in `excluding` (the visible top-10
    /// list, the durable never-recommend blocklist, and picks already made) is
    /// filtered out.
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

    /// Plans strict picks after `anchor`. When `includeAnchor` is true the
    /// anchor seeds a new chain and is part of the result, so the caller
    /// appends an analysed track even though the preceding queue track had no
    /// analysis. An empty result means no strict pair exists; the caller then
    /// uses its visible shuffle fallback rather than mislabelling a single
    /// incompatible track as a mix match.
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
        guard !strict.isEmpty else { return .empty }
        let picks = includeAnchor ? [anchor.trackID] + strict : strict
        return KeepPlayingMixResult(trackIDs: Array(picks.prefix(limit)), isRelaxed: false)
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
            guard let id = track.id, let bpm = info[id]?.bpm, bpm.isFinite, bpm > 0,
                  let key = info[id]?.camelotKey
            else { continue }
            let normalizedKey = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard MixCompatibility.isCamelot(normalizedKey) else { continue }
            candidates.append(
                MixCandidate(
                    trackID: id, bpm: bpm, camelot: normalizedKey, energy: energies[id],
                    artist: track.artistId.map { "artist:\($0)" },
                    albumID: track.albumId, duration: track.durationSec ?? 0))
            if let genre = track.genre?.trimmingCharacters(in: .whitespaces) { genres[id] = genre }
        }
        pool = candidates
        genreByID = genres
        loadedAt = Date()
    }
}
