#if !os(watchOS)
import Combine
import Foundation

/// The high-frequency playback clock, deliberately separate from
/// `AudioPlayer`.
///
/// `AudioPlayer` publishes queue, transport and cache state; those change on
/// real events. Elapsed time changes twice a second while anything plays, and
/// SwiftUI observes at object granularity: any view that holds the player as an
/// `@EnvironmentObject` re-evaluates its body on every tick, even when it only
/// reads the current track. That invalidated the root `TabView`, open menus and
/// scrolling lists on every tick (real reports: the Now Playing overflow menu
/// flashed at ~1 Hz and Listen/My Music scrolling stuttered).
///
/// Progress UI observes this small object instead. Views that only need
/// transport/queue state observe `AudioPlayer` and stay quiet while time
/// advances.
@MainActor
public final class PlaybackClock: ObservableObject {
    @Published public internal(set) var currentTime: Double = 0
    @Published public internal(set) var duration: Double = 0

    public init() {}
}
#endif
