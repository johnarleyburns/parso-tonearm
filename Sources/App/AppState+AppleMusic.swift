import Foundation
import TonearmCore

/// Unified Apple Music queue/playlist ingestion. The controller never owns a
/// parallel queue: every tapped song becomes an ordinary hidden `TrackRow` and
/// goes through the same append/playlist paths as local and remote music.
@MainActor
extension AppState {
    /// Plays the tapped Find result immediately as a fresh queue. The hidden
    /// rows are persisted first, then the normal queue owner starts the first
    /// one, so the standard miniplayer/Now Playing surface takes over at once.
    @discardableResult
    func playAppleMusicTracks(_ references: [AppleMusicTrackReference]) async -> [TrackRow] {
        let rows = await persistAppleMusicTracks(references)
        guard !rows.isEmpty else { return [] }
        AudioPlayer.shared.play(tracks: rows, startAt: 0, source: .library)
        return rows
    }

    /// Inserts the selection immediately after the current item. Reversing the
    /// insertion order keeps multi-song albums/artists in their original order.
    @discardableResult
    func playAppleMusicTracksNext(_ references: [AppleMusicTrackReference]) async -> [TrackRow] {
        let rows = await persistAppleMusicTracks(references)
        guard !rows.isEmpty else { return [] }
        for row in rows.reversed() {
            AudioPlayer.shared.insertNext(row)
        }
        return rows
    }

    @discardableResult
    func addAppleMusicTracks(_ references: [AppleMusicTrackReference]) async -> [TrackRow] {
        let rows = await persistAppleMusicTracks(references)
        guard !rows.isEmpty else { return [] }
        for row in rows {
            AudioPlayer.shared.appendToQueue(row)
        }
        return rows
    }

    private func persistAppleMusicTracks(_ references: [AppleMusicTrackReference]) async -> [TrackRow] {
        var rows: [TrackRow] = []
        for reference in references {
            do {
                let row = try await store.upsertAppleMusicTrack(reference)
                if !rows.contains(where: { $0.id == row.id }) {
                    rows.append(row)
                }
            } catch {
                AppLogger.app.error(
                    "Adding Apple Music song \(reference.songID, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return rows
    }
}
