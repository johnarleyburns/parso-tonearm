import Foundation

/// The Platterhead Watch app is a remote for the Platterhead library, never
/// for Apple Music. `AudioPlayer` has one unified queue that can mix MusicKit
/// rows with local, archive.org, podcast, Jamendo, and remote-library rows, so
/// every Watch playback snapshot must project that queue before it leaves the
/// phone.
public enum WatchPlaybackQueueProjection {
    /// Projects the unified queue into what the Watch is allowed to see.
    ///
    /// - Returns `nil` when the current item is Apple Music. The Watch shows no
    ///   session at all rather than exposing or controlling MusicKit.
    /// - Otherwise removes Apple Music rows and remaps the current index so the
    ///   Watch's queue window stays contiguous and still points at the same
    ///   local/remote track the phone is playing.
    public static func project(
        queue: [TrackRow],
        index: Int
    ) -> (queue: [TrackRow], index: Int)? {
        guard queue.indices.contains(index) else {
            return (queue.filter { !$0.isAppleMusic }, 0)
        }
        guard !queue[index].isAppleMusic else { return nil }

        var visible: [TrackRow] = []
        var visibleIndex = 0
        for (position, row) in queue.enumerated() {
            guard !row.isAppleMusic else { continue }
            if position == index { visibleIndex = visible.count }
            visible.append(row)
        }
        return (visible, visibleIndex)
    }
}
