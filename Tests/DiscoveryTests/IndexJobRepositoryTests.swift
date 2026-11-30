import GRDB
import Foundation
import Testing

@testable import TonearmCore
@testable import TonearmDiscovery

/// A thread-safe injectable test clock. `IndexJobRepository` takes a plain
/// `() -> Date` closure; tests need to mutate "now" from the main test body
/// while the closure itself is invoked from the repository's own actor
/// context, so the box needs to be Sendable across that boundary.
final class MutableTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(_ date: Date) { self.date = date }

    func advance(by interval: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        date = date.addingTimeInterval(interval)
    }

    func set(_ newDate: Date) {
        lock.lock(); defer { lock.unlock() }
        date = newDate
    }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return date
    }
}

/// C03 fixtures: leases, retry backoff, recovery-across-relaunch and
/// idempotent enqueue (IMPLEMENT_CLAP_PLAN.md §3/§11).
@Suite struct IndexJobRepositoryTests {
    private func makeQueue() throws -> DatabaseQueue {
        var config = Configuration()
        config.foreignKeysEnabled = true
        let queue = try DatabaseQueue(configuration: config)
        try Schema.migrator().migrate(queue)
        return queue
    }

    /// Insert one bare track (no source table needed for job-queue tests
    /// since discovery_index_job only FKs to track/asset).
    private func seedTrack(_ queue: DatabaseQueue) async throws -> Int64 {
        try await queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit,
                                        localIsFolder)
                    VALUES ('local', 'Music', ?, 0, 0, 1)
                    """, arguments: [Date()])
            let sourceID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO track (sourceId, title, sortKey) VALUES (?, 'Song', 'song')",
                arguments: [sourceID])
            return db.lastInsertedRowID
        }
    }

    private func seedAsset(_ queue: DatabaseQueue, trackId: Int64) async throws -> Int64 {
        try await queue.write { db in
            try db.execute(
                sql: "INSERT INTO asset (trackId, kind, relPath) VALUES (?, 'localFile', 'song.m4a')",
                arguments: [trackId])
            return db.lastInsertedRowID
        }
    }

    @Test func testEnqueueIsIdempotentUntilRestartRequested() async throws {
        let queue = try makeQueue()
        let trackID = try await seedTrack(queue)
        let assetID = try await seedAsset(queue, trackId: trackID)
        let repo = IndexJobRepository(writer: queue)

        let first = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let second = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        #expect(first.id == second.id, "same (track, pipelineVersion) must not duplicate a job")

        let restarted = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: assetID, assetRevision: 2, pipelineVersion: 1,
            restart: true)
        #expect(restarted.id == first.id, "restart reuses the same logical job")
        #expect(restarted.assetRevision == 2)
        #expect(restarted.state == .queued)
        #expect(restarted.attemptCount == 0)
    }

    @Test func testClaimAssignsLeaseAndSecondClaimSeesNothingUntilExpiry() async throws {
        let queue = try makeQueue()
        let trackID = try await seedTrack(queue)
        let clock = MutableTestClock(Date())
        let repo = IndexJobRepository(writer: queue, clock: clock.now)
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)

        guard let claim = try await repo.claimNextJob(leaseDuration: 60) else {
            Issue.record("expected a claimable job"); return
        }
        #expect(claim.job.state == .running)

        // A concurrent claim attempt before the lease expires must see nothing.
        let concurrentClaim = try await repo.claimNextJob(leaseDuration: 60)
        #expect(concurrentClaim == nil)

        // Advance the clock past lease expiry: the crashed claim becomes
        // reclaimable (plan §7: recover after expiration/process death).
        clock.advance(by: 61)
        guard let reclaim = try await repo.claimNextJob(leaseDuration: 60) else {
            Issue.record("expected the expired lease to be reclaimable"); return
        }
        #expect(reclaim.job.id == claim.job.id)
        #expect(reclaim.leaseToken != claim.leaseToken)
    }

    @Test func testStaleTokenMutationsAreDiscarded() async throws {
        let queue = try makeQueue()
        let trackID = try await seedTrack(queue)
        let repo = IndexJobRepository(writer: queue)
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let claim = try await repo.claimNextJob()!

        // Simulate a second claimant taking over (e.g. after our lease
        // conceptually expired and another worker raced us).
        try await repo.recordTransientFailure(
            jobId: claim.job.id, leaseToken: "not-the-real-token", errorCode: "x",
            errorMessage: nil)

        let job = try await repo.job(id: claim.job.id)!
        #expect(job.state == .running, "a stale lease token must not mutate the job")
        #expect(job.attemptCount == 0)
    }

    @Test func testRetryBackoffEscalatesThenFailsAfterFiveAttempts() async throws {
        let queue = try makeQueue()
        let trackID = try await seedTrack(queue)
        let clock = MutableTestClock(Date())
        let repo = IndexJobRepository(writer: queue, clock: clock.now)
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)

        var jobId = ""
        for attempt in 1...IndexJobRepository.maxTransientFailures {
            let beforeFailure = clock.now()
            let claim = try await repo.claimNextJob()!
            jobId = claim.job.id
            try await repo.recordTransientFailure(
                jobId: claim.job.id, leaseToken: claim.leaseToken, errorCode: "decode",
                errorMessage: "boom")
            let job = try await repo.job(id: claim.job.id)!
            if attempt < IndexJobRepository.maxTransientFailures {
                #expect(job.state == .retryScheduled)
                let expectedDelay = IndexJobRepository.retryBackoffSeconds[
                    min(attempt - 1, IndexJobRepository.retryBackoffSeconds.count - 1)]
                #expect(
                    abs(job.nextAttemptAt!.timeIntervalSince(beforeFailure) - expectedDelay) <= 0.001)
                // Advance clock so the next attempt is actually claimable.
                clock.set(job.nextAttemptAt!.addingTimeInterval(1))
            } else {
                #expect(job.state == .failed)
                #expect(job.nextAttemptAt == nil)
            }
        }

        // A failed job is not auto-retried even after time passes.
        clock.advance(by: 10_000)
        let noClaim = try await repo.claimNextJob()
        #expect(noClaim == nil)

        // Manual retry resets it.
        try await repo.manualRetry(jobId: jobId)
        let retried = try await repo.job(id: jobId)!
        #expect(retried.state == .queued)
        #expect(retried.attemptCount == 0)
    }

    @Test func testWaitingDoesNotConsumeRetryAttempt() async throws {
        let queue = try makeQueue()
        let trackID = try await seedTrack(queue)
        let repo = IndexJobRepository(writer: queue)
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let claim = try await repo.claimNextJob()!

        try await repo.markWaiting(
            jobId: claim.job.id, leaseToken: claim.leaseToken, reason: .waitingForPower,
            retryAfter: 30)

        let job = try await repo.job(id: claim.job.id)!
        #expect(job.state == .waitingForPower)
        #expect(job.attemptCount == 0, "waiting must not consume a retry attempt")
    }

    @Test func testRecoverStaleLeasesAtLaunchResetsRunningToQueued() async throws {
        let queue = try makeQueue()
        let trackID = try await seedTrack(queue)
        let repo = IndexJobRepository(writer: queue)
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let claim = try await repo.claimNextJob()!
        let claimedJob = try await repo.job(id: claim.job.id)!
        #expect(claimedJob.state == .running)

        // Simulate process relaunch: a fresh repository over the same DB.
        let relaunchedRepo = IndexJobRepository(writer: queue)
        let result = try await relaunchedRepo.recoverStaleLeasesAtLaunch()
        #expect(result.resetJobCount == 1)

        let recovered = try await relaunchedRepo.job(id: claim.job.id)!
        #expect(recovered.state == .queued)
        #expect(recovered.leaseToken == nil)
        #expect(recovered.leaseExpiresAt == nil)
    }

    @Test func testCoverageCounts() async throws {
        let queue = try makeQueue()
        let clock = MutableTestClock(Date())
        let repo = IndexJobRepository(writer: queue, clock: clock.now)
        var trackIDs: [Int64] = []
        for _ in 0..<4 { trackIDs.append(try await seedTrack(queue)) }

        // Distinct priorities make claim order deterministic: the highest
        // priority is always claimed first regardless of the other jobs'
        // (queued/retryScheduled) states.
        _ = try await repo.enqueueOrRestart(
            trackId: trackIDs[0], selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1,
            priority: 100)
        _ = try await repo.enqueueOrRestart(
            trackId: trackIDs[1], selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1,
            priority: 50)
        _ = try await repo.enqueueOrRestart(
            trackId: trackIDs[2], selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        _ = try await repo.enqueueOrRestart(
            trackId: trackIDs[3], selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)

        // Complete trackIDs[0]'s job (highest priority, so it is always
        // claimed first).
        let claimA = try await repo.claimNextJob()!
        let jobA = try await repo.job(trackId: trackIDs[0], pipelineVersion: 1)!
        #expect(claimA.job.id == jobA.id)
        try await repo.completeMusicalAnalysis(jobId: claimA.job.id, leaseToken: claimA.leaseToken, state: .complete)

        // Drive trackIDs[1]'s job (next-highest priority) to terminal
        // failure via full retry escalation.
        let targetJobId = try await repo.job(trackId: trackIDs[1], pipelineVersion: 1)!.id
        for _ in 0..<IndexJobRepository.maxTransientFailures {
            let claim = try await repo.claimNextJob()!
            #expect(claim.job.id == targetJobId, "priority 50 must always outrank priority 0")
            try await repo.recordTransientFailure(
                jobId: claim.job.id, leaseToken: claim.leaseToken, errorCode: "x",
                errorMessage: nil)
            if let nextAttemptAt = try await repo.job(id: targetJobId)!.nextAttemptAt {
                clock.set(nextAttemptAt.addingTimeInterval(1))
            }
        }
        let finalFailingJob = try await repo.job(id: targetJobId)!
        #expect(finalFailingJob.state == .failed)

        let coverage = try await repo.coverage(pipelineVersion: 1)
        #expect(coverage.total == 4)
        #expect(coverage.complete == 1)
        #expect(coverage.failed == 1)
        #expect(coverage.queuedOrRunning == 2)
    }

    /// Real user report: the status screen only ever said "Waiting to
    /// continue. Indexing resumes when conditions allow." — a "non-
    /// statement" with no way to tell "no reachable audio file" apart from
    /// "backed off after a real error that keeps recurring." `coverage()`
    /// must expose the actual per-state breakdown of the `waiting` bucket,
    /// plus the real error text from the most recent retry/failure, so the
    /// presentation layer has something honest to say.
    @Test func testCoverageBreaksDownWaitingReasonsAndSurfacesTheLastRealError() async throws {
        let queue = try makeQueue()
        let clock = MutableTestClock(Date())
        let repo = IndexJobRepository(writer: queue, clock: clock.now)
        var trackIDs: [Int64] = []
        for _ in 0..<3 { trackIDs.append(try await seedTrack(queue)) }

        for trackId in trackIDs {
            _ = try await repo.enqueueOrRestart(
                trackId: trackId, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        }

        // trackIDs[0]: parked waiting on its asset (no selected asset / a
        // resolve failure) — a clean, non-erroring wait.
        let claim0 = try await repo.claimNextJob()!
        try await repo.markWaiting(
            jobId: claim0.job.id, leaseToken: claim0.leaseToken, reason: .waitingForAsset,
            retryAfter: nil)

        // trackIDs[1] and trackIDs[2]: hit a real transient failure and were
        // backed off into `.retryScheduled` — the case the generic message
        // couldn't distinguish from the clean wait above.
        for trackId in [trackIDs[1], trackIDs[2]] {
            let claim = try await repo.claimNextJob()!
            #expect(claim.job.trackId == trackId)
            try await repo.recordTransientFailure(
                jobId: claim.job.id, leaseToken: claim.leaseToken, errorCode: "windowReadFailed",
                errorMessage: "Could not read audio window from the source file.")
        }

        let coverage = try await repo.coverage(pipelineVersion: 1)
        #expect(coverage.waiting == 3)
        #expect(coverage.waitingBreakdown[.waitingForAsset] == 1)
        #expect(coverage.waitingBreakdown[.retryScheduled] == 2)
        #expect(coverage.waitingBreakdown[.waitingForNetwork] == nil)
        #expect(coverage.mostRecentFailureError?.code == "windowReadFailed")
        #expect(
            coverage.mostRecentFailureError?.message ==
            "Could not read audio window from the source file.")
        #expect(coverage.mostRecentFailureError?.trackTitle == "Song",
                "the status surface must name the track that failed, not just its error")
    }

    @Test func testCoverageFailureIncludesTheTrackArtistWhenKnown() async throws {
        let queue = try makeQueue()
        let repo = IndexJobRepository(writer: queue)
        let trackID = try await seedTrack(queue)
        let artistID = try await queue.write { db -> Int64 in
            try db.execute(
                sql: "INSERT INTO artist (name, sortName) VALUES ('Real Artist', 'Real Artist')")
            let id = db.lastInsertedRowID
            try db.execute(
                sql: "UPDATE track SET artistId = ? WHERE id = ?", arguments: [id, trackID])
            return id
        }
        #expect(artistID > 0)

        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let claim = try await repo.claimNextJob()!
        try await repo.recordTransientFailure(
            jobId: claim.job.id, leaseToken: claim.leaseToken, errorCode: "windowReadFailed",
            errorMessage: "Could not read audio window from the source file.")

        let coverage = try await repo.coverage(pipelineVersion: 1)
        #expect(coverage.mostRecentFailureError?.trackTitle == "Song")
        #expect(coverage.mostRecentFailureError?.artistName == "Real Artist")
    }

    /// C07 "Retry failed" action (plan §10): every `.failed` job for the
    /// pipeline is re-queued; queued/running jobs are untouched.
    @Test func testRetryAllFailedRequeuesOnlyFailedJobs() async throws {
        let queue = try makeQueue()
        let clock = MutableTestClock(Date())
        let repo = IndexJobRepository(writer: queue, clock: clock.now)

        _ = try await seedTrack(queue)  // creates the source row the FK needs

        var jobIds: [String] = []
        for i in 0..<4 {
            let trackID = try await queue.write { db -> Int64 in
                try db.execute(
                    sql: "INSERT INTO track (sourceId, title, sortKey) VALUES "
                        + "((SELECT id FROM source LIMIT 1), 'S\(i)', 's\(i)')")
                return db.lastInsertedRowID
            }
            let job = try await repo.enqueueOrRestart(
                trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
            jobIds.append(job.id)
        }

        // Force the first two jobs terminal-failed (as five transient failures
        // would), the third terminal-unsupported, and leave the fourth queued.
        let failedIds = Array(jobIds.prefix(2))
        let unsupportedID = jobIds[2]
        try await queue.write { db in
            for id in failedIds {
                try db.execute(
                    sql: "UPDATE discovery_index_job SET state='failed', attemptCount=5, "
                        + "errorCode='x', errorMessage='boom' WHERE id=?",
                    arguments: [id])
            }
            try db.execute(
                sql: "UPDATE discovery_index_job SET state='unsupported', "
                    + "errorCode='unsupportedFormat', errorMessage='no audio track' WHERE id=?",
                arguments: [unsupportedID])
        }

        let before = try await repo.coverage(pipelineVersion: 1)
        #expect(before.failed == 3)
        #expect(before.retryableFailed == 2)
        #expect(before.queuedOrRunning == 1)

        let requeued = try await repo.retryAllFailed(pipelineVersion: 1)
        #expect(requeued == 2, "terminal unsupported files must not be retried forever")

        let after = try await repo.coverage(pipelineVersion: 1)
        #expect(after.failed == 1, "the unsupported track remains visibly failed")
        #expect(after.queuedOrRunning == 3)
        for id in failedIds {
            let job = try await repo.job(id: id)!
            #expect(job.state == .queued)
            #expect(job.attemptCount == 0)
            #expect(job.errorCode == nil)
        }
        let unsupported = try await repo.job(id: unsupportedID)!
        #expect(unsupported.state == .unsupported)
        #expect(unsupported.errorCode == "unsupportedFormat")
    }

    /// Existing installs from before this fix have `.unsupported` jobs with no
    /// persisted reason, so the status list can't explain them. Requeue only
    /// those once; a job that already carries its real reason stays terminal.
    @Test func testRequeueUnsupportedWithoutReasonIsOneTimeAndSkipsExplainedJobs() async throws {
        let queue = try makeQueue()
        let repo = IndexJobRepository(writer: queue)
        _ = try await seedTrack(queue)  // creates the source row the FK needs

        var jobIds: [String] = []
        for i in 0..<3 {
            let trackID = try await queue.write { db -> Int64 in
                try db.execute(
                    sql: "INSERT INTO track (sourceId, title, sortKey) VALUES "
                        + "((SELECT id FROM source LIMIT 1), 'U\(i)', 'u\(i)')")
                return db.lastInsertedRowID
            }
            let job = try await repo.enqueueOrRestart(
                trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
            jobIds.append(job.id)
        }

        let anonymousID = jobIds[0]
        let explainedID = jobIds[1]
        let failedID = jobIds[2]
        try await queue.write { db in
            try db.execute(
                sql: "UPDATE discovery_index_job SET state='unsupported', "
                    + "musicalAnalysisStageState='unsupported', attemptCount=3, "
                    + "errorCode=NULL, errorMessage=NULL WHERE id=?",
                arguments: [anonymousID])
            try db.execute(
                sql: "UPDATE discovery_index_job SET state='unsupported', "
                    + "musicalAnalysisStageState='unsupported', attemptCount=3, "
                    + "errorCode='unsupportedFormat', errorMessage='no audio track' WHERE id=?",
                arguments: [explainedID])
            try db.execute(
                sql: "UPDATE discovery_index_job SET state='failed', attemptCount=5, "
                    + "errorCode='decodeFailed', errorMessage='boom' WHERE id=?",
                arguments: [failedID])
        }

        let requeued = try await repo.requeueUnsupportedWithoutReason(pipelineVersion: 1)
        #expect(requeued == 1, "only the anonymous unsupported job needs a second look")

        let retried = try await repo.job(id: anonymousID)!
        #expect(retried.state == .queued)
        #expect(retried.musicalAnalysisStageState == .pending)
        #expect(retried.attemptCount == 0)
        #expect(retried.errorCode == nil)

        let explained = try await repo.job(id: explainedID)!
        #expect(explained.state == .unsupported)
        #expect(explained.errorCode == "unsupportedFormat")

        let failed = try await repo.job(id: failedID)!
        #expect(failed.state == .failed)

        // A second launch must not requeue anything again.
        let again = try await repo.requeueUnsupportedWithoutReason(pipelineVersion: 1)
        #expect(again == 0)
    }

    // MARK: - trackSummaries (real report: "let me see what's actually indexed")

    /// Insert a second track titled differently than `seedTrack`'s "Song", so bucket queries can
    /// be told apart by title.
    private func seedTrack(_ queue: DatabaseQueue, title: String) async throws -> Int64 {
        try await queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit,
                                        localIsFolder)
                    VALUES ('local', 'Music', ?, 0, 0, 1)
                    """, arguments: [Date()])
            let sourceID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO track (sourceId, title, sortKey) VALUES (?, ?, ?)",
                arguments: [sourceID, title, title.lowercased()])
            return db.lastInsertedRowID
        }
    }

    /// Each bucket gets its own fresh queue/track/job — no shared state, so there is no risk of
    /// `claimNextJob()` picking a different test's job by accident.

    @Test func testTrackSummariesReadsCompleteBucket() async throws {
        let queue = try makeQueue()
        let repo = IndexJobRepository(writer: queue)
        let trackID = try await seedTrack(queue, title: "Zebra Done")
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let claim = try await repo.claimNextJob()!
        try await repo.completeMusicalAnalysis(jobId: claim.job.id, leaseToken: claim.leaseToken, state: .complete)

        let coverage = try await repo.coverage(pipelineVersion: 1)
        let list = try await repo.trackSummaries(for: .complete, pipelineVersion: 1)
        #expect(list.count == coverage.complete)
        #expect(list.map(\.title) == ["Zebra Done"])
        let waitingWhileComplete = try await repo.trackSummaries(for: .waiting, pipelineVersion: 1)
        #expect(waitingWhileComplete.isEmpty)
    }

    @Test func testTrackSummariesReadsQueuedBucket() async throws {
        let queue = try makeQueue()
        let repo = IndexJobRepository(writer: queue)
        let trackID = try await seedTrack(queue, title: "Alpha Queued")
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)

        let coverage = try await repo.coverage(pipelineVersion: 1)
        let list = try await repo.trackSummaries(for: .queuedOrRunning, pipelineVersion: 1)
        #expect(list.count == coverage.queuedOrRunning)
        #expect(list.map(\.title) == ["Alpha Queued"])
    }

    @Test func testTrackSummariesReadsWaitingBucket() async throws {
        let queue = try makeQueue()
        let repo = IndexJobRepository(writer: queue)
        let trackID = try await seedTrack(queue, title: "Beta Waiting")
        let job = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        let claim = try await repo.claimNextJob()!
        #expect(claim.job.id == job.id)
        try await repo.markWaiting(
            jobId: job.id, leaseToken: claim.leaseToken, reason: .waitingForCooling, retryAfter: nil)

        let coverage = try await repo.coverage(pipelineVersion: 1)
        let list = try await repo.trackSummaries(for: .waiting, pipelineVersion: 1)
        #expect(list.count == coverage.waiting)
        #expect(list.map(\.title) == ["Beta Waiting"])
    }

    /// Also proves the real recorded error surfaces on the row (`detail`), not a generic label.
    @Test func testTrackSummariesReadsFailedBucketWithRealError() async throws {
        let queue = try makeQueue()
        // A real clock: `recordTransientFailure` clears the lease and schedules a real backoff
        // delay each time, so reaching the failure ceiling means re-claiming between attempts
        // (exactly what the real scheduler does) rather than reusing one lease token.
        let testClock = MutableTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let repo = IndexJobRepository(writer: queue, clock: testClock.now)
        let trackID = try await seedTrack(queue, title: "Gamma Failed")
        let job = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        for _ in 0..<IndexJobRepository.maxTransientFailures {
            let claim = try await repo.claimNextJob()!
            #expect(claim.job.id == job.id)
            try await repo.recordTransientFailure(
                jobId: job.id, leaseToken: claim.leaseToken,
                errorCode: "decodeFailed", errorMessage: "could not decode audio")
            testClock.advance(by: IndexJobRepository.retryBackoffSeconds.max()! + 1)
        }
        let settled = try await repo.job(id: job.id)
        #expect(settled?.state == .failed, "test setup must actually reach .failed")

        let coverage = try await repo.coverage(pipelineVersion: 1)
        let list = try await repo.trackSummaries(for: .failed, pipelineVersion: 1)
        #expect(list.count == coverage.failed)
        #expect(list.map(\.title) == ["Gamma Failed"])
        #expect(list.first?.detail == "could not decode audio (decodeFailed)",
                       "must surface the real recorded error and code, not a generic label")
    }

    // MARK: - Live per-track progress + ETA (real report: "what track is being indexed, the %
    // progress of the INDIVIDUAL TRACK... ETAs for completing all indexing")

    @Test func testCurrentlyRunningTrackReflectsTheOneClaimedJob() async throws {
        let queue = try makeQueue()
        let repo = IndexJobRepository(writer: queue)
        let trackID = try await seedTrack(queue, title: "Now Playing Track")
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)

        let notYetRunning = try await repo.currentlyRunningTrack(pipelineVersion: 1)
        #expect(notYetRunning == nil, "nothing is running before a job is claimed")

        let claim = try await repo.claimNextJob()!
        let fresh = try await repo.currentlyRunningTrack(pipelineVersion: 1)
        #expect(fresh?.id == trackID)
        #expect(fresh?.title == "Now Playing Track")

        try await repo.completeMusicalAnalysis(jobId: claim.job.id, leaseToken: claim.leaseToken, state: .complete)
        let afterCompletion = try await repo.currentlyRunningTrack(pipelineVersion: 1)
        #expect(afterCompletion == nil, "a completed job no longer holds a running lease")
    }

    @Test func testRecentCompletionRateMeasuresRealWallClockThroughputNotQueueWaitTime() async throws {
        let queue = try makeQueue()
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let repo = IndexJobRepository(writer: queue, clock: clock.now)

        // No completions yet -> nil, never a fabricated rate.
        let noCompletionsYet = try await repo.recentCompletionRate(pipelineVersion: 1, window: 300, now: clock.now())
        #expect(noCompletionsYet == nil)

        // A job that sat queued for a long time before running must not count that wait as
        // "processing time" -- the rate is measured from real completion timestamps, not
        // (updatedAt - createdAt).
        let trackID = try await seedTrack(queue, title: "Slow To Start")
        _ = try await repo.enqueueOrRestart(
            trackId: trackID, selectedAssetId: nil, assetRevision: nil, pipelineVersion: 1)
        clock.advance(by: 3600) // sits queued for an hour
        let claim = try await repo.claimNextJob()!
        try await repo.completeMusicalAnalysis(jobId: claim.job.id, leaseToken: claim.leaseToken, state: .complete)

        // One completion inside a 300s trailing window -> rate = 1/300.
        let rate = try await repo.recentCompletionRate(pipelineVersion: 1, window: 300, now: clock.now())
        #expect(abs(try #require(rate) - 1.0 / 300) <= 0.0001)

        // The same completion falls outside a short trailing window measured later -> nil again.
        clock.advance(by: 301)
        let outsideWindow = try await repo.recentCompletionRate(pipelineVersion: 1, window: 300, now: clock.now())
        #expect(outsideWindow == nil)
    }
}
