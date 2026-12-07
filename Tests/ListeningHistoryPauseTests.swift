import AVFoundation
import Foundation
import Testing
@testable import TonearmCore

/// Owner report: "I listen to a new track then pause it, I'm on Jump Back In,
/// I expect it to show up, but it doesn't." The periodic observer only runs
/// every 0.5 s, and the old pause paths anchored the session without crediting
/// the audio heard since that last tick — so a pause just after crossing the
/// one-second threshold could be discarded.
@MainActor
@Suite struct ListeningHistoryPauseTests {
    @Test func testPauseCreditsThePartialTickAndCrossesTheOneSecondThreshold() async throws {
        let player = AudioPlayer.makeForTesting()
        let row = trackRow()
        player.queue = [row]
        player.isPlaying = true
        player.beginListeningHistory(for: row)

        // The periodic observer got one tick at 0.5 s, not yet enough to record.
        player.fakeEngine?.tick(CMTime(seconds: 0.5, preferredTimescale: 600))
        try await Task.sleep(for: .milliseconds(200))
        #expect((player.listeningHistorySession?.creditedSeconds ?? 0) >= 0.5)
        #expect(player.listeningHistorySession?.didRecord == false)

        // The user pauses at 1.2 s, before the next 0.5 s tick. The pause path
        // must credit the missing 0.7 s and record the play now.
        player.fakeEngine?.seek(to: CMTime(seconds: 1.2, preferredTimescale: 600))
        player.pausePlayback()

        #expect((player.listeningHistorySession?.creditedSeconds ?? 0) >= 1.0)
        #expect(player.listeningHistorySession?.didRecord == true)
    }

    @Test func testEveryPauseEntryPointFinishesHistoryBeforeFlippingPlaybackState() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }

        let player = try source("Sources/Audio/AudioPlayer.swift")
        let finish = try #require(player.range(of: "finishListeningHistoryForPause()"))
        let togglePause = try #require(player.range(
            of: "player.pause()", range: finish.upperBound..<player.endIndex))
        #expect(finish.lowerBound < togglePause.lowerBound,
                "the transport play/pause button must finish history before pausing")

        let persistence = try source("Sources/Audio/AudioPlayer+Persistence.swift")
        let pauseBody = try #require(persistence.range(of: "func pause() {"))
        let finishInPause = try #require(persistence.range(
            of: "finishListeningHistoryForPause()",
            range: pauseBody.upperBound..<persistence.endIndex))
        let actualPause = try #require(persistence.range(
            of: "player.pause()", range: finishInPause.upperBound..<persistence.endIndex))
        #expect(finishInPause.lowerBound < actualPause.lowerBound,
                "pause() must finish history before AVPlayer is paused")
    }

    private func trackRow() -> TrackRow {
        let source = Source(
            id: 1, kind: .local, iaIdentifier: nil, originalURL: nil,
            title: "Library", addedAt: Date(timeIntervalSince1970: 1),
            lastResolvedAt: nil, followUpdates: false, licenseText: nil,
            memberCapHit: false)
        let track = Track(
            id: -1, albumId: nil, sourceId: 1, title: "New Track",
            trackNo: nil, discNo: nil, durationSec: 300, codec: "MP3",
            sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "new track")
        return TrackRow(track: track, album: nil, source: source, asset: nil)
    }
}
