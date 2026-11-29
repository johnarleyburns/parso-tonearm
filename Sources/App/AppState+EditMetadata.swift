import Foundation
import TonearmCore

extension AppState {
    /// Persist-if-needed then edit: a remote/streamed `TrackRow` can carry a
    /// negative, transient id until it's actually written into the core
    /// library — same guard `assignCustomArtwork(toTrack:data:)` uses, so
    /// editing metadata on a not-yet-downloaded remote row doesn't silently
    /// no-op or write against an id that never becomes the track's real one.
    func editTrackMetadata(
        row: TrackRow, title: String, artistName: String?, albumTitle: String? = nil
    ) async -> Bool {
        var target = row
        if target.id < 0 {
            guard let persisted = await persistRemoteTrack(target) else { return false }
            target = persisted
        }
        guard target.id > 0 else { return false }
        do {
            try await store.updateTrackMetadata(
                trackId: target.id, title: title, artistName: artistName,
                albumTitle: albumTitle)
            // Refresh the live player from the saved row first: the full reload
            // below also rebuilds every library array, but the queue/Now
            // Playing/Continue Listening must not keep an old snapshot (or mix
            // it with another row's album) while that happens.
            if let fresh = try? await store.trackRow(id: target.id) {
                AudioPlayer.shared.applyMetadataUpdates([fresh])
            }
            await reload()
            // Metadata edits can change album/artwork lookup inputs too.
            ArtworkInvalidation.shared.invalidate()
            // Find's visible results are a separate snapshot from allTracks.
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                await runSearch()
            }
            return true
        } catch {
            return false
        }
    }
}
