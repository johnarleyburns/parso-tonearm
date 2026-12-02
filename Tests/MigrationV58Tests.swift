import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// v58: Google Drive moved to drive.file + Google Picker. Normalize the
/// short-lived Picker prototype kind and mark all pre-Picker Google Drive rows
/// as legacy; the app's launch cleanup then deletes them with foreign keys on
/// so the source cascade is real.
@Suite struct MigrationV58Tests {
    private func makeQueue() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Schema.migrator(upTo: "v57").migrate(queue)
        return queue
    }

    @Test func testV58NormalizesLegacyGoogleDriveKinds() throws {
        let queue = try makeQueue()
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrive', 'Old Google Drive', ?, 0, 0)
                    """, arguments: [Date()])
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, originalURL, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrivePicker', 'Picker prototype', 'file-1', ?, 0, 0)
                    """, arguments: [Date()])
        }

        try Schema.migrator().migrate(queue)

        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT kind, originalURL FROM source ORDER BY id")
            #expect(rows.count == 2)
            #expect(rows.allSatisfy { ($0["kind"] as String) == "googleDrive" })
            #expect(rows.allSatisfy { ($0["originalURL"] as String?) == nil })
        }
    }

    @Test func testLaunchCleanupDeletesOnlyLegacyGoogleDriveWithCascade() async throws {
        let store = try LibraryStore(inMemory: true)
        try await store.dbQueue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrive', 'Legacy Drive', ?, 0, 0)
                    """, arguments: [Date()])
            let legacySourceID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO track (sourceId, title, sortKey) VALUES (?, 'Legacy', 'legacy')",
                arguments: [legacySourceID])
            let legacyTrackID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO asset (trackId, kind, remoteURL) VALUES (?, 'remote', 'https://example.com/legacy')",
                arguments: [legacyTrackID])
            try db.execute(sql: "INSERT INTO playlist (title, kind) VALUES ('Mix', 'manual')")
            let playlistID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO playlist_item (playlistId, position, trackId) VALUES (?, 0, ?)",
                arguments: [playlistID, legacyTrackID])
            try db.execute(
                sql: "INSERT INTO custom_artwork_source (sourceId, artworkId) VALUES (?, 'legacy-art')",
                arguments: [legacySourceID])

            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, originalURL, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrive', 'New Drive', 'file-1', ?, 0, 0)
                    """, arguments: [Date()])
        }

        let deleted = try await store.purgeLegacyGoogleDriveSources()
        #expect(deleted == 1)

        try await store.dbQueue.read { db in
            let sources = try Row.fetchAll(db, sql: "SELECT title, originalURL FROM source")
            #expect(sources.count == 1)
            #expect(sources.first?["title"] as String? == "New Drive")
            let tracks = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM track")
            let assets = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM asset")
            let playlistItems = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM playlist_item")
            let sourceArtwork = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM custom_artwork_source")
            #expect(tracks == 0)
            #expect(assets == 0)
            #expect(playlistItems == 0)
            #expect(sourceArtwork == 0)
        }
    }
}
