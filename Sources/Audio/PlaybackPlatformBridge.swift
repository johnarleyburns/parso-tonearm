#if !os(watchOS)
import Foundation

/// Keeps `AudioPlayer` host-compilable. All iOS-only platform I/O — AVAudioSession
/// configuration/observation, `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`,
/// artwork decoding (UIImage), and widget publishing — lives
/// behind this seam. The app injects `SystemPlaybackBridge`; `swift test` gets the
/// no-op default so the playback *logic* is exercised on the macOS host.
@MainActor
public protocol PlaybackPlatformBridge: AnyObject {
    /// The output hardware sample rate (`AVAudioSession`), used by DSP sizing.
    var sampleRate: Double { get }

    /// Configures the playback audio category. Must not activate the session:
    /// launch-time configuration alone is not a reason to become the active
    /// audio app.
    func configureSession()

    /// Activates the audio session for real, about-to-start playback.
    func activateSessionForPlayback()

    /// Wires the lock-screen / control-center remote commands to the player.
    func setupRemoteCommands(
        resume: @escaping () -> Void,
        pause: @escaping () -> Void,
        next: @escaping () -> Void,
        previous: @escaping () -> Void,
        seek: @escaping (Double) -> Void)

    /// Starts route-change / interruption observation. The bridge owns the
    /// AVAudioSession-specific reasoning and calls back when the player should act.
    func startObservers(
        routeShouldPause: @escaping () -> Void,
        interruptionPause: @escaping () -> Void,
        interruptionResume: @escaping (Bool) -> Void)

    /// Full now-playing refresh: title/artist/duration, async artwork, and the
    /// widget snapshot publish.
    func refreshNowPlaying(_ player: AudioPlayer)

    /// Elapsed-time / playback-rate refresh of the system now-playing info only.
    func refreshNowPlayingTime(_ player: AudioPlayer)

    /// Re-publishes the widget snapshot without rebuilding now-playing info
    /// (used after a seek).
    func publishSnapshot(_ player: AudioPlayer)

    /// Clears system now-playing info and publishes the empty snapshot.
    func clearNowPlaying()

    /// Hand the process-wide Now Playing / remote-command slot to another
    /// in-app playback engine (MusicKit's `ApplicationMusicPlayer`), or take
    /// it back when Tonearm's own player resumes. While active, this bridge
    /// must not publish Tonearm's now-playing metadata or answer the system's
    /// play/pause/skip commands.
    func setExternalPlaybackActive(_ active: Bool)

    /// Warms the on-disk artwork cache for a prefetched track (offline availability).
    func prefetchArtwork(for row: TrackRow)
}

/// The host-test / headless default: every platform call is a no-op, so
/// `AudioPlayer`'s queue, shuffle, repeat, and up-next logic run without any
/// iOS-only dependency.
@MainActor
public final class NoopPlaybackBridge: PlaybackPlatformBridge {
    public init() {}
    public var sampleRate: Double { 44_100 }
    public func configureSession() {}
    public func activateSessionForPlayback() {}
    public func setupRemoteCommands(
        resume: @escaping () -> Void,
        pause: @escaping () -> Void,
        next: @escaping () -> Void,
        previous: @escaping () -> Void,
        seek: @escaping (Double) -> Void) {}
    public func startObservers(
        routeShouldPause: @escaping () -> Void,
        interruptionPause: @escaping () -> Void,
        interruptionResume: @escaping (Bool) -> Void) {}
    public func refreshNowPlaying(_ player: AudioPlayer) {}
    public func refreshNowPlayingTime(_ player: AudioPlayer) {}
    public func publishSnapshot(_ player: AudioPlayer) {}
    public func clearNowPlaying() {}
    public func setExternalPlaybackActive(_ active: Bool) {}
    public func prefetchArtwork(for row: TrackRow) {}
}
#endif
