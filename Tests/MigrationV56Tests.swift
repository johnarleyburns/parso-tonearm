import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// v56: one-time AVAssetReader fallback retry for jobs the old AVAudioFile
/// path marked terminal with Core Audio's generic `wht?`/2003334207 error.
@Suite struct MigrationV56Tests {
    private func makeQueue() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Schema.migrator(upTo: "v55").migrate(queue)
        return queue
    }

    private func seedJob(
        _ queue: DatabaseQueue, errorCode: String, state: String
    ) throws -> String {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                    VALUES ('local', 'Lib', ?, 0, 0)
                    """, arguments: [Date()])
            let sourceID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO track (sourceId, title, sortKey) VALUES (?, 'T', 't')",
                arguments: [sourceID])
            let trackID = db.lastInsertedRowID
            let jobID = UUID().uuidString
            try db.execute(
                sql: """
                    INSERT INTO discovery_index_job
                        (id, trackId, selectedAssetId, assetRevision, pipelineVersion, state,
                         priority, createdAt, updatedAt, attemptCount,
                         musicalAnalysisStageState, errorCode, errorMessage)
                    VALUES (?, ?, NULL, 1, 1, ?, 0, ?, ?, 3, 'unsupported', ?, 'detail')
                    """,
                arguments: [jobID, trackID, state, Date(), Date(), errorCode])
            return jobID
        }
    }

    @Test func testV56RequeuesOnlyRetryableCoreAudioFailuresOnce() throws {
        let queue = try makeQueue()
        let retry = try seedJob(queue, errorCode: "coreAudioUnsupported", state: "unsupported")
        let keep = try seedJob(queue, errorCode: "unsupportedProvider", state: "unsupported")

        try Schema.migrator().migrate(queue)

        try queue.read { db in
            let retried = try Row.fetchOne(
                db, sql: "SELECT state, musicalAnalysisStageState, attemptCount, errorCode FROM discovery_index_job WHERE id = ?",
                arguments: [retry])
            #expect(retried?["state"] as String? == "queued")
            #expect(retried?["musicalAnalysisStageState"] as String? == "pending")
            #expect(retried?["attemptCount"] as Int? == 0)
            #expect(retried?["errorCode"] as String? == nil)

            let untouched = try Row.fetchOne(
                db, sql: "SELECT state, errorCode FROM discovery_index_job WHERE id = ?",
                arguments: [keep])
            #expect(untouched?["state"] as String? == "unsupported")
            #expect(untouched?["errorCode"] as String? == "unsupportedProvider")
        }
    }
}
