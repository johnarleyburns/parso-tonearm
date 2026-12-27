// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import TonearmCore

/// Find's BPM, key and energy search, combined with a typed name. Library order is kept.
public enum SoundIndexSearch {
    /// - Parameter nameMatches: IDs the name search returned, or `nil` when nothing was typed.
    public static func rows(_ rows: [TrackRow], nameMatches: Set<Int64>?,
                            info: [Int64: DJLoadTrackInfo], filter: MyMusicFilter) -> [TrackRow] {
        rows.filter { row in
            if let nameMatches, !nameMatches.contains(row.id) { return false }
            return filter.isEmpty || filter.matches(info[row.id] ?? DJLoadTrackInfo())
        }
    }
}
