import AVFoundation
import Foundation
import Testing
@testable import TonearmCore

@Suite struct PlaybackAutostartPolicyTests {
    @Test func testRemotePlayOnlyResumesLiveOrPreviouslyPlayingSnapshot() {
        #expect(RemotePlayCommandPolicy.shouldResume(after: .alreadyLoaded))
        #expect(RemotePlayCommandPolicy.shouldResume(after: .restored(wasPlaying: true)))
        #expect(!RemotePlayCommandPolicy.shouldResume(after: .restored(wasPlaying: false)))
        #expect(!RemotePlayCommandPolicy.shouldResume(after: .unavailable))
    }

    @Test func testInterruptionNeverResumesAPausedPlayer() {
        #expect(!PlaybackInterruptionPolicy.shouldResume(
            systemShouldResume: true, wasPlayingWhenInterruptionBegan: false))
        #expect(!PlaybackInterruptionPolicy.shouldResume(
            systemShouldResume: false, wasPlayingWhenInterruptionBegan: true))
        #expect(!PlaybackInterruptionPolicy.shouldResume(
            systemShouldResume: false, wasPlayingWhenInterruptionBegan: false))
        #expect(PlaybackInterruptionPolicy.shouldResume(
            systemShouldResume: true, wasPlayingWhenInterruptionBegan: true))
    }
}

extension SharedProductionSingletonTests {
    /// Drives the real `AudioPlayer` state machine against `FakePlayerEngine`
    /// so the gates are tested where they are enforced, not only as predicates.
    @MainActor
    @Suite final class PlaybackAutostartAudioPlayerTests {
        private let player = AudioPlayer.makeForTesting()

        private func row(_ i: Int) -> TrackRow {
            let source = Source(id: 1, kind: .iaItem, iaIdentifier: "x",
                                originalURL: nil, title: "Test Source",
                                addedAt: Date(), lastResolvedAt: nil,
                                followUpdates: false, licenseText: nil, memberCapHit: false)
            let album = Album(id: 1, sourceId: 1, title: "Album", artist: "Artist")
            let track = Track(id: Int64(i), albumId: 1, sourceId: 1,
                              title: "Track \(i)", trackNo: i, discNo: nil,
                              durationSec: 120, codec: "MP3", sampleRate: nil,
                              bitDepthOrBitrate: nil, sortKey: "\(i)")
            let asset = Asset(id: Int64(i), trackId: Int64(i), kind: .remote,
                              bookmark: nil, relPath: nil,
                              remoteURL: "https://example.com/track\(i).mp3",
                              altRemoteURL: nil, sizeBytes: nil, unsupportedReason: nil)
            return TrackRow(track: track, album: album, source: source, asset: asset)
        }

        private func preparedPlayer() -> AudioPlayer {
            let player = AudioPlayer.makeForTesting()
            player.prefetchDepth = 0
            player.prefetchLoaderEnabled = false
            player.keepPlayingEnabled = false
            return player
        }

        @Test func testStaleKVOPlayingDoesNotAnnounceAPlaybackStart() {
            let player = preparedPlayer()
            let before = player.playbackStartGeneration

            player.handleTimeControlChange(.playing)

            #expect(player.isPlaying)
            #expect(player.playbackStartGeneration == before,
                    "raw AVPlayer KVO must never be treated as user/engine start intent")
        }

        @Test func testExplicitPlayAnnouncesAPlaybackStart() {
            let player = preparedPlayer()
            let before = player.playbackStartGeneration

            player.play(tracks: [row(1)], startAt: 0)

            #expect(player.isPlaying)
            #expect(player.playbackStartGeneration == before + 1)
            #expect(player.restoredQueueWasPlaying == nil)
        }

        @Test func testInterruptionResumesOnlyWhenPlayingWhenItBegan() {
            let player = preparedPlayer()
            player.play(tracks: [row(1)], startAt: 0)
            #expect(player.isPlaying)

            player.handleInterruptionBegan()
            #expect(!player.isPlaying)
            #expect(player.wasPlayingWhenInterruptionBegan)

            player.handleInterruptionEnded(systemShouldResume: true)
            #expect(player.isPlaying)
            #expect(!player.wasPlayingWhenInterruptionBegan)
        }

        @Test func testInterruptionEndingDoesNotResumeAUserPausedPlayer() {
            let player = preparedPlayer()
            player.play(tracks: [row(1)], startAt: 0)
            player.pausePlayback()
            #expect(!player.isPlaying)

            player.handleInterruptionBegan()
            #expect(!player.wasPlayingWhenInterruptionBegan)

            player.handleInterruptionEnded(systemShouldResume: true)
            #expect(!player.isPlaying)
        }

        @Test func testInterruptionEndingStaysPausedWithoutSystemShouldResume() {
            let player = preparedPlayer()
            player.play(tracks: [row(1)], startAt: 0)

            player.handleInterruptionBegan()
            player.handleInterruptionEnded(systemShouldResume: false)

            #expect(!player.isPlaying)
        }

        /// Real-world ordering: bootstrap restores a paused snapshot before a
        /// Bluetooth accessory sends play. The queue is no longer empty, so
        /// the gate must consult the snapshot intent, not just queue emptiness.
        @Test func testRestoredPausedSnapshotIsNotAutoPlayedByRemotePlay() async {
            let player = preparedPlayer()
            player.queue = [row(1)]
            player.restoredQueueWasPlaying = false
            var actionRan = false

            await player.withRestoredQueue(resumingPlayback: true) { actionRan = true }
            #expect(!actionRan)

            // A snapshot that was playing when saved may resume.
            player.restoredQueueWasPlaying = true
            await player.withRestoredQueue(resumingPlayback: true) { actionRan = true }
            #expect(actionRan)

            // Once real playback starts, this is an ordinary live queue.
            player.restoredQueueWasPlaying = nil
            actionRan = false
            await player.withRestoredQueue(resumingPlayback: true) { actionRan = true }
            #expect(actionRan)
        }

        @Test func testNonPlayRemoteCommandsStillRunOnARestoredPausedSnapshot() async {
            let player = preparedPlayer()
            player.queue = [row(1)]
            player.restoredQueueWasPlaying = false
            var actionRan = false

            await player.withRestoredQueue { actionRan = true }

            #expect(actionRan)
        }

        @Test func testRemotePlayOnAnEmptyPlayerDoesNothing() async {
            let player = preparedPlayer()
            var actionRan = false

            await player.withRestoredQueue(resumingPlayback: true) { actionRan = true }

            #expect(!actionRan)
        }

        @Test func testAttachConfiguresButDoesNotActivateUntilPlayback() {
            let player = preparedPlayer()
            let bridge = SpyPlaybackBridge()
            player.attachPlatformBridge(bridge)

            #expect(bridge.configureCalls == 1)
            #expect(bridge.activateCalls == 0)

            player.play(tracks: [row(1)], startAt: 0)

            #expect(bridge.activateCalls > 0,
                    "real playback, not launch, must activate the audio session")
        }

        @Test func testRouteLossPausesAndCancelsInterruptionResumeIntent() {
            let player = preparedPlayer()
            let bridge = SpyPlaybackBridge()
            player.attachPlatformBridge(bridge)
            player.play(tracks: [row(1)], startAt: 0)
            player.wasPlayingWhenInterruptionBegan = true

            bridge.routeShouldPause?()

            #expect(!player.isPlaying)
            #expect(!player.wasPlayingWhenInterruptionBegan)

            player.handleInterruptionEnded(systemShouldResume: true)
            #expect(!player.isPlaying, "route loss must never be turned into an auto-resume")
        }
    }
}

@MainActor
private final class SpyPlaybackBridge: PlaybackPlatformBridge {
    var sampleRate: Double = 44_100
    private(set) var configureCalls = 0
    private(set) var activateCalls = 0
    private(set) var externalPlaybackActive = false
    private(set) var routeShouldPause: (() -> Void)?

    func configureSession() { configureCalls += 1 }
    func activateSessionForPlayback() { activateCalls += 1 }
    func setupRemoteCommands(
        resume: @escaping () -> Void,
        pause: @escaping () -> Void,
        next: @escaping () -> Void,
        previous: @escaping () -> Void,
        seek: @escaping (Double) -> Void) {}
    func startObservers(
        routeShouldPause: @escaping () -> Void,
        interruptionPause: @escaping () -> Void,
        interruptionResume: @escaping (Bool) -> Void) {
        self.routeShouldPause = routeShouldPause
    }
    func refreshNowPlaying(_ player: AudioPlayer) {}
    func refreshNowPlayingTime(_ player: AudioPlayer) {}
    func publishSnapshot(_ player: AudioPlayer) {}
    func clearNowPlaying() {}
    func setExternalPlaybackActive(_ active: Bool) { externalPlaybackActive = active }
    func prefetchArtwork(for row: TrackRow) {}
}
