#if !os(watchOS)
import Foundation

public extension Notification.Name {
    /// Posted by the audio layer after a play is actually written to
    /// play_history. AppState observes it to update Jump Back In immediately.
    static let tonearmPlayHistoryDidChange = Notification.Name("tonearm.playHistoryDidChange")
}

extension AudioPlayer {
    /// Starts a fresh listening-history session for the track that just
    /// became current. The session credits elapsed playback and only records
    /// once the track has been heard long enough.
    func beginListeningHistory(for row: TrackRow) {
        guard let trackId = row.track.id else {
            listeningHistorySession = nil
            return
        }
        listeningHistorySession = ListeningHistorySession(
            trackId: trackId,
            duration: max(0, row.track.durationSec ?? 0),
            startedAt: Date())
    }

    func updateListeningHistory(position: TimeInterval, isPlaying: Bool) {
        guard var session = listeningHistorySession else { return }
        let credited = session.update(position: position, isPlaying: isPlaying)
        listeningHistorySession = session
        guard let credited else { return }

        let trackId = session.trackId
        let playedAt = session.startedAt
        Task {
            do {
                try await LibraryStore.shared.recordPlay(
                    trackId: trackId,
                    listenedSeconds: credited,
                    playedAt: playedAt)
                // Jump Back In reads play_history; tell AppState a row exists
                // now instead of waiting for an unrelated catalog reload.
                NotificationCenter.default.post(name: .tonearmPlayHistoryDidChange, object: nil)
            } catch {
                // A failed history write is not a playback failure; leave the
                // current session intact. The next credited tick retries.
            }
        }
    }

    /// Captures the last tick before a track change or pause. The periodic
    /// observer normally does this, but a track can cross the threshold in the
    /// half-second between ticks.
    func flushListeningHistory(at position: TimeInterval? = nil) {
        updateListeningHistory(position: position ?? currentTime, isPlaying: isPlaying)
    }

    /// Every pause entry point (mini player, Now Playing, lock-screen remote
    /// command, route change, sleep timer) must credit the audio heard since
    /// the last 0.5-second tick before playback state flips to paused. Without
    /// this, a track paused just after crossing the one-second Jump Back In
    /// threshold could still be discarded as "never played".
    func finishListeningHistoryForPause() {
        let position = player.currentTime().seconds
        updateListeningHistory(position: position, isPlaying: true)
        pauseListeningHistory(at: position)
    }

    func seekListeningHistory(to position: TimeInterval) {
        guard var session = listeningHistorySession else { return }
        session.seek(to: position)
        listeningHistorySession = session
    }

    func pauseListeningHistory(at position: TimeInterval) {
        guard var session = listeningHistorySession else { return }
        session.pause(at: position)
        listeningHistorySession = session
    }
}
#endif
