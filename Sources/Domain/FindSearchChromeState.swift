import Foundation

/// Which engine's compact player should occupy the root tab accessory.
public enum RootPlayerAccessory: Equatable, Sendable {
    case tonearm
}

/// Pure presentation policy for the iPhone root shell while the Find query field is focused.
/// Focus only hides chrome (title, mini-player, reserved clearance); it never touches playback.
public struct FindSearchChromeState: Equatable, Sendable {
    public static let trackAccessoryHeight: CGFloat = 56

    public var isFindActive: Bool
    public var isQueryFocused: Bool
    public var hasCurrentTrack: Bool
    public var isNowPlayingPresented: Bool
    /// The Listen tab hosts the larger Continue card instead of the mini player.
    public var isListenActive: Bool
    public var showsListenContinue: Bool
    public init(isFindActive: Bool, isQueryFocused: Bool, hasCurrentTrack: Bool,
                isNowPlayingPresented: Bool, isListenActive: Bool = false,
                showsListenContinue: Bool = false) {
        self.isFindActive = isFindActive
        self.isQueryFocused = isQueryFocused
        self.hasCurrentTrack = hasCurrentTrack
        self.isNowPlayingPresented = isNowPlayingPresented
        self.isListenActive = isListenActive
        self.showsListenContinue = showsListenContinue
    }

    /// A stale focus signal never applies off the Find tab or over Now Playing.
    public var isFindEditing: Bool { isFindActive && isQueryFocused && !isNowPlayingPresented }

    public var isEditing: Bool { isFindEditing }

    public var hidesNavigationChrome: Bool { isFindEditing }

    /// Accessory precedence: editing/Now Playing hide it; otherwise the one
    /// unified Platterhead queue owns the slot. Apple Music is a queue item, not
    /// a second player, so it uses the same miniplayer as every other track.
    public var accessory: RootPlayerAccessory? {
        guard !isEditing, !isNowPlayingPresented else { return nil }
        guard hasCurrentTrack, !(isListenActive && showsListenContinue) else { return nil }
        return .tonearm
    }

    public var showsMiniPlayer: Bool { accessory != nil }

    public var accessoryHeight: CGFloat {
        showsMiniPlayer ? Self.trackAccessoryHeight : 0
    }
}
