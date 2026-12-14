import Foundation
import TonearmCore

/// Pure one-by-one chain walker for Keep Playing.
///
/// For any indexed item N the match set S is every unused Sound Index track
/// within ±8% BPM whose Camelot key is compatible with N (same key, same letter
/// ±1 on the wheel with 12 wrapping to 1, or same number with the other
/// letter). One track from S is chosen uniformly at random, becomes N + 1, and
/// is the anchor for N + 2, continuing until `limit` items are produced or no
/// candidate remains. When the predecessor is not indexed, a random indexed
/// seed that can start a strict chain is chosen as the first item; the next
/// item matches that seed.
struct KeepPlayingMixChain {
    struct Track: Equatable, Sendable {
        var id: Int64
        var bpm: Double
        var camelot: String
        var genre: String?

        init(id: Int64, bpm: Double, camelot: String, genre: String? = nil) {
            self.id = id
            self.bpm = bpm
            self.camelot = Self.normalizeCamelot(camelot)
            self.genre = genre
        }

        static func normalizeCamelot(_ raw: String) -> String {
            raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }
    }

    /// Deterministic, seedable RNG so tests can pin sequence behavior while
    /// production seeds from system entropy.
    struct SplitMix64: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    static func continuation<R: RandomNumberGenerator>(
        after anchorID: Int64,
        tracks: [Track],
        excluding: Set<Int64>,
        limit: Int,
        rng: inout R
    ) -> [Int64] {
        guard limit > 0, !tracks.isEmpty else { return [] }
        let pool = Pool(tracks: tracks)
        guard !pool.tracks.isEmpty else { return [] }
        var used = excluding
        used.insert(anchorID)

        if let anchor = pool.byID[anchorID] {
            return walk(
                anchor: anchor, includeAnchor: false, pool: pool, used: used,
                limit: limit, rng: &rng)
        }

        // The predecessor has no Sound Index row, so there is no transition to
        // verify for it. Pick a random indexed seed that can start a strict
        // chain; the first generated track is the seed and the next one must
        // match it. With a one-row request there is no second row to match, so
        // any unused indexed track is a valid seed.
        let available = pool.tracks.filter { !used.contains($0.id) }
        guard !available.isEmpty else { return [] }
        let seeds: [Track]
        if limit == 1 {
            seeds = available
        } else {
            seeds = available.filter { candidate in
                var seedUsed = used
                seedUsed.insert(candidate.id)
                return !pool.candidates(for: candidate, used: seedUsed).isEmpty
            }
        }
        guard !seeds.isEmpty else { return [] }
        let seed = seeds[Int.random(in: 0..<seeds.count, using: &rng)]
        return walk(
            anchor: seed, includeAnchor: true, pool: pool, used: used,
            limit: limit, rng: &rng)
    }

    private static func walk<R: RandomNumberGenerator>(
        anchor: Track,
        includeAnchor: Bool,
        pool: Pool,
        used initialUsed: Set<Int64>,
        limit: Int,
        rng: inout R
    ) -> [Int64] {
        var used = initialUsed
        var result: [Int64] = []
        var current = anchor
        if includeAnchor {
            result.append(anchor.id)
            used.insert(anchor.id)
        }
        while result.count < limit {
            let options = pool.candidates(for: current, used: used)
            guard !options.isEmpty else { break }
            let next = options[Int.random(in: 0..<options.count, using: &rng)]
            result.append(next.id)
            used.insert(next.id)
            current = next
        }
        return result
    }

    private struct Pool {
        let tracks: [Track]
        let byID: [Int64: Track]
        let buckets: [String: [Track]]

        init(tracks: [Track]) {
            var seen = Set<Int64>()
            var unique: [Track] = []
            unique.reserveCapacity(tracks.count)
            for track in tracks where seen.insert(track.id).inserted {
                guard track.bpm.isFinite, track.bpm > 0 else { continue }
                unique.append(track)
            }
            self.tracks = unique
            self.byID = Dictionary(unique.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.buckets = Dictionary(grouping: unique, by: \.camelot)
        }

        func candidates(for anchor: Track, used: Set<Int64>) -> [Track] {
            var result: [Track] = []
            for code in Self.compatibleKeyCodes(for: anchor.camelot) {
                for candidate in buckets[code] ?? [] {
                    guard candidate.id != anchor.id,
                          !used.contains(candidate.id),
                          MixCompatibility.standard.bpmCompatible(anchor.bpm, candidate.bpm),
                          MixCompatibility.keysCompatible(anchor.camelot, candidate.camelot)
                    else { continue }
                    result.append(candidate)
                }
            }
            return result
        }

        /// The exact Camelot compatibility set: same key, ±1 on the wheel with
        /// the same letter (12 wraps to 1), and the relative major/minor key.
        static func compatibleKeyCodes(for raw: String) -> [String] {
            let code = Track.normalizeCamelot(raw)
            guard let letter = code.last, letter == "A" || letter == "B",
                  let number = Int(code.dropLast()), (1...12).contains(number)
            else { return [code] }
            let previous = number == 1 ? 12 : number - 1
            let next = number == 12 ? 1 : number + 1
            let otherLetter: Character = letter == "A" ? "B" : "A"
            return [
                "\(number)\(letter)",
                "\(previous)\(letter)",
                "\(next)\(letter)",
                "\(number)\(otherLetter)",
            ]
        }
    }
}
