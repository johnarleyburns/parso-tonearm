import Foundation
import GRDB

/// One play-history row recovered from a SQLite free-page scan or a previous
/// backup. `playedAt` is kept as the exact stored text so importing it cannot
/// shift the timestamp through a date/time-zone round trip.
public struct RecoveredPlayHistoryRow: Codable, Equatable, Sendable {
    public var id: Int64?
    public var trackId: Int64
    public var playedAt: String
    public var syncID: String?
    public var listenedSeconds: Double

    public init(id: Int64? = nil, trackId: Int64, playedAt: String,
                syncID: String? = nil, listenedSeconds: Double = 0) {
        self.id = id
        self.trackId = trackId
        self.playedAt = playedAt
        self.syncID = syncID
        self.listenedSeconds = listenedSeconds
    }
}

public struct RecoveredPlayHistoryReport: Equatable, Sendable {
    public var inserted = 0
    public var alreadyPresent = 0
    public var missingTracks = 0
    public var invalidRows = 0

    public init() {}
}

extension LibraryStore {
    /// Merge recovered plays into the live database. This only inserts rows
    /// that are not already present; it never deletes or updates existing
    /// history, favorites, playlists, or library rows.
    @discardableResult
    public func importRecoveredPlayHistory(
        _ rows: [RecoveredPlayHistoryRow]
    ) throws -> RecoveredPlayHistoryReport {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        return try dbQueue.write { db in
            var report = RecoveredPlayHistoryReport()
            for row in rows {
                guard row.trackId > 0,
                      formatter.date(from: row.playedAt) != nil else {
                    report.invalidRows += 1
                    continue
                }
                guard try Track.fetchOne(db, key: row.trackId) != nil else {
                    report.missingTracks += 1
                    continue
                }
                if let id = row.id,
                   try PlayEvent.fetchOne(db, key: id) != nil {
                    report.alreadyPresent += 1
                    continue
                }
                if let syncID = row.syncID, !syncID.isEmpty,
                   try PlayEvent.filter(Column("syncID") == syncID).fetchCount(db) > 0 {
                    report.alreadyPresent += 1
                    continue
                }
                let duplicate = try PlayEvent
                    .filter(Column("trackId") == row.trackId
                        && Column("playedAt") == row.playedAt)
                    .fetchCount(db) > 0
                if duplicate {
                    report.alreadyPresent += 1
                    continue
                }
                try db.execute(sql: """
                    INSERT OR IGNORE INTO play_history
                        (id, trackId, playedAt, syncID, listenedSeconds)
                    VALUES (?, ?, ?, ?, ?)
                    """, arguments: [
                        row.id, row.trackId, row.playedAt, row.syncID,
                        max(0, row.listenedSeconds.isFinite ? row.listenedSeconds : 0),
                    ])
                if db.changesCount > 0 {
                    report.inserted += 1
                } else {
                    report.alreadyPresent += 1
                }
            }
            return report
        }
    }
}
