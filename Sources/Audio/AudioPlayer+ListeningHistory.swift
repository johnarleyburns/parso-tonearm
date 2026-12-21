#if !os(watchOS)
import Foundation

public extension Notification.Name {
    /// Posted by the audio layer after a play is actually written to
    /// play_history or its listened-seconds credit grows. AppState observes it
    /// to update Jump Back In and listening stats immediately.
    static let tonearmPlayHistoryDidChange = Notification.Name("tonearm.playHistoryDidChange")
}

extension AudioPlayer {
    /// Starts a fresh listening-history session for the track that just
    /// became current. The session credits elapsed playback and only records
    /// once the track has been heard long enough.
    func beginListeningHistory(for row: TrackRow) {
        listeningHistoryPlayEventID = nil
        listeningHistoryPersistedSeconds = 0
        listeningHistoryWriteInFlight = false
        listeningHistoryPendingPersist = false
        listeningHistorySessionToken = UUID()
        guard let trackId = row.track.id else {
            listeningHistorySession = nil
            return
        }
        listeningHistorySession = ListeningHistorySession(
            trackId: trackId,
            duration: max(0, row.track.durationSec ?? 0),
            startedAt: Date())
    }

    /// Credits elapsed playback and keeps the session's play_history row in
    /// sync. The first eligible tick inserts the row (so Jump Back In fills in
    /// immediately); later ticks update that same row in place. Writes are
    /// throttled to avoid a database transaction every half second, but pause,
    /// seek, and track-change entry points force one final update.
    func updateListeningHistory(position: TimeInterval, isPlaying: Bool, force: Bool = false) {
        guard var session = listeningHistorySession else { return }
        let firstCredit = session.update(position: position, isPlaying: isPlaying)
        listeningHistorySession = session
        guard session.didRecord else { return }

        if let firstCredit {
            persistListeningHistory(
                credited: firstCredit,
                eventID: nil,
                trackId: session.trackId,
                startedAt: session.startedAt,
                token: listeningHistorySessionToken,
                announce: true)
            return
        }

        // Listening time is the point of this row, not just its existence.
        // Ten seconds keeps writes cheap while making an hour of playback
        // visible as an hour, not as the one second that triggered the row.
        if force || session.creditedSeconds - listeningHistoryPersistedSeconds >= 10 {
            persistListeningHistory(
                credited: session.creditedSeconds,
                eventID: listeningHistoryPlayEventID,
                trackId: session.trackId,
                startedAt: session.startedAt,
                token: listeningHistorySessionToken,
                announce: force)
        }
    }

    /// Captures the last tick before a track change or pause. The periodic
    /// observer normally does this, but a track can cross the threshold in the
    /// half-second between ticks.
    func flushListeningHistory(at position: TimeInterval? = nil) {
        updateListeningHistory(position: position ?? currentTime, isPlaying: isPlaying, force: true)
    }

    /// Every pause entry point (mini player, Now Playing, lock-screen remote
    /// command, route change, sleep timer) must credit the audio heard since
    /// the last 0.5-second tick before playback state flips to paused. Without
    /// this, a track paused just after crossing the one-second Jump Back In
    /// threshold could still be discarded as "never played".
    func finishListeningHistoryForPause() {
        let position = player.currentTime().seconds
        updateListeningHistory(position: position, isPlaying: true, force: true)
        pauseListeningHistory(at: position)
    }

    func seekListeningHistory(to position: TimeInterval) {
        guard var session = listeningHistorySession else { return }
        session.seek(to: position)
        listeningHistorySession = session
    }

    /// Feeds the review-prompt cadence only after a track genuinely played to
    /// its natural end. A seek-to-end or failed item that never credited most
    /// of its duration must not count as a positive listening moment.
    func recordFinishedTrackForReview() {
        guard let session = listeningHistorySession else { return }
        let duration = session.effectiveDuration
        guard duration > 0, session.creditedSeconds >= duration * 0.8 else { return }
        appReviewPrompt.recordFinishedTrack(creditedSeconds: session.creditedSeconds)
    }

    func pauseListeningHistory(at position: TimeInterval) {
        guard var session = listeningHistorySession else { return }
        session.pause(at: position)
        listeningHistorySession = session
    }

    private func persistListeningHistory(
        credited: TimeInterval,
        eventID: Int64?,
        trackId: Int64,
        startedAt: Date,
        token: UUID,
        announce: Bool
    ) {
        guard credited > 0 else { return }
        if listeningHistoryWriteInFlight {
            listeningHistoryPendingPersist = true
            return
        }
        // The insert path must always run once even though persisted seconds
        // starts at zero; the update path skips redundant writes.
        guard eventID == nil || credited > listeningHistoryPersistedSeconds else { return }

        listeningHistoryWriteInFlight = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let eventID {
                    try await LibraryStore.shared.updatePlay(
                        id: eventID, listenedSeconds: credited)
                } else {
                    let newID = try await LibraryStore.shared.recordPlay(
                        trackId: trackId, listenedSeconds: credited, playedAt: startedAt)
                    if self.listeningHistorySessionToken == token {
                        self.listeningHistoryPlayEventID = newID
                    }
                }
                if self.listeningHistorySessionToken == token {
                    self.listeningHistoryPersistedSeconds = max(
                        self.listeningHistoryPersistedSeconds, credited)
                }
                // Jump Back In, Listen's stats card, and the generated summary
                // all read this history. Announce only the insert and forced
                // flushes (pause/track change), not every 10-second credit, so
                // the Listen blurb does not retype itself while a track plays.
                if announce {
                    NotificationCenter.default.post(name: .tonearmPlayHistoryDidChange, object: nil)
                }
            } catch {
                // A failed history write is not a playback failure. The next
                // eligible tick or forced flush retries with the same row.
            }
            // A track change starts a fresh session with its own write
            // bookkeeping; an older write must not clear the new session's
            // in-flight flag or consume its pending update.
            guard self.listeningHistorySessionToken == token else { return }
            self.listeningHistoryWriteInFlight = false

            guard self.listeningHistoryPendingPersist else { return }
            self.listeningHistoryPendingPersist = false
            guard let current = self.listeningHistorySession,
                  current.trackId == trackId,
                  current.creditedSeconds > self.listeningHistoryPersistedSeconds
            else { return }
            self.persistListeningHistory(
                credited: current.creditedSeconds,
                eventID: self.listeningHistoryPlayEventID,
                trackId: trackId,
                startedAt: startedAt,
                token: token,
                announce: true)
        }
    }
}
#endif
