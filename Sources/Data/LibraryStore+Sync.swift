import Foundation
import GRDB

/// Cache entries, full-library snapshot reads, and the single-row
/// deletes/updates/syncID lookups watch handoff and queue restore rely on —
/// split out of `LibraryStore.swift` (pure reorganization).
extension LibraryStore {

    // MARK: - Cache entries

    public func cacheEntry(assetId: Int64) throws -> CacheEntry? {
        try dbQueue.read { db in
            try CacheEntry.filter(Column("assetId") == assetId).fetchOne(db)
        }
    }

    public func upsertCacheEntry(_ entry: CacheEntry) throws {
        try dbQueue.write { db in
            var e = entry
            if let existing = try CacheEntry.filter(Column("assetId") == entry.assetId).fetchOne(db) {
                e.id = existing.id
                try e.update(db)
            } else {
                try e.insert(db)
            }
        }
    }

    public func allCacheEntries() throws -> [CacheEntry] {
        try dbQueue.read { db in try CacheEntry.fetchAll(db) }
    }

    public func deleteCacheEntry(id: Int64) throws {
        _ = try dbQueue.write { db in try CacheEntry.deleteOne(db, key: id) }
    }

    public func clearAllCacheEntries() throws {
        _ = try dbQueue.write { db in try CacheEntry.deleteAll(db) }
    }

    // MARK: - Library snapshot

    /// All rows of each library table. Raw domain values carry their `syncID`;
    /// parent references can be resolved via the `syncID` lookups below so
    /// identity is stable when the Watch or queue restore re-links rows.
    public func allAlbums() throws -> [Album] {
        try dbQueue.read { db in
            try Album.fetchAll(db, sql: """
                SELECT album.* FROM album
                WHERE \(Self.hiddenAppleMusicAlbumPredicate)
                """)
        }
    }

    public func allTracks() throws -> [Track] {
        try dbQueue.read { db in
            try Track.fetchAll(db, sql: """
                SELECT track.* FROM track
                WHERE \(Self.visibleTrackPredicate)
                """)
        }
    }

    public func allAssets() throws -> [Asset] {
        try dbQueue.read { db in
            try Asset.fetchAll(db, sql: """
                SELECT asset.* FROM asset
                JOIN track ON track.id = asset.trackId
                WHERE \(Self.visibleTrackPredicate)
                """)
        }
    }

    public func allPlaylistItems() throws -> [PlaylistItem] {
        try dbQueue.read { db in try PlaylistItem.fetchAll(db) }
    }

    public func allFavorites() throws -> [Favorite] {
        try dbQueue.read { db in try Favorite.fetchAll(db) }
    }

    public func allPlayEvents() throws -> [PlayEvent] {
        try dbQueue.read { db in try PlayEvent.fetchAll(db) }
    }

    /// Looks up a table's `syncID` for a given local `Int64` PK (parent ref).
    public func syncID(table: String, id: Int64) throws -> String? {
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT syncID FROM \(table) WHERE id = ?",
                             arguments: [id])?["syncID"]
        }
    }

    /// Resolves a `syncID` back to a local `Int64` PK (used to re-link pulled rows).
    public func localID(table: String, syncID: String) throws -> Int64? {
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT id FROM \(table) WHERE syncID = ?",
                             arguments: [syncID])?["id"]
        }
    }

    // MARK: - Deletes

    public func deleteTrack(id: Int64) throws {
        _ = try dbQueue.write { db in
            // Snapshot the durable remote identity first so a later re-add of the same
            // provider track stays excluded from Keep Playing.
            try db.execute(sql: """
                INSERT OR IGNORE INTO recommendation_exclusion
                    (sourceKind, remoteNodeID, reason, excludedAt)
                SELECT s.kind, a.remoteNodeID, 'removedFromLibrary', ?
                FROM asset a JOIN track t ON t.id = a.trackId JOIN source s ON s.id = t.sourceId
                WHERE a.trackId = ? AND a.remoteNodeID IS NOT NULL
                """, arguments: [Date(), id])
            return try Track.deleteOne(db, key: id)
        }
    }

    // MARK: - Recommendation exclusions

    public func excludeFromRecommendations(sourceKind: SourceKind, remoteNodeID: String,
                                           reason: String,
                                           displayTitle: String? = nil,
                                           displayArtist: String? = nil,
                                           displayAlbum: String? = nil,
                                           sourceTitle: String? = nil,
                                           artworkURL: String? = nil) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO recommendation_exclusion
                    (sourceKind, remoteNodeID, reason, excludedAt, displayTitle,
                     displayArtist, displayAlbum, sourceTitle, artworkURL)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(sourceKind, remoteNodeID) DO UPDATE SET
                    reason = excluded.reason,
                    excludedAt = excluded.excludedAt,
                    displayTitle = COALESCE(excluded.displayTitle,
                                            recommendation_exclusion.displayTitle),
                    displayArtist = COALESCE(excluded.displayArtist,
                                             recommendation_exclusion.displayArtist),
                    displayAlbum = COALESCE(excluded.displayAlbum,
                                            recommendation_exclusion.displayAlbum),
                    sourceTitle = COALESCE(excluded.sourceTitle,
                                           recommendation_exclusion.sourceTitle),
                    artworkURL = COALESCE(excluded.artworkURL,
                                          recommendation_exclusion.artworkURL)
                """, arguments: [sourceKind.rawValue, remoteNodeID, reason, Date(),
                                 displayTitle, displayArtist, displayAlbum,
                                 sourceTitle, artworkURL])
        }
    }

    public func recommendationExclusions() throws -> [RecommendationExclusion] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT sourceKind, remoteNodeID, reason, excludedAt, displayTitle,
                       displayArtist, displayAlbum, sourceTitle, artworkURL
                FROM recommendation_exclusion
                ORDER BY excludedAt DESC
                """).compactMap { row in
                guard let rawKind: String = row["sourceKind"],
                      let kind = SourceKind(rawValue: rawKind) else { return nil }
                return RecommendationExclusion(
                    sourceKind: kind,
                    remoteNodeID: row["remoteNodeID"],
                    reason: row["reason"],
                    excludedAt: row["excludedAt"],
                    displayTitle: row["displayTitle"],
                    displayArtist: row["displayArtist"],
                    displayAlbum: row["displayAlbum"],
                    sourceTitle: row["sourceTitle"],
                    artworkURL: row["artworkURL"])
            }
        }
    }

    public func removeRecommendationExclusion(sourceKind: SourceKind,
                                              remoteNodeID: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                DELETE FROM recommendation_exclusion
                WHERE sourceKind = ? AND remoteNodeID = ?
                """, arguments: [sourceKind.rawValue, remoteNodeID])
        }
    }

    public func clearRecommendationExclusions() throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM recommendation_exclusion")
        }
    }

    public func isExcludedFromRecommendations(sourceKind: SourceKind, remoteNodeID: String) throws -> Bool {
        try dbQueue.read { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS(SELECT 1 FROM recommendation_exclusion
                              WHERE sourceKind = ? AND remoteNodeID = ?)
                """, arguments: [sourceKind.rawValue, remoteNodeID]) ?? false
        }
    }

    public func excludedRemoteNodeIDs(sourceKind: SourceKind) throws -> Set<String> {
        try dbQueue.read { db in
            Set(try String.fetchAll(db, sql: """
                SELECT remoteNodeID FROM recommendation_exclusion WHERE sourceKind = ?
                """, arguments: [sourceKind.rawValue]))
        }
    }

    /// Which of these provider-native IDs are already persisted in this
    /// library for the given source kind. Used to decorate Find rows with an
    /// "Already in library" subtitle without loading every track row.
    public func remoteNodeIDsInLibrary(sourceKind: SourceKind,
                                       nodeIDs: [String]) throws -> Set<String> {
        let ids = Array(Set(nodeIDs.filter { !$0.isEmpty }))
        guard !ids.isEmpty else { return [] }
        return try dbQueue.read { db in
            var result: Set<String> = []
            for start in stride(from: 0, to: ids.count, by: 400) {
                let chunk = Array(ids[start..<min(start + 400, ids.count)])
                let placeholders = chunk.map { _ in "?" }.joined(separator: ",")
                let found = try String.fetchAll(db, sql: """
                    SELECT DISTINCT a.remoteNodeID
                    FROM asset a
                    JOIN track t ON t.id = a.trackId
                    JOIN source s ON s.id = t.sourceId
                    WHERE s.kind = ? AND s.removedAt IS NULL AND a.remoteNodeID IN (\(placeholders))
                    """, arguments: StatementArguments([sourceKind.rawValue] + chunk))
                result.formUnion(found)
            }
            return result
        }
    }

    /// Current local track ids whose (source kind, remoteNodeID) identity is excluded —
    /// resolves the durable identity to the *current* (possibly re-added) trackIds.
    public func excludedTrackIDs() throws -> Set<Int64> {
        try dbQueue.read { db in
            Set(try Int64.fetchAll(db, sql: """
                SELECT a.trackId FROM asset a
                JOIN track t ON t.id = a.trackId JOIN source s ON s.id = t.sourceId
                JOIN recommendation_exclusion e
                  ON e.sourceKind = s.kind AND e.remoteNodeID = a.remoteNodeID
                """))
        }
    }

    public func deleteAlbum(id: Int64) throws {
        _ = try dbQueue.write { db in try Album.deleteOne(db, key: id) }
    }

    public func deleteArtist(id: Int64) throws {
        _ = try dbQueue.write { db in try Artist.deleteOne(db, key: id) }
    }

    // MARK: - Updates (single-row)

    @discardableResult
    public func updateTrack(_ track: Track) throws -> Track {
        try dbQueue.write { db in
            try track.update(db)
            return track
        }
    }

    @discardableResult
    public func updateAlbum(_ album: Album) throws -> Album {
        try dbQueue.write { db in
            try album.update(db)
            return album
        }
    }

    // MARK: - SyncID lookup

    public func trackBySyncID(_ syncID: String) throws -> Track? {
        try dbQueue.read { db in
            try Track.filter(Column("syncID") == syncID).fetchOne(db)
        }
    }

    public func albumByTitle(_ title: String, sourceId: Int64) throws -> Album? {
        try dbQueue.read { db in
            try Album.filter(Column("title") == title && Column("sourceId") == sourceId).fetchOne(db)
        }
    }
}
