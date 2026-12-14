import Foundation
import GRDB

extension LibraryStore {
    /// Batch energy values from the local discovery analysis, keyed by track.
    public func discoveryEnergies(trackIds: [Int64]) throws -> [Int64: Double] {
        let ids = Array(Set(trackIds.filter { $0 >= 0 }))
        guard !ids.isEmpty else { return [:] }
        return try dbQueue.read { db in
            var result: [Int64: Double] = [:]
            for chunk in stride(from: 0, to: ids.count, by: 500).map({ Array(ids[$0..<min($0 + 500, ids.count)]) }) {
                for row in try DiscoveryTrackAnalysis.filter(chunk.contains(Column("trackId"))).fetchAll(db) {
                    if let energy = row.energy { result[row.trackId] = energy }
                }
            }
            return result
        }
    }

    /// Genres that have mixable tracks (a tempo and a Camelot key, by the same rules as
    /// `djLoadTrackInfo`), with their counts, most first. One aggregate query: the Mix builder's
    /// genre list needs no per-track rows (field report: the list took 5–20 s while every track's
    /// metadata loaded).
    public func mixableGenreCounts() throws -> [(name: String, count: Int)] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT genre, COUNT(*) AS n FROM (
                    SELECT TRIM(t.genre) AS genre,
                           COALESCE(prep.bpmOverride, analysis.bpm, prep.bpm) AS bpm,
                           UPPER(TRIM(COALESCE(analysis.key, prep.camelotKey))) AS camelot
                    FROM track t
                    LEFT JOIN discovery_track_analysis analysis ON analysis.trackId = t.id
                    LEFT JOIN dj_track_prep prep ON prep.trackId = t.id
                    WHERE t.genre IS NOT NULL AND TRIM(t.genre) <> ''
                )
                WHERE bpm > 0 AND (camelot GLOB '[1-9][AB]' OR camelot GLOB '1[0-2][AB]')
                GROUP BY genre
                ORDER BY n DESC, genre ASC
                """)
            return rows.map { (name: $0["genre"], count: $0["n"]) }
        }
    }

    /// Returns the current, displayable musical values for the requested
    /// tracks. Discovery analysis is preferred because it is the shared
    /// library result; DJ prep supplies a user BPM override and remains a
    /// fallback for tracks prepared by the DJ surface before discovery has
    /// completed.
    ///
    /// `discovery_track_analysis` holds one current row per track, attached to
    /// whichever asset Discovery actually analysed. That is not always the
    /// track's lowest/first asset row (Sound Index may have selected a later
    /// one), so requiring `analysis.assetId == MIN(asset.id)` made an analysed
    /// track look unanalysed to Keep Playing and emptied its mix pool. Trust
    /// the current analysis row itself; the table's own primary key keeps it
    /// scoped to this track.
    public func djLoadTrackInfo(trackIds: [Int64]) throws -> [Int64: DJLoadTrackInfo] {
        let ids = Array(Set(trackIds.filter { $0 >= 0 }))
        guard !ids.isEmpty else { return [:] }
        return try dbQueue.read { db in
            var result: [Int64: DJLoadTrackInfo] = [:]
            result.reserveCapacity(ids.count)
            // Chunk the IN clause like `discoveryEnergies`: older SQLite builds
            // cap host parameters at 999, and Keep Playing asks for the whole
            // Sound Index at once. One failed giant lookup emptied the entire
            // candidate pool and sent every tail to the Shuffled fallback.
            for chunk in stride(from: 0, to: ids.count, by: 500) {
                let batch = Array(ids[chunk..<min(chunk + 500, ids.count)])
                let placeholders = batch.map { _ in "?" }.joined(separator: ",")
                let rows = try Row.fetchAll(db, sql: """
                    SELECT t.id AS trackID,
                           analysis.bpm AS analysisBPM,
                           analysis.key AS analysisKey,
                           analysis.energy AS analysisEnergy,
                           prep.bpmOverride AS bpmOverride,
                           prep.bpm AS prepBPM,
                           prep.camelotKey AS prepKey
                    FROM track t
                    LEFT JOIN discovery_track_analysis analysis
                      ON analysis.trackId = t.id
                    LEFT JOIN dj_track_prep prep
                      ON prep.trackId = t.id
                    WHERE t.id IN (\(placeholders))
                    """, arguments: StatementArguments(batch))
                for row in rows {
                    let id: Int64 = row["trackID"]
                    let analysisBPM: Double? = row["analysisBPM"]
                    let analysisKey: String? = row["analysisKey"]
                    let analysisEnergy: Double? = row["analysisEnergy"]
                    let bpmOverride: Double? = row["bpmOverride"]
                    let prepBPM: Double? = row["prepBPM"]
                    let prepKey: String? = row["prepKey"]
                    result[id] = DJLoadTrackInfo(
                        bpm: bpmOverride ?? analysisBPM ?? prepBPM,
                        camelotKey: analysisKey ?? prepKey,
                        energy: analysisEnergy)
                }
            }
            return result
        }
    }
}
