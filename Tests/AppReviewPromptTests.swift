import Foundation
import Testing
@testable import TonearmCore

@MainActor
@Suite final class AppReviewPromptTests {
    @MainActor
    private final class SpyReviewRequester: AppReviewRequesting {
        private(set) var calls = 0
        var result = true

        func requestReview() -> Bool {
            calls += 1
            return result
        }
    }

    private func makePrompt(
        defaults: InMemoryDefaultsStore = InMemoryDefaultsStore(),
        requester: SpyReviewRequester = SpyReviewRequester()
    ) -> (AppReviewPrompt, SpyReviewRequester) {
        (AppReviewPrompt(defaults: defaults, requester: requester), requester)
    }

    @Test func testBelowThresholdDoesNotRequestReview() {
        let (prompt, spy) = makePrompt()

        #expect(!prompt.recordFinishedTrack(creditedSeconds: 120))
        #expect(!prompt.recordFinishedTrack(creditedSeconds: 90))
        #expect(!prompt.recordFinishedTrack(creditedSeconds: 80))

        #expect(spy.calls == 0)
        #expect(!prompt.hasRequestedReview)
        #expect(prompt.finishedTracks == 3)
        #expect(prompt.creditedSeconds == 290)
    }

    @Test func testThreeCompletedTracksAndFiveMinutesRequestsReviewOnce() {
        let (prompt, spy) = makePrompt()

        #expect(!prompt.recordFinishedTrack(creditedSeconds: 120))
        #expect(!prompt.recordFinishedTrack(creditedSeconds: 90))
        #expect(prompt.recordFinishedTrack(creditedSeconds: 90))

        #expect(spy.calls == 1)
        #expect(prompt.hasRequestedReview)
        #expect(prompt.finishedTracks == 3)
        #expect(prompt.creditedSeconds == 300)

        #expect(!prompt.recordFinishedTrack(creditedSeconds: 600))
        #expect(spy.calls == 1)
        #expect(prompt.finishedTracks == 3)
        #expect(prompt.creditedSeconds == 300)
    }

    @Test func testRequestDeduplicatesAcrossRelaunches() {
        let defaults = InMemoryDefaultsStore()
        let (first, firstSpy) = makePrompt(defaults: defaults)
        #expect(!first.recordFinishedTrack(creditedSeconds: 150))
        #expect(!first.recordFinishedTrack(creditedSeconds: 150))
        #expect(first.recordFinishedTrack(creditedSeconds: 150))
        #expect(firstSpy.calls == 1)

        let (relaunched, secondSpy) = makePrompt(defaults: defaults)
        #expect(relaunched.hasRequestedReview)
        #expect(!relaunched.recordFinishedTrack(creditedSeconds: 500))
        #expect(secondSpy.calls == 0)
    }

    @Test func testUnavailableWindowRetriesLater() {
        let spy = SpyReviewRequester()
        spy.result = false
        let prompt = AppReviewPrompt(defaults: InMemoryDefaultsStore(), requester: spy)

        #expect(!prompt.recordFinishedTrack(creditedSeconds: 150))
        #expect(!prompt.recordFinishedTrack(creditedSeconds: 150))
        #expect(!prompt.recordFinishedTrack(creditedSeconds: 150))
        #expect(spy.calls == 1)
        #expect(!prompt.hasRequestedReview)

        spy.result = true
        #expect(prompt.recordFinishedTrack(creditedSeconds: 10))
        #expect(spy.calls == 2)
        #expect(prompt.hasRequestedReview)
    }

    @Test func testAudioPlayerCountsOnlyTracksThatMostlyPlayedToTheEnd() {
        let player = AudioPlayer.makeForTesting()
        let spy = SpyReviewRequester()
        let defaults = InMemoryDefaultsStore()
        let prompt = AppReviewPrompt(defaults: defaults, requester: spy)
        player.appReviewPrompt = prompt

        func session(credited: Double, duration: Double = 120) -> ListeningHistorySession {
            var session = ListeningHistorySession(trackId: 1, duration: duration, startedAt: Date())
            session.update(position: credited, isPlaying: true)
            return session
        }

        // A seek-to-end or failed playback credits almost nothing and must not count.
        player.listeningHistorySession = session(credited: 20)
        player.recordFinishedTrackForReview()
        #expect(prompt.finishedTracks == 0)

        player.listeningHistorySession = session(credited: 100)
        player.recordFinishedTrackForReview()
        #expect(prompt.finishedTracks == 1)

        player.listeningHistorySession = session(credited: 100)
        player.recordFinishedTrackForReview()
        #expect(prompt.finishedTracks == 2)

        player.listeningHistorySession = session(credited: 100)
        player.recordFinishedTrackForReview()
        #expect(prompt.finishedTracks == 3)
        #expect(prompt.creditedSeconds == 300)
        #expect(spy.calls == 1)
    }
}
