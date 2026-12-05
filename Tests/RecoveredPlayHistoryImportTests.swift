import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// Recovery import must be additive: it can only add missing play-history rows.
/// It must never delete or rewrite existing plays, favorites, or library rows.
@Suite struct RecoveredPlayHistoryImportTests {
    private func makeStore() async throws -> (LibraryStore, Int64) {
        let store = try LibraryStore(inMemory: true)
        let trackID = try await store.dbQueue.write { db -> Int64 in
            try db.execute(sql: """
                INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                VALUES ('local', 'Recovery Test', ?, 0, 0)
                """, arguments: [Date()])
            let sourceID = db.lastInsertedRowID
            try db.execute(sql: """
                INSERT INTO track (sourceId, title, sortKey)
                VALUES (?, 'Recovered Track', 'recovered')
                """, arguments: [sourceID])
            let trackID = db.lastInsertedRowID
            try db.execute(sql: """
                INSERT INTO play_history (id, trackId, playedAt, syncID, listenedSeconds)
                VALUES (10, ?, '2026-01-01 00:00:00.000', 'existing-play', 5)
                """, arguments: [trackID])
            return trackID
        }
        return (store, trackID)
    }

    @Test func testImportAddsOnlyMissingRowsAndNeverRemovesExistingHistory() async throws {
        let (store, trackID) = try await makeStore()

        let rows = [
            RecoveredPlayHistoryRow(id: 10, trackId: trackID,
                                    playedAt: "2026-01-01 00:00:00.000",
                                    syncID: "existing-play", listenedSeconds: 5),
            RecoveredPlayHistoryRow(id: 20, trackId: trackID,
                                    playedAt: "2026-02-02 12:00:00.000",
                                    listenedSeconds: 42),
            RecoveredPlayHistoryRow(id: 21, trackId: trackID,
                                    playedAt: "2026-02-02 12:00:00.000",
                                    listenedSeconds: 42),
            RecoveredPlayHistoryRow(id: 22, trackId: 999_999,
                                    playedAt: "2026-03-03 12:00:00.000"),
            RecoveredPlayHistoryRow(id: 23, trackId: trackID,
                                    playedAt: "not a date"),
        ]

        let report = try await store.importRecoveredPlayHistory(rows)

        #expect(report.inserted == 1)
        #expect(report.alreadyPresent == 2)
        #expect(report.missingTracks == 1)
        #expect(report.invalidRows == 1)

        try await store.dbQueue.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM play_history")
            let existing = try PlayEvent.fetchOne(db, key: 10)
            let imported = try PlayEvent.fetchOne(db, key: 20)
            #expect(count == 2)
            #expect(existing != nil, "the pre-existing play must survive")
            #expect(imported != nil)
        }
    }

    @Test func testImportIsIdempotent() async throws {
        let (store, trackID) = try await makeStore()
        let rows = [RecoveredPlayHistoryRow(id: 20, trackId: trackID,
                                            playedAt: "2026-02-02 12:00:00.000",
                                            listenedSeconds: 42)]
        let first = try await store.importRecoveredPlayHistory(rows)
        let second = try await store.importRecoveredPlayHistory(rows)
        #expect(first.inserted == 1)
        #expect(second.inserted == 0)
        #expect(second.alreadyPresent == 1)
        try await store.dbQueue.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM play_history")
            #expect(count == 2)
        }
    }
}
