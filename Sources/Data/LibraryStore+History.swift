import Foundation
import GRDB

/// Listening history and favorites (TF7) — split out of
/// `LibraryStore.swift` (pure reorganization).
extension LibraryStore {

    // MARK: - Listening history (TF7)

    /// Inserts the one play_history row for a playback session. Returns its
    /// row ID so the audio layer can keep crediting the same row as the track
    /// plays, instead of freezing at the first recorded second.
    @discardableResult
    public func recordPlay(
        trackId: Int64,
        listenedSeconds: TimeInterval = 0,
        playedAt: Date = Date()
    ) throws -> Int64? {
        let listened = listenedSeconds.isFinite ? max(0, listenedSeconds) : 0
        return try dbQueue.write { db in
            var event = PlayEvent(
                id: nil,
                trackId: trackId,
                playedAt: playedAt,
                listenedSeconds: listened,
                syncID: nil)
            try event.insert(db)
            return event.id
        }
    }

    /// Updates the seconds actually heard for an existing play. Uses MAX so a
    /// late/out-of-order write can never shorten an already-credited listen.
    public func updatePlay(id: Int64, listenedSeconds: TimeInterval) throws {
        let listened = listenedSeconds.isFinite ? max(0, listenedSeconds) : 0
        try dbQueue.write { db in
            try db.execute(sql: """
                UPDATE play_history
                SET listenedSeconds = MAX(listenedSeconds, ?)
                WHERE id = ?
                """, arguments: [listened, id])
        }
    }

    /// Deletes all listening history. Also zeroes `ListeningStats` (built from the same
    /// `play_history` rows via `allPlayEvents()`) — by design; the Jump Back In "Clear"
    /// confirmation copy discloses this.
    public func clearPlayHistory() throws {
        try dbQueue.write { db in
            _ = try PlayEvent.deleteAll(db)
        }
    }

    /// Temporarily hides one track from Jump Back In until it is played again. Never touches
    /// `play_history`.
    public func dismissFromJumpBackIn(trackId: Int64) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO jump_back_in_dismissal (trackId, dismissedAt) VALUES (?, ?)
                ON CONFLICT(trackId) DO UPDATE SET dismissedAt = excluded.dismissedAt
                """, arguments: [trackId, Date()])
        }
    }

    /// Distinct tracks ordered by most-recently played, capped at `limit`.
    public func recentlyPlayedRows(limit: Int = 12) throws -> [TrackRow] {
        try dbQueue.read { db in
            let sql = """
            SELECT track.* FROM track
            JOIN (SELECT trackId, MAX(playedAt) AS lastPlayed
                  FROM play_history GROUP BY trackId) h
              ON h.trackId = track.id
            LEFT JOIN jump_back_in_dismissal d ON d.trackId = track.id
            WHERE (d.dismissedAt IS NULL OR h.lastPlayed > d.dismissedAt)
              AND \(Self.visibleTrackPredicate)
            ORDER BY h.lastPlayed DESC
            LIMIT ?
            """
            let tracks = try Track.fetchAll(db, sql: sql, arguments: [limit])
            return try tracks.map { try self.hydrate($0, db: db) }
        }
    }

    // MARK: - Favorites (TF7)

    public func favoriteTrackIds() throws -> Set<Int64> {
        try dbQueue.read { db in
            let favs = try Favorite.fetchAll(db)
            return Set(favs.map { $0.trackId })
        }
    }

    public func setFavorite(trackId: Int64, _ isFavorite: Bool) throws {
        try dbQueue.write { db in
            if isFavorite {
                if try Favorite.filter(Column("trackId") == trackId).fetchCount(db) == 0 {
                    var fav = Favorite(id: nil, trackId: trackId, favoritedAt: Date())
                    try fav.insert(db)
                }
            } else {
                _ = try Favorite.filter(Column("trackId") == trackId).deleteAll(db)
            }
        }
    }

    public func favoriteRows() throws -> [TrackRow] {
        try dbQueue.read { db in
            // Most-recently-played first; favorites never played fall back to
            // recency of favoriting.
            let sql = """
            SELECT track.* FROM track
            JOIN favorite f ON f.trackId = track.id
            LEFT JOIN (SELECT trackId, MAX(playedAt) AS lastPlayed
                       FROM play_history GROUP BY trackId) h
              ON h.trackId = track.id
            WHERE \(Self.visibleTrackPredicate)
            ORDER BY COALESCE(h.lastPlayed, f.favoritedAt) DESC
            """
            let tracks = try Track.fetchAll(db, sql: sql)
            return try tracks.map { try self.hydrate($0, db: db) }
        }
    }

    /// Most-recently-added library tracks (by insertion order).
    public func recentlyAddedRows(limit: Int = 12) throws -> [TrackRow] {
        try dbQueue.read { db in
            let tracks = try Track.fetchAll(
                db,
                sql: """
                    SELECT track.* FROM track
                    WHERE \(Self.visibleTrackPredicate)
                    ORDER BY track.id DESC LIMIT ?
                    """,
                arguments: [limit])
            return try tracks.map { try self.hydrate($0, db: db) }
        }
    }

}
