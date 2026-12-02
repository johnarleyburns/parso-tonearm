import Foundation
import Testing

@testable import TonearmCore

@Suite struct ListeningHistorySessionTests {
    private let start = Date(timeIntervalSince1970: 100_000)

    @Test func testLongTrackNeedsFourMinutesNotOneTick() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 4 * 3_600, startedAt: start)
        #expect(session.requiredSeconds == 240)
        #expect(session.update(position: 10, isPlaying: true) == nil)
        #expect(session.update(position: 239.9, isPlaying: true) == nil)
        #expect(session.update(position: 240, isPlaying: true) == 240)
        #expect(session.didRecord)
        #expect(session.update(position: 300, isPlaying: true) == nil,
                "a session must never record the same play twice")
    }

    @Test func testThreeMinuteTrackCountsAtHalfway() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 180, startedAt: start)
        #expect(session.requiredSeconds == 90)
        #expect(session.update(position: 30, isPlaying: true) == nil)
        #expect(session.update(position: 60, isPlaying: true) == nil)
        #expect(session.update(position: 90, isPlaying: true) == 90)
    }

    @Test func testShortTrackCountsAtHalfItsDuration() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 10, startedAt: start)
        #expect(session.requiredSeconds == 5)
        #expect(session.update(position: 2, isPlaying: true) == nil)
        #expect(session.update(position: 5, isPlaying: true) == 5)
    }

    @Test func testSeekJumpsAreNotListening() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 300, startedAt: start)
        #expect(session.update(position: 20, isPlaying: true) == nil)
        session.seek(to: 200)
        #expect(session.update(position: 201, isPlaying: true) == nil)
        #expect(session.creditedSeconds == 21)
    }

    @Test func testPausedAndBackwardTicksDoNotCredit() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 300, startedAt: start)
        #expect(session.update(position: 20, isPlaying: true) == nil)
        session.pause(at: 20)
        #expect(session.update(position: 40, isPlaying: false) == nil)
        #expect(session.creditedSeconds == 20)
        #expect(session.update(position: 10, isPlaying: true) == nil)
        #expect(session.creditedSeconds == 20)
    }

    @Test func testCreditIsClampedToTheTrackDuration() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 60, startedAt: start)
        #expect(session.update(position: 500, isPlaying: true) == 60)
        #expect(session.creditedSeconds == 60)
    }

    @Test func testUnknownDurationStillQualifies() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 0, startedAt: start)
        #expect(session.requiredSeconds == 15)
        #expect(session.update(position: 14, isPlaying: true) == nil)
        #expect(session.update(position: 15, isPlaying: true) == 15)
    }
}
