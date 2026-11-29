#if !os(watchOS)
import Foundation

@MainActor
public extension AudioPlayer {
    /// Replace every queued occurrence of the supplied tracks with their fresh
    /// library metadata, in place.
    ///
    /// Editing a track changes its title/artist/album immediately in the
    /// database, but the player owns its own `TrackRow` snapshots. Without this
    /// refresh, Now Playing, Up Next, the mini player, CarPlay and Listen's
    /// Continue Listening card keep showing — or mixing — the old names even
    /// after My Music reloads. Queue occurrence identity and origin are
    /// preserved so reorder/delete and duplicate slots stay intact, and the
    /// existing asset is retained because it may hold playback-only resolved
    /// URLs/headers that are deliberately not persisted.
    func applyMetadataUpdates(_ rows: [TrackRow]) {
        guard !rows.isEmpty else { return }
        let byID = Dictionary(
            rows.map { ($0.id, $0) }, uniquingKeysWith: { _, newest in newest })
        guard !byID.isEmpty else { return }

        var changed = false
        func refreshed(_ entry: PlaybackQueueEntry) -> PlaybackQueueEntry {
            guard let trackID = entry.row.track.id, let fresh = byID[trackID] else {
                return entry
            }
            var updated = entry
            updated.row = Self.mergingMetadata(existing: entry.row, fresh: fresh)
            changed = true
            return updated
        }

        let updatedQueue = queueEntries.map(refreshed)
        let updatedUnshuffled = unshuffledQueue.map(refreshed)
        if updatedQueue != queueEntries { queueEntries = updatedQueue }
        if updatedUnshuffled != unshuffledQueue { unshuffledQueue = updatedUnshuffled }
        guard changed else { return }
        // Publishes the same fresh row to the system Now Playing panel, the
        // widget and the persisted queue; the @Published queue change above
        // updates every SwiftUI surface observing the player.
        updateNowPlaying()
    }

    /// Library metadata comes from the fresh row; playback-only asset state
    /// stays with the existing queue slot.
    private static func mergingMetadata(existing: TrackRow, fresh: TrackRow) -> TrackRow {
        var merged = fresh
        if let asset = existing.asset { merged.asset = asset }
        if let source = existing.source { merged.source = source }
        return merged
    }
}
#endif
