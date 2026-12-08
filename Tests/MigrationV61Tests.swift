import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// v61 repairs play_history rows written by the early listening-session bug:
/// the first eligible tick (~1 s) was stored once and never updated while the
/// track kept playing, which made an hour of listening display as "0m".
@Suite struct MigrationV61Tests {
    private func makeQueue() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Schema.migrator(upTo: "v60").migrate(queue)
        return queue
    }

    private func seedPlay(
        _ queue: DatabaseQueue,
        duration: TimeInterval?,
        listenedSeconds: Double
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
                sql: "INSERT INTO play_history (trackId, playedAt, listenedSeconds) VALUES (?, ?, ?)",
                arguments: [trackID, Date(), listenedSeconds])
            return trackID
        }
    }

    @Test func testV61RaisesFirstTickCreditsConservatively() throws {
        let queue = try makeQueue()
        let long = try seedPlay(queue, duration: 4 * 3_600, listenedSeconds: 1.0)
        let short = try seedPlay(queue, duration: 10, listenedSeconds: 1.5)
        let real = try seedPlay(queue, duration: 180, listenedSeconds: 90)

        try Schema.migrator().migrate(queue)

        try queue.read { db in
            let rows = try Row.fetchAll(
                db, sql: "SELECT trackId, listenedSeconds FROM play_history ORDER BY trackId")
            let byTrack = Dictionary(uniqueKeysWithValues: rows.map {
                ($0["trackId"] as Int64, $0["listenedSeconds"] as Double)
            })
            #expect(byTrack[long] == 30)
            #expect(byTrack[short] == 10)
            #expect(byTrack[real] == 90, "already-creditable listens must not be rewritten")
        }
    }

    @Test func testV61IsIdempotent() throws {
        let queue = try makeQueue()
        _ = try seedPlay(queue, duration: 180, listenedSeconds: 1)

        try Schema.migrator().migrate(queue)
        try Schema.migrator().migrate(queue)

        try queue.read { db in
            let value = try Double.fetchOne(db, sql: "SELECT listenedSeconds FROM play_history")
            #expect(value == 30)
        }
    }
}
