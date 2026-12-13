import Foundation

/// How much artwork work a surface may do before it can paint something.
/// Full-size artwork (Now Playing, cards) can afford the rich fallback chain;
/// a list row that may appear by the thousands cannot.
public enum ArtworkPresentation: Equatable, Hashable, Sendable {
    /// A single track row in a long scrolling list. Only cheap, already-local
    /// work is allowed: no speculative iTunes search, no per-track analysis
    /// query, no Core Image duotone.
    case listRow
    /// One album/artist group row. Far fewer rows than songs, so one provider
    /// or iTunes lookup per group is affordable, but still no per-track
    /// analysis or duotone.
    case groupedListRow
    /// Now Playing, the mini player, large cards and other single-item art.
    /// Every fallback is allowed.
    case full
}

public enum ArtworkLoadPolicy {
    /// Whether the speculative iTunes Search lookup may run. This is the only
    /// network fallback that fans out per track, so a song list must never do
    /// it while scrolling.
    public static func allowsSpeculativeNetworkLookup(
        _ presentation: ArtworkPresentation
    ) -> Bool {
        presentation != .listRow
    }

    /// Whether the per-track `discovery_track_analysis` read is worth doing.
    /// It only tints the no-artwork fallback, so it is never needed once real
    /// artwork resolved, and it is never worth a per-row SQLite query.
    public static func needsAnalysis(
        _ presentation: ArtworkPresentation,
        hasResolvedArtwork: Bool
    ) -> Bool {
        presentation == .full && !hasResolvedArtwork
    }

    /// Whether the keyword-photo duotone fallback may run. It creates a
    /// `CIContext` and renders on the main actor, which is exactly the kind of
    /// work that drops frames in a scrolling list.
    public static func allowsKeywordArtwork(
        _ presentation: ArtworkPresentation
    ) -> Bool {
        presentation == .full
    }

    /// List rows pause briefly before starting the thumbnail chain, so a fast
    /// fling cancels rows that never became readable. The delay is short
    /// enough to be invisible when the user stops on a row.
    public static func defersThumbnailWork(_ presentation: ArtworkPresentation) -> Bool {
        presentation != .full
    }
}
