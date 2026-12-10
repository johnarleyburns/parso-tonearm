import AVFoundation
import Foundation
import MediaPlayer
import UIKit
import TonearmCore

/// The app-side implementation of `PlaybackPlatformBridge`: owns every iOS-only
/// integration `AudioPlayer` used to hold inline — the audio session,
/// `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`, artwork decoding, and
/// widget publishing. `AudioPlayer` keeps the byte-for-byte
/// playback logic; this class keeps the platform reasoning.
@MainActor
final class SystemPlaybackBridge: PlaybackPlatformBridge {
    private var routeChangeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var remoteTargets: [(command: MPRemoteCommand, token: Any)] = []
    private var resumeHandler: (() -> Void)?
    private var pauseHandler: (() -> Void)?
    private var nextHandler: (() -> Void)?
    private var previousHandler: (() -> Void)?
    private var seekHandler: ((Double) -> Void)?
    /// MusicKit's `ApplicationMusicPlayer` is the active Now Playing client
    /// while this is true. Tonearm's remote-command targets are removed, not
    /// merely disabled, so MusicKit's own targets keep working.
    private var isExternalPlaybackActive = false

    var sampleRate: Double {
        AVAudioSession.sharedInstance().sampleRate
    }

    func configureSession() {
        // Category only. Activating here would make Platterhead the active
        // audio app at launch while nothing is playing, which is exactly the
        // state in which a connecting Bluetooth accessory can send a play
        // command into an idle app. Real playback calls
        // `activateSessionForPlayback()` just before starting the engine.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    }

    func activateSessionForPlayback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }

    func setupRemoteCommands(
        resume: @escaping () -> Void,
        pause: @escaping () -> Void,
        next: @escaping () -> Void,
        previous: @escaping () -> Void,
        seek: @escaping (Double) -> Void
    ) {
        resumeHandler = resume
        pauseHandler = pause
        nextHandler = next
        previousHandler = previous
        seekHandler = seek
        registerRemoteCommands()
    }

    private func registerRemoteCommands() {
        removeRemoteTargets()
        guard !isExternalPlaybackActive else { return }
        let c = MPRemoteCommandCenter.shared()
        if let resumeHandler {
            remoteTargets.append((c.playCommand, c.playCommand.addTarget { _ in
                resumeHandler()
                return .success
            }))
        }
        if let pauseHandler {
            remoteTargets.append((c.pauseCommand, c.pauseCommand.addTarget { _ in
                pauseHandler()
                return .success
            }))
        }
        if let nextHandler {
            remoteTargets.append((c.nextTrackCommand, c.nextTrackCommand.addTarget { _ in
                nextHandler()
                return .success
            }))
        }
        if let previousHandler {
            remoteTargets.append((c.previousTrackCommand, c.previousTrackCommand.addTarget { _ in
                previousHandler()
                return .success
            }))
        }
        if let seekHandler {
            remoteTargets.append((c.changePlaybackPositionCommand,
                                  c.changePlaybackPositionCommand.addTarget { event in
                guard let e = event as? MPChangePlaybackPositionCommandEvent else {
                    return .commandFailed
                }
                seekHandler(e.positionTime)
                return .success
            }))
        }
    }

    private func removeRemoteTargets() {
        for target in remoteTargets {
            target.command.removeTarget(target.token)
        }
        remoteTargets.removeAll()
    }

    func setExternalPlaybackActive(_ active: Bool) {
        guard active != isExternalPlaybackActive else { return }
        isExternalPlaybackActive = active
        if active {
            // Only take Tonearm's remote targets out of the way. Do not clear
            // `MPNowPlayingInfoCenter` here: MusicKit publishes its own Now
            // Playing payload for the handed-off session, and this branch can
            // run after that payload exists. `AppleMusicController` clears
            // Tonearm's stale payload immediately *before* the handoff.
            removeRemoteTargets()
        } else {
            registerRemoteCommands()
        }
    }

    func startObservers(
        routeShouldPause: @escaping () -> Void,
        interruptionPause: @escaping () -> Void,
        interruptionResume: @escaping (Bool) -> Void
    ) {
        let routeCallback = CallbackBox(routeShouldPause)
        let pauseCallback = CallbackBox(interruptionPause)
        let resumeCallback = BoolCallbackBox(interruptionResume)
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main
        ) { notification in
            let notification = NotificationBox(notification)
            Task { @MainActor [weak self] in
                guard !(self?.isExternalPlaybackActive ?? false) else { return }
                guard let reasonRaw = notification.value.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
                let prevKey = AVAudioSessionRouteChangePreviousRouteKey
                let prevRoute = notification.value.userInfo?[prevKey] as? AVAudioSessionRouteDescription
                let prevHadExternal = prevRoute?.outputs.contains(where: { $0.portType != .builtInSpeaker }) == true

                switch reason {
                case .oldDeviceUnavailable:
                    if prevHadExternal { routeCallback.call() }
                case .routeConfigurationChange:
                    let currentOutputs = AVAudioSession.sharedInstance().currentRoute.outputs
                    let isBuiltInOnly = currentOutputs.allSatisfy { $0.portType == .builtInSpeaker }
                    if isBuiltInOnly && prevHadExternal { routeCallback.call() }
                default: break
                }
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { notification in
            let notification = NotificationBox(notification)
            guard let typeRaw = notification.value.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            let optionsRaw = notification.value.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                guard !(self?.isExternalPlaybackActive ?? false) else { return }
                switch type {
                case .began:
                    pauseCallback.call()
                case .ended:
                    // Pass the hint through; AudioPlayer decides against its
                    // own "was actually playing when this began" record.
                    let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                        .contains(.shouldResume)
                    resumeCallback.call(shouldResume)
                @unknown default:
                    break
                }
            }
        }
    }

    func refreshNowPlaying(_ player: AudioPlayer) {
        // MusicKit owns the Now Playing slot while external playback is
        // active. A stale AVPlayer KVO tick must never overwrite its payload.
        guard !isExternalPlaybackActive else { return }
        guard let row = player.currentTrack else {
            clearNowPlaying()
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: row.track.title,
            MPMediaItemPropertyArtist: TrackArtistDisplayPolicy.artistName(for: row)
                ?? PlaybackDisplayPolicy.providerName(for: row.source),
            MPMediaItemPropertyPlaybackDuration: player.isAmbient ? 0 : player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.isAmbient ? 0 : player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: player.isAdvancing ? 1.0 : 0.0
        ]
        info[MPMediaItemPropertyAlbumTitle] = row.album?.title
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        WidgetSnapshotPublisher.publish(player: player)

        Task { [weak self] in
            if let image = await ArtworkService.shared.artwork(forTrackRow: row) {
                // Apple Music may have taken the Now Playing slot while the
                // artwork was loading. Never splice Tonearm artwork into
                // MusicKit's payload or republish the Tonearm widget snapshot.
                guard let self, !self.isExternalPlaybackActive,
                      player.currentTrack?.id == row.id else { return }

                // MediaPlayer invokes this handler on its private access queue,
                // not on the main actor. Build it in a nonisolated helper so
                // Swift concurrency does not retain SystemPlaybackBridge's
                // @MainActor isolation in the callback.
                let art = makeMediaArtwork(image)
                var current = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                current[MPMediaItemPropertyArtwork] = art
                MPNowPlayingInfoCenter.default().nowPlayingInfo = current

                if let artworkID = row.album?.artworkId ?? row.source?.iaIdentifier {
                    // The save must complete before the re-publish so the snapshot's
                    // filename-exists check (Fix 4) sees the file on disk.
                    WidgetArtworkStore.save(image: image, for: artworkID)
                    pruneWidgetArtwork(player)
                    WidgetSnapshotPublisher.publish(player: player)
                }
            }
        }
    }

    func refreshNowPlayingTime(_ player: AudioPlayer) {
        guard !isExternalPlaybackActive else { return }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.isAdvancing ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func publishSnapshot(_ player: AudioPlayer) {
        guard !isExternalPlaybackActive else { return }
        WidgetSnapshotPublisher.publish(player: player)
    }

    func clearNowPlaying() {
        // While MusicKit owns the slot, this bridge must not erase its payload.
        // `AppleMusicController` clears Tonearm's stale payload before the
        // handoff and releases ownership before an explicit Apple Music stop
        // asks for the system slot to be cleared.
        guard !isExternalPlaybackActive else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        WidgetSnapshotPublisher.publishEmpty()
    }

    func prefetchArtwork(for row: TrackRow) {
        Task.detached(priority: .background) {
            _ = await ArtworkService.shared.artwork(forTrackRow: row)
        }
    }

    /// Bounds the App Group artwork directory: keeps only files referenced by the
    /// current snapshot (now playing + recently played).
    private func pruneWidgetArtwork(_ player: AudioPlayer) {
        let snapshot = WidgetSnapshotStore.load()
        var keep = Set<String>()
        if let id = snapshot.nowPlaying?.track.artworkID {
            keep.insert(WidgetArtworkStore.filename(for: id))
        }
        for track in snapshot.recentlyPlayed {
            if let id = track.artworkID {
                keep.insert(WidgetArtworkStore.filename(for: id))
            }
        }
        if let id = player.currentTrack.flatMap({ $0.album?.artworkId ?? $0.source?.iaIdentifier }) {
            keep.insert(WidgetArtworkStore.filename(for: id))
        }
        WidgetArtworkStore.prune(keeping: keep)
    }
}

/// `MPMediaItemArtwork` may request artwork from MediaPlayer's `accessQueue`.
/// Keep the request handler nonisolated; capturing a handler created inside the
/// @MainActor bridge makes Swift's executor check trap on iOS 18.7.
private func makeMediaArtwork(_ image: UIImage) -> MPMediaItemArtwork {
    MPMediaItemArtwork(boundsSize: image.size) { _ in image }
}

private struct CallbackBox: @unchecked Sendable {
    let value: () -> Void
    init(_ value: @escaping () -> Void) { self.value = value }
    func call() { value() }
}

private struct BoolCallbackBox: @unchecked Sendable {
    let value: (Bool) -> Void
    init(_ value: @escaping (Bool) -> Void) { self.value = value }
    func call(_ input: Bool) { value(input) }
}

private struct NotificationBox: @unchecked Sendable {
    let value: Notification
    init(_ value: Notification) { self.value = value }
}
