import Foundation
import Testing

@testable import TonearmCore

@Suite struct ListeningHistorySessionTests {
    private let start = Date(timeIntervalSince1970: 100_000)

    @Test func testLongTrackCountsAfterOneSecond() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 4 * 3_600, startedAt: start)
        #expect(session.requiredSeconds == 1)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        #expect(session.update(position: 1, isPlaying: true) == 1)
        #expect(session.didRecord)
        #expect(session.update(position: 300, isPlaying: true) == nil,
                "a session must never record the same play twice")
    }

    @Test func testThreeMinuteTrackCountsAfterOneSecond() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 180, startedAt: start)
        #expect(session.requiredSeconds == 1)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        #expect(session.update(position: 1, isPlaying: true) == 1)
    }

    @Test func testShortTrackCountsAfterOneSecond() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 10, startedAt: start)
        #expect(session.requiredSeconds == 1)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        #expect(session.update(position: 1, isPlaying: true) == 1)
    }

    @Test func testSeekJumpsAreNotListening() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 300, startedAt: start)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        session.seek(to: 200)
        #expect(session.update(position: 201, isPlaying: true) == 1.5)
        #expect(session.creditedSeconds == 1.5)
    }

    @Test func testPausedAndBackwardTicksDoNotCredit() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 300, startedAt: start)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        session.pause(at: 0.5)
        #expect(session.update(position: 40, isPlaying: false) == nil)
        #expect(session.creditedSeconds == 0.5)
        #expect(session.update(position: 10, isPlaying: true) == nil)
        #expect(session.creditedSeconds == 0.5)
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
        #expect(session.requiredSeconds == 1)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        #expect(session.update(position: 1, isPlaying: true) == 1)
    }
}
