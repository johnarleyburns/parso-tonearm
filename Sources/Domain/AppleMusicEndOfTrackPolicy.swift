import Foundation

/// Why MusicKit needs an explicit end-of-track policy.
///
/// `ApplicationMusicPlayer` has no end-of-song notification. It only reports
/// `playbackStatus` and `playbackTime`, and the last queue entry can go
/// straight from `.playing` to `.paused` (or `.stopped` with `playbackTime`
/// already reset). Waiting for `.stopped` alone therefore strands the player in
/// dead air — either because the status lands on `.paused` and the old
/// two-second tolerance misses, or because the final progress tick was farther
/// from the reported duration than that tolerance allowed.
///
/// This is the standard MusicKit workaround: treat "still playing at the
/// reported duration", "stopped at/past the reported duration", and "paused
/// with the position wrapped to zero from the end" as the natural end. A stop
/// that genuinely happened mid-track stays a visible failure instead of a
/// silent skip.
public enum AppleMusicEndStatus: Equatable, Sendable {
    case playing
    case paused
    case interrupted
    case stopped
    case seekingForward
    case seekingBackward
    case unknown
}

public enum AppleMusicEndDecision: Equatable, Sendable {
    /// Keep observing: playback is still running, or the state is ambiguous.
    case ignore
    /// Natural end of the song: advance the unified queue exactly once.
    case ended
    /// The player stopped before the reported duration: report it, never skip.
    case stoppedEarly
}

public struct AppleMusicEndSnapshot: Equatable, Sendable {
    public var status: AppleMusicEndStatus
    /// `ApplicationMusicPlayer.playbackTime` right now.
    public var time: Double
    /// Highest position observed for this attempt (or the latest seek target).
    public var lastKnownTime: Double
    /// Reported song duration. Non-positive means unknown.
    public var duration: Double
    /// True once MusicKit has actually reported `.playing` for this attempt.
    public var hasObservedPlaying: Bool
    /// Latches the policy so one end can never advance the queue twice.
    public var hasReportedEnd: Bool
    /// True while the app itself is stopping/replacing MusicKit playback.
    public var isStopping: Bool

    public init(
        status: AppleMusicEndStatus,
        time: Double,
        lastKnownTime: Double,
        duration: Double,
        hasObservedPlaying: Bool,
        hasReportedEnd: Bool = false,
        isStopping: Bool = false
    ) {
        self.status = status
        self.time = time
        self.lastKnownTime = lastKnownTime
        self.duration = duration
        self.hasObservedPlaying = hasObservedPlaying
        self.hasReportedEnd = hasReportedEnd
        self.isStopping = isStopping
    }
}

public enum AppleMusicEndOfTrackPolicy {
    /// How close to `duration` a still-playing player must be before it is
    /// treated as finished. The progress poll runs every 500 ms, so this only
    /// trims the final fraction of a second instead of waiting for a status
    /// transition that may never arrive.
    public static let atEndEpsilon: Double = 0.5

    /// A stop/pause this close to the reported duration is the natural end.
    /// Coarse (often integer-second) `playbackTime` reports can leave a second
    /// of slack relative to the duration MusicKit reports for the song.
    public static let endTolerance: Double = 2.0

    public static func decision(for snapshot: AppleMusicEndSnapshot) -> AppleMusicEndDecision {
        guard !snapshot.hasReportedEnd, !snapshot.isStopping else { return .ignore }
        let duration = snapshot.duration.isFinite && snapshot.duration > 0 ? snapshot.duration : 0
        let time = snapshot.time.isFinite ? max(0, snapshot.time) : 0
        let last = snapshot.lastKnownTime.isFinite ? max(0, snapshot.lastKnownTime) : 0

        switch snapshot.status {
        case .playing, .seekingForward, .seekingBackward:
            // Reaching the reported duration while still marked playing is the
            // end even if MusicKit never sends a `.stopped`/`.paused` change.
            guard snapshot.hasObservedPlaying, duration > 0 else { return .ignore }
            return time >= duration - atEndEpsilon ? .ended : .ignore

        case .stopped:
            guard snapshot.hasObservedPlaying else { return .ignore }
            // Without a duration the stop is all the evidence there is; the
            // previous behavior advanced in this case and must keep doing so.
            guard duration > 0 else { return .ended }
            return last == 0 || last >= duration - endTolerance ? .ended : .stoppedEarly

        case .paused:
            guard snapshot.hasObservedPlaying, duration > 0 else { return .ignore }
            // Some MusicKit builds pause at the end and reset `playbackTime`
            // to 0; others leave it at the end. Treat both as the natural end.
            if time >= duration - atEndEpsilon { return .ended }
            if time < 0.5, last >= duration - endTolerance { return .ended }
            return .ignore

        case .interrupted, .unknown:
            // An interruption is not an end: the system expects playback to
            // resume where it left off, so never skip on a phone call/Siri.
            return .ignore
        }
    }
}
