#if !os(watchOS)
import Foundation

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
            try? await LibraryStore.shared.recordPlay(
                trackId: trackId,
                listenedSeconds: credited,
                playedAt: playedAt)
        }
    }

    /// Captures the last tick before a track change or pause. The periodic
    /// observer normally does this, but a track can cross the threshold in the
    /// half-second between ticks.
    func flushListeningHistory() {
        updateListeningHistory(position: currentTime, isPlaying: isPlaying)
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
