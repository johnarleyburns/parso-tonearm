import Combine
import Foundation
import Testing
@testable import TonearmCore

/// Owner report: the Now Playing overflow menu flashed at ~1 Hz and Listen /
/// My Music scrolling stuttered. Root cause: elapsed time lived on
/// `AudioPlayer` as a `@Published` property, so every view holding the player
/// as an `@EnvironmentObject` re-evaluated twice a second — including the root
/// `TabView`, the Now Playing screen, and lists that only needed queue state.
/// The clock now lives in its own object and only progress UI observes it.
@MainActor
@Suite struct PlaybackObservationAuditTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testPlaybackClockDoesNotPublishThePlayer() {
        let player = AudioPlayer.makeForTesting()
        var playerEmissions = 0
        var clockEmissions = 0
        let playerCancellable = player.objectWillChange.sink { _ in playerEmissions += 1 }
        let clockCancellable = player.playbackClock.objectWillChange.sink { _ in clockEmissions += 1 }

        player.currentTime = 12.5
        player.duration = 240

        #expect(player.playbackClock.currentTime == 12.5)
        #expect(player.playbackClock.duration == 240)
        #expect(player.currentTime == 12.5, "the player keeps its read-through API")
        #expect(player.duration == 240)
        #expect(playerEmissions == 0,
                "a playback tick must not invalidate views that observe AudioPlayer")
        #expect(clockEmissions == 2, "only the dedicated clock publishes elapsed/duration")

        playerCancellable.cancel()
        clockCancellable.cancel()
    }

    @Test func testAudioPlayerNoLongerPublishesTheClock() throws {
        let audioPlayer = try source("Sources/Audio/AudioPlayer.swift")
        #expect(!audioPlayer.contains("@Published public internal(set) var currentTime"))
        #expect(!audioPlayer.contains("@Published public internal(set) var duration"))
        #expect(audioPlayer.contains("public let playbackClock = PlaybackClock()"))

        let clock = try source("Sources/Audio/PlaybackClock.swift")
        #expect(clock.contains("@Published public internal(set) var currentTime"))
        #expect(clock.contains("@Published public internal(set) var duration"))
    }

    @Test func testNowPlayingOnlyTheProgressBarObservesTheClock() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(!nowPlaying.contains("player.currentTime"),
                "the Now Playing screen must not subscribe to elapsed-time ticks")
        #expect(!nowPlaying.contains("player.duration"))
        #expect(nowPlaying.contains("NowPlayingProgressBar("))
        #expect(nowPlaying.contains("@ObservedObject private var clock = AudioPlayer.shared.playbackClock"),
                "only the small progress subview observes the clock")
        #expect(nowPlaying.contains("NowPlayingScreenshotReadyMarker"))
    }

    @Test func testActionOnlyViewsNoLongerObserveThePlayer() throws {
        let detail = try source("Sources/Features/Listen/TrackDetailCard.swift")
        #expect(!detail.contains("@EnvironmentObject var player: AudioPlayer"))
        #expect(detail.contains("AudioPlayer.shared.playSingle("))

        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(!myMusic.contains("@EnvironmentObject var player: AudioPlayer"))
        #expect(myMusic.contains("AudioPlayer.shared.play(tracks: fresh"))

        let ambient = try source("Sources/Features/Playlists/AmbientPlaylistView.swift")
        #expect(!ambient.contains("@EnvironmentObject var player: AudioPlayer"))
        #expect(ambient.contains("AudioPlayer.shared.playAmbient("))
    }

    @Test func testWatchRefreshesOnlyPublishRealChanges() throws {
        let watch = try source("Sources/App/AppState+Watch.swift")
        #expect(watch.contains("if watchInstalledTrackIDs != watchRuntime.installedTrackIDs"))
        #expect(watch.contains("if watchJobStates != watchRuntime.jobStateByTrackID"))
        #expect(watch.contains("if watchManagement != watchRuntime.management"),
                "the 5 s watch tick must not republish AppState while idle")

        let presenter = try source("Sources/WatchSync/PhoneWatchManagementPresenter.swift")
        #expect(presenter.contains("connectedDisplayWindow"),
                "the relative connection age must stop changing after the UI stops showing it")
    }

    @Test func testPeriodicTickNoLongerRewritesNowPlayingTime() throws {
        let observers = try source("Sources/Audio/AudioPlayer+Observers.swift")
        #expect(!observers.contains("updateNowPlayingTime()"),
                "the system extrapolates elapsed time; rewriting it every 0.5 s reset its animation")

        let appleMusic = try source("Sources/Audio/AudioPlayer+AppleMusic.swift")
        let progressStart = try #require(appleMusic.range(of: "public func appleMusicPlaybackProgress"))
        let progressEnd = try #require(appleMusic.range(
            of: "public func appleMusicPlaybackStateChanged",
            range: progressStart.upperBound..<appleMusic.endIndex))
        let progressBody = appleMusic[progressStart.lowerBound..<progressEnd.lowerBound]
        #expect(!progressBody.contains("updateNowPlayingTime()"),
                "MusicKit progress must not rewrite the Now Playing payload twice a second")
    }
}
