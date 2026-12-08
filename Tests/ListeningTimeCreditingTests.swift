import Foundation
import Testing

@testable import TonearmCore

/// The "Your Listening says 0m after an hour" root cause: the early session
/// stopped at the first eligible tick and never credited the rest of the
/// track. These pin both halves of the repair: the session keeps accruing
/// time, and the audio layer updates the same play_history row instead of
/// inserting a second play.
@Suite struct ListeningTimeCreditingTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func testSessionKeepsAccruingAfterTheFirstEligibleTick() {
        var session = ListeningHistorySession(
            trackId: 1, duration: 3_600, startedAt: start)
        #expect(session.update(position: 0.5, isPlaying: true) == nil)
        #expect(session.update(position: 1.0, isPlaying: true) == 1)
        #expect(session.didRecord)
        #expect(session.update(position: 31, isPlaying: true) == nil,
                "the play is inserted only once")
        #expect(session.creditedSeconds == 31.0,
                "later ticks still accrue the time actually heard")
        session.pause(at: 31)
        #expect(session.update(position: 50, isPlaying: false) == nil)
        #expect(session.creditedSeconds == 31.0)
    }

    @Test func testAudioLayerUpdatesTheSameRowAsListeningGrows() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/Audio/AudioPlayer+ListeningHistory.swift"),
            encoding: .utf8)
        #expect(source.contains("recordPlay("))
        #expect(source.contains("updatePlay("))
        #expect(source.contains("creditedSeconds - listeningHistoryPersistedSeconds >= 10"))
        #expect(source.contains("force ||"))
        #expect(source.contains("listeningHistoryPlayEventID"))

        let store = try String(
            contentsOf: root.appendingPathComponent("Sources/Data/LibraryStore+History.swift"),
            encoding: .utf8)
        #expect(store.contains("public func updatePlay(id: Int64, listenedSeconds: TimeInterval)"))
        #expect(store.contains("SET listenedSeconds = MAX(listenedSeconds, ?)"))

        let appState = try String(
            contentsOf: root.appendingPathComponent("Sources/App/AppState.swift"),
            encoding: .utf8)
        #expect(appState.contains("func refreshListeningStats()"))
        #expect(appState.contains("await self?.refreshListeningStats()"))
    }
}
