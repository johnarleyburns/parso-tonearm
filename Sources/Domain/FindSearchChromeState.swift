import Foundation

/// Which engine's compact player should occupy the root tab accessory.
public enum RootPlayerAccessory: Equatable, Sendable {
    case tonearm
    case appleMusic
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
    /// True while `AppleMusicController` owns the active in-app session, including
    /// when MusicKit is paused. Apple Music wins the accessory slot over a
    /// paused Tonearm queue; the two engines cannot be playing at once.
    public var hasAppleMusicSession: Bool

    public init(isFindActive: Bool, isQueryFocused: Bool, hasCurrentTrack: Bool,
                isNowPlayingPresented: Bool, isListenActive: Bool = false,
                showsListenContinue: Bool = false, hasAppleMusicSession: Bool = false) {
        self.isFindActive = isFindActive
        self.isQueryFocused = isQueryFocused
        self.hasCurrentTrack = hasCurrentTrack
        self.isNowPlayingPresented = isNowPlayingPresented
        self.isListenActive = isListenActive
        self.showsListenContinue = showsListenContinue
        self.hasAppleMusicSession = hasAppleMusicSession
    }

    /// A stale focus signal never applies off the Find tab or over Now Playing.
    public var isFindEditing: Bool { isFindActive && isQueryFocused && !isNowPlayingPresented }

    public var isEditing: Bool { isFindEditing }

    public var hidesNavigationChrome: Bool { isFindEditing }

    /// Accessory precedence: editing/Now Playing hide it; an active Apple Music
    /// session wins; otherwise Tonearm's queue (unless Listen's larger Continue
    /// card already owns that screen). Apple Music is not suppressed by the
    /// Continue card: those are different engines and the resume target differs.
    public var accessory: RootPlayerAccessory? {
        guard !isEditing, !isNowPlayingPresented else { return nil }
        if hasAppleMusicSession { return .appleMusic }
        guard hasCurrentTrack else { return nil }
        if isListenActive && showsListenContinue { return nil }
        return .tonearm
    }

    public var showsMiniPlayer: Bool { accessory != nil }

    public var accessoryHeight: CGFloat {
        showsMiniPlayer ? Self.trackAccessoryHeight : 0
    }
}
