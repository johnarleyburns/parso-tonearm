import Foundation
import TonearmCore

/// Unified Apple Music queue/playlist ingestion. The controller never owns a
/// parallel queue: every tapped song becomes an ordinary hidden `TrackRow` and
/// goes through the same append/playlist paths as local and remote music.
@MainActor
extension AppState {
    @discardableResult
    func addAppleMusicTracks(_ references: [AppleMusicTrackReference]) async -> [TrackRow] {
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
        guard !rows.isEmpty else { return [] }

        for row in rows {
            AudioPlayer.shared.appendToQueue(row)
        }
        return rows
    }

    @discardableResult
    func addAppleMusicTracks(
        _ references: [AppleMusicTrackReference],
        to playlist: Playlist
    ) async -> Int {
        guard let playlistID = playlist.id else { return 0 }
        var added = 0
        for reference in references {
            do {
                let row = try await store.upsertAppleMusicTrack(reference)
                try await store.addToPlaylist(playlistId: playlistID, trackId: row.id)
                added += 1
            } catch {
                AppLogger.app.error(
                    "Adding Apple Music song \(reference.songID, privacy: .public) to playlist failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        if added > 0 {
            WidgetSnapshotPublisher.publish(appState: self, player: AudioPlayer.shared)
        }
        return added
    }

    /// Persists the row for a browsed Apple Music row without queueing it.
    /// Used by Add to Playlist from the Apple Music browser.
    func persistAppleMusicTrack(_ reference: AppleMusicTrackReference) async -> TrackRow? {
        try? await store.upsertAppleMusicTrack(reference)
    }
}
