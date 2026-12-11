import Foundation
import Testing
@testable import TonearmCore

/// MusicKit has no end-of-song callback, so the app infers it from the 500 ms
/// progress poll. These tests pin the standard workaround: a song that reaches
/// its reported duration (or stops there) is the natural end, a stop that is
/// genuinely early stays a visible failure, and pauses/interruptions mid-track
/// never skip.
@Suite struct AppleMusicEndOfTrackPolicyTests {
    private func snapshot(
        status: AppleMusicEndStatus,
        time: Double,
        last: Double? = nil,
        duration: Double = 200,
        observed: Bool = true,
        reportedEnd: Bool = false,
        stopping: Bool = false
    ) -> AppleMusicEndSnapshot {
        AppleMusicEndSnapshot(
            status: status,
            time: time,
            lastKnownTime: last ?? time,
            duration: duration,
            hasObservedPlaying: observed,
            hasReportedEnd: reportedEnd,
            isStopping: stopping)
    }

    // MARK: - Still playing

    @Test func testPlayingMidTrackIsNotTheEnd() {
        let decision = AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .playing, time: 42))
        #expect(decision == .ignore)
    }

    @Test func testPlayingAtTheReportedDurationIsTheEnd() {
        let decision = AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .playing, time: 199.75))
        #expect(decision == .ended,
                "the poll must end the song even if MusicKit never changes status")
    }

    @Test func testPlayingAtTheExactDurationIsTheEnd() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .playing, time: 200)) == .ended)
    }

    @Test func testSeekingForwardAtTheEndIsTheEnd() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .seekingForward, time: 199.9)) == .ended)
    }

    @Test func testPlayingWithoutObservedPlaybackIsIgnored() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .playing, time: 200, observed: false)) == .ignore,
                "the state before MusicKit actually starts must never look like an end")
    }

    @Test func testUnknownDurationNeverEndsWhilePlaying() {
        for duration: Double in [0, -1, .nan, .infinity] {
            #expect(AppleMusicEndOfTrackPolicy.decision(
                for: snapshot(status: .playing, time: 200, duration: duration)) == .ignore,
                    "no reported duration means the end cannot be inferred while playing")
        }
    }

    // MARK: - Stopped

    @Test func testStoppedAtTheReportedDurationEnds() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 199.8)) == .ended,
                "MusicKit resets playbackTime to 0 when the queue drains")
    }

    @Test func testStoppedWithinTheToleranceEnds() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 198.5)) == .ended)
    }

    @Test func testStoppedAfterNoProgressAtAllEnds() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 0)) == .ended)
    }

    @Test func testStoppedWithoutADurationEnds() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 0, duration: 0)) == .ended)
    }

    @Test func testStoppedEarlyIsReportedNotSkipped() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 150)) == .stoppedEarly,
                "a real early stop must stay a visible failure, never a silent skip")
    }

    @Test func testStoppedBeforeAnyPlaybackWasObservedIsIgnored() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 200, observed: false)) == .ignore)
    }

    // MARK: - Paused

    @Test func testPausedMidTrackIsNotTheEnd() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .paused, time: 42)) == .ignore,
                "a user pause must never advance the queue")
    }

    @Test func testPausedAtTheReportedDurationEnds() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .paused, time: 199.9)) == .ended,
                "MusicKit can report a natural end as .paused instead of .stopped")
    }

    @Test func testPausedAfterWrappingToZeroFromTheEndEnds() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .paused, time: 0, last: 199.4)) == .ended)
    }

    @Test func testPausedAtZeroWithoutHavingReachedTheEndIsIgnored() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .paused, time: 0, last: 12)) == .ignore)
    }

    // MARK: - Interruptions and latches

    @Test func testInterruptionNeverEndsTheSong() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .interrupted, time: 199.9)) == .ignore,
                "phone calls and Siri interruptions resume where they left off")
    }

    @Test func testOneEndDecisionIsLatched() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .playing, time: 200, reportedEnd: true)) == .ignore)
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 200, reportedEnd: true)) == .ignore)
    }

    @Test func testAppInitiatedStopIsIgnored() {
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .stopped, time: 0, last: 200, stopping: true)) == .ignore)
        #expect(AppleMusicEndOfTrackPolicy.decision(
            for: snapshot(status: .playing, time: 200, stopping: true)) == .ignore)
    }

    @Test func testNonFiniteTimesAreIgnored() {
        for time in [Double.nan, .infinity, -.infinity] {
            #expect(AppleMusicEndOfTrackPolicy.decision(
                for: snapshot(status: .playing, time: time, last: time)) == .ignore)
            #expect(AppleMusicEndOfTrackPolicy.decision(
                for: snapshot(status: .stopped, time: time, last: time)) == .ended,
                    "an unusable position is treated as a completed song once playback was observed")
        }
    }
}
