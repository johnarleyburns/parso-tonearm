import Foundation

/// How a queue arrived in the player when a control surface asked to act on it.
/// Used by the remote-command path so a persisted snapshot saved while paused
/// can be restored without a lock-screen/Bluetooth play command starting audio
/// the user did not explicitly request in this process.
public enum QueueRestoreOutcome: Equatable, Sendable {
    /// The process already had a live queue; nothing was restored.
    case alreadyLoaded
    /// The queue was rebuilt from the persisted snapshot. `wasPlaying` is the
    /// snapshot's own playback intent at the moment it was saved.
    case restored(wasPlaying: Bool)
    /// There was no persisted queue to restore.
    case unavailable
}

/// The one-engine autostart gate for remote transport commands.
///
/// A remote play command is an explicit user action, but it can arrive from a
/// Bluetooth accessory that connected while the app was idle. In that case the
/// only queue available is the previously persisted snapshot. If that snapshot
/// says the user had paused (or never started) playback, restoring it is fine,
/// but starting it is not.
public enum RemotePlayCommandPolicy {
    /// A remote play command may resume only a live queue, or a queue restored
    /// from a snapshot that itself recorded playback as running.
    public static func shouldResume(after outcome: QueueRestoreOutcome) -> Bool {
        switch outcome {
        case .alreadyLoaded:
            return true
        case .restored(let wasPlaying):
            return wasPlaying
        case .unavailable:
            return false
        }
    }
}

/// Interruption resume gate, matching `WatchAudioSessionPolicy`'s invariant:
/// an interruption ending is never itself a reason to start playback. The
/// system may say `shouldResume`, but that hint only applies when this app was
/// actually playing when the interruption began.
public enum PlaybackInterruptionPolicy {
    public static func shouldResume(
        systemShouldResume: Bool,
        wasPlayingWhenInterruptionBegan: Bool
    ) -> Bool {
        systemShouldResume && wasPlayingWhenInterruptionBegan
    }
}
