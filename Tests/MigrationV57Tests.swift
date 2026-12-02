import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// v57: play_history learns the seconds actually heard. Legacy rows get a
/// conservative 30-second credit so a long skipped track cannot keep claiming
/// its full duration.
@Suite struct MigrationV57Tests {
    private func makeQueue() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Schema.migrator(upTo: "v56").migrate(queue)
        return queue
    }

    private func seedPlay(
        _ queue: DatabaseQueue,
        duration: TimeInterval?,
        playedAt: Date
    ) throws -> Int64 {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                    VALUES ('local', 'Lib', ?, 0, 0)
                    """, arguments: [Date()])
            let sourceID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO track (sourceId, title, sortKey, durationSec) VALUES (?, 'T', 't', ?)",
                arguments: [sourceID, duration])
            let trackID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO play_history (trackId, playedAt) VALUES (?, ?)",
                arguments: [trackID, playedAt])
            return trackID
        }
    }

    @Test func testV57BackfillsLegacyRowsConservatively() throws {
        let queue = try makeQueue()
        let now = Date()
        let long = try seedPlay(queue, duration: 4 * 3_600, playedAt: now)
        let short = try seedPlay(queue, duration: 10, playedAt: now)
        let unknown = try seedPlay(queue, duration: nil, playedAt: now)

        try Schema.migrator().migrate(queue)

        try queue.read { db in
            let rows = try Row.fetchAll(
                db, sql: "SELECT trackId, listenedSeconds FROM play_history ORDER BY trackId")
            let byTrack = Dictionary(uniqueKeysWithValues: rows.map {
                ($0["trackId"] as Int64, $0["listenedSeconds"] as Double)
            })
            #expect(byTrack[long] == 30)
            #expect(byTrack[short] == 10)
            #expect(byTrack[unknown] == 30)
        }
    }

    @Test func testV57IsIdempotent() throws {
        let queue = try makeQueue()
        _ = try seedPlay(queue, duration: 180, playedAt: Date())

        try Schema.migrator().migrate(queue)
        try Schema.migrator().migrate(queue)

        try queue.read { db in
            let value = try Double.fetchOne(db, sql: "SELECT listenedSeconds FROM play_history")
            #expect(value == 30)
        }
    }
}
