import Foundation
import GRDB

/// Removing a library hides it. Its songs, plays, favorites and playlist places stay in the
/// database, out of every list, and return when the same library is added again.
extension LibraryStore {
    static let removedSourceIDs = "SELECT id FROM source WHERE removedAt IS NOT NULL"

    public func removeSource(id: Int64) throws {
        try dbQueue.write { db in try Self.hideSource(id, db: db) }
    }

    private static func hideSource(_ id: Int64, db: Database) throws {
        try db.execute(sql: "UPDATE source SET removedAt = ? WHERE id = ? AND removedAt IS NULL",
                       arguments: [Date(), id])
        // Stop analyzing songs nobody can see. This is queued work, not results: finished analysis
        // stays, and the launch sweep queues the rest again if the library comes back.
        try db.execute(sql: """
            DELETE FROM discovery_index_job
            WHERE state != 'complete' AND trackId IN (SELECT id FROM track WHERE sourceId = ?)
            """, arguments: [id])
    }

    /// Undoes `insertSource` when the rest of adding a library failed. A library that came back
    /// with its songs is hidden again; only an empty new row is deleted.
    public func discardNewSource(id: Int64) throws {
        try dbQueue.write { db in
            if try Track.filter(Column("sourceId") == id).fetchCount(db) > 0 {
                try Self.hideSource(id, db: db)
            } else {
                try Source.deleteOne(db, key: id)
            }
        }
    }

    /// The removed library this one is, if the user had it before: same account, server or
    /// archive page. Local files have no such identity and come back one by one instead.
    public func restoreRemovedSource(matching candidate: Source) throws -> Source? {
        try dbQueue.write { db in try Self.restoreRemovedSource(matching: candidate, db: db) }
    }

    static func restoreRemovedSource(matching candidate: Source, db: Database) throws -> Source? {
        let removed = try Source.fetchAll(
            db, sql: "SELECT * FROM source WHERE removedAt IS NOT NULL ORDER BY removedAt DESC")
        guard var source = RemoteSourceIdentity.existingSource(
            in: removed, kind: candidate.kind, iaIdentifier: candidate.iaIdentifier,
            originalURL: candidate.originalURL), let id = source.id else { return nil }
        source.title = candidate.title
        source.lastResolvedAt = candidate.lastResolvedAt
        source.followUpdates = candidate.followUpdates
        if candidate.kind == .googleDrive {
            // This field is the list of picked files; keep the earlier picks too.
            let picked = Set(GoogleDrivePickerServerPolicy.fileIDs(from: source.originalURL))
                .union(GoogleDrivePickerServerPolicy.fileIDs(from: candidate.originalURL))
            source.originalURL = GoogleDrivePickerServerPolicy.selection(Array(picked))
        } else {
            source.originalURL = candidate.originalURL ?? source.originalURL
        }
        try source.update(db)
        try db.execute(sql: "UPDATE source SET removedAt = NULL WHERE id = ?", arguments: [id])
        return source
    }

    /// Moves a removed library's copy of this exact file into the library it is being added to, so
    /// its plays, favorite and playlist places return with it.
    public func reclaimRemovedLocalTrack(
        sizeBytes: Int64, durationSec: Double?, contentSampleHash: String?,
        sourceId: Int64, albumId: Int64?, bookmark: Data?, remoteURL: String
    ) throws -> Int64? {
        try dbQueue.write { db in
            guard let match = try Row.fetchOne(db, sql: """
                SELECT t.id AS trackId, a.id AS assetId FROM track t JOIN asset a ON a.trackId = t.id
                WHERE a.kind = 'localRef' AND a.sizeBytes = ?
                  AND (a.contentSampleHash = ? OR (a.contentSampleHash IS NULL AND ABS(t.durationSec - ?) < 0.75))
                  AND t.sourceId IN (\(Self.removedSourceIDs))
                ORDER BY t.id LIMIT 1
                """, arguments: [sizeBytes, contentSampleHash, durationSec]) else { return nil }
            let trackID: Int64 = match["trackId"]
            let assetID: Int64 = match["assetId"]
            try db.execute(sql: "UPDATE track SET sourceId = ?, albumId = ? WHERE id = ?",
                           arguments: [sourceId, albumId, trackID])
            try db.execute(sql: """
                UPDATE asset SET bookmark = COALESCE(?, bookmark), remoteURL = ?, needsReimport = 0 WHERE id = ?
                """, arguments: [bookmark, remoteURL, assetID])
            try TrackIdentityStore.rebuild(trackId: trackID, db: db)
            try self.refreshSearchIndex(trackID: trackID, db: db)
            return trackID
        }
    }

    /// The same for a cloud drive whose sign-in gave no account name. Drive file IDs are unique, so
    /// a matching ID is the same file.
    static func reclaimRemovedRemoteTrack(
        nodeID: String, sourceID: Int64, albumID: Int64?, db: Database
    ) throws -> Int64? {
        let drives: [SourceKind] = [.box, .dropbox, .googleDrive, .oneDrive, .pCloud, .yandexDisk]
        guard let kind = try Source.fetchOne(db, key: sourceID)?.kind, drives.contains(kind),
              let trackID = try Int64.fetchOne(db, sql: """
                SELECT a.trackId FROM asset a JOIN track t ON t.id = a.trackId JOIN source s ON s.id = t.sourceId
                WHERE s.removedAt IS NOT NULL AND s.kind = ? AND a.kind = 'remote' AND a.remoteNodeID = ?
                ORDER BY a.trackId LIMIT 1
                """, arguments: [kind.rawValue, nodeID]) else { return nil }
        try db.execute(sql: "UPDATE track SET sourceId = ?, albumId = ? WHERE id = ?",
                       arguments: [sourceID, albumID, trackID])
        // The old library's claim on this file; the caller claims it for the new one.
        try db.execute(sql: "DELETE FROM remote_track_identity WHERE trackId = ?", arguments: [trackID])
        try TrackIdentityStore.rebuild(trackId: trackID, db: db)
        return trackID
    }
}
