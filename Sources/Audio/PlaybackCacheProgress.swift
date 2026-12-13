#if !os(watchOS)
import Combine
import Foundation

/// Cache-glyph state (`cached` / `filling` / percent), separate from
/// `AudioPlayer` for the same reason as `PlaybackClock`: the 0.5 s observer
/// refreshes it, and SwiftUI observes whole objects. Only the small quality
/// chip / progress fill needs this; the rest of Now Playing should not
/// re-evaluate when a remote download advances.
@MainActor
public final class PlaybackCacheProgress: ObservableObject {
    @Published public internal(set) var cacheState: CacheGlyphState = .none
    @Published public internal(set) var cachePercent: Int = 0
    @Published public internal(set) var cachedFraction: Double = 0

    public init() {}

    /// Compare-before-assign. The 0.5 s refresh calls this with the same
    /// values for most of a track; assigning unconditionally would republish
    /// the cache view (and anything else observing it) on every tick.
    public func update(cacheState: CacheGlyphState, percent: Int, fraction: Double) {
        if self.cacheState != cacheState { self.cacheState = cacheState }
        if self.cachePercent != percent { self.cachePercent = percent }
        if self.cachedFraction != fraction { self.cachedFraction = fraction }
    }
}
#endif
