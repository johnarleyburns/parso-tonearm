import Foundation

/// Pure identifying metadata for one Apple Music song. Nothing here is a
/// playable asset: the song is re-resolved through MusicKit at playback time.
/// `locator` is the only value persisted in the asset row.
public struct AppleMusicTrackReference: Identifiable, Equatable, Codable, Hashable, Sendable {
    public static let locatorPrefix = "applemusic://song/"
    public static let syncIDPrefix = "applemusic:song/"

    public var songID: String
    public var title: String
    public var artistName: String?
    public var albumTitle: String?
    public var albumID: String?
    public var artistID: String?
    public var artworkURL: String?
    public var duration: Double?

    public var id: String { songID }

    public var locator: String {
        Self.locatorPrefix + Self.encode(songID)
    }

    public var syncID: String {
        Self.syncIDPrefix + songID
    }

    public init(
        songID: String,
        title: String,
        artistName: String? = nil,
        albumTitle: String? = nil,
        albumID: String? = nil,
        artistID: String? = nil,
        artworkURL: String? = nil,
        duration: Double? = nil
    ) {
        self.songID = songID
        self.title = title
        self.artistName = artistName
        self.albumTitle = albumTitle
        self.albumID = albumID
        self.artistID = artistID
        self.artworkURL = artworkURL
        self.duration = duration
    }

    public init?(locator: String) {
        guard let id = Self.songID(fromLocator: locator) else { return nil }
        self.init(songID: id, title: "")
    }

    public static func songID(fromLocator locator: String) -> String? {
        guard let components = URLComponents(string: locator),
              components.scheme == "applemusic",
              components.host == "song"
        else { return nil }
        var path = components.path
        if path.hasPrefix("/") { path.removeFirst() }
        guard let decoded = path.removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !decoded.isEmpty
        else { return nil }
        return decoded
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

public extension TrackRow {
    var isAppleMusic: Bool {
        asset?.kind == .appleMusic
    }

    /// Rebuilds the identifying reference from the hidden asset row. Visible
    /// metadata is always read back from the hydrated row, so a stale locator
    /// alone can never change what the queue displays.
    var appleMusicReference: AppleMusicTrackReference? {
        guard asset?.kind == .appleMusic,
              let locator = asset?.remoteURL,
              var reference = AppleMusicTrackReference(locator: locator)
        else { return nil }
        reference.title = track.title
        reference.artistName = artist?.name
            ?? album?.albumArtist
            ?? album?.artist
        reference.albumTitle = album?.title
        reference.albumID = album?.syncID.flatMap { syncID in
            syncID.hasPrefix("applemusic:album/")
                ? String(syncID.dropFirst("applemusic:album/".count)) : nil
        }
        reference.artistID = artist?.syncID.flatMap { syncID in
            syncID.hasPrefix("applemusic:artist/")
                ? String(syncID.dropFirst("applemusic:artist/".count)) : nil
        }
        reference.artworkURL = asset?.persistedArtworkURL
        reference.duration = track.durationSec
        return reference
    }
}

/// Whether an attempted Apple Music item can play, and the honest reason when
/// it cannot. Kept pure so the same classification drives the alert, the
/// toast/banner, and tests.
public enum AppleMusicAvailability: Equatable, Sendable {
    case playable
    case notAuthorized
    case subscriptionRequired
    case unavailable
}

public enum AppleMusicAvailabilityPolicy {
    /// Resolving a song is not the same as proving the current subscription can
    /// play it. Owned purchases and downloaded library tracks play without a
    /// catalog subscription, and MusicKit is the only authority on whether a
    /// particular library item is playable. So the preflight check only answers
    /// "did we find the item?"; a real playback failure is classified by the
    /// engine afterwards. Preflight-blocking every catalog match when
    /// `canPlayCatalogContent` is false produced false "subscription required"
    /// alerts for purchased tracks that MusicKit could play.
    public static func availability(
        isAuthorized: Bool,
        resolvedFromCatalog: Bool,
        resolvedFromLibrary: Bool
    ) -> AppleMusicAvailability {
        guard isAuthorized else { return .notAuthorized }
        return resolvedFromCatalog || resolvedFromLibrary ? .playable : .unavailable
    }
}

/// A playback failure that must be surfaced, never silently skipped.
public enum AppleMusicPlaybackError: Error, Equatable, Sendable {
    case notAuthorized
    case subscriptionRequired
    case trackUnavailable
    case playbackFailed(String)
}

/// The blocking, user-facing notice shown when an Apple Music item cannot
/// play. A queue entry whose playback was attempted is never silently skipped.
public struct PlaybackNotice: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var message: String

    public init(id: UUID = UUID(), title: String, message: String) {
        self.id = id
        self.title = title
        self.message = message
    }

    public static func unavailableAppleMusic(
        title: String,
        reason: AppleMusicAvailability
    ) -> PlaybackNotice {
        PlaybackNotice(
            title: String(localized: "Can't play “\(title)”", bundle: .module),
            message: message(for: reason))
    }

    public static func appleMusicFailure(
        title: String,
        error: AppleMusicPlaybackError
    ) -> PlaybackNotice {
        let reason: AppleMusicAvailability
        switch error {
        case .notAuthorized:
            reason = .notAuthorized
        case .subscriptionRequired:
            reason = .subscriptionRequired
        case .trackUnavailable:
            reason = .unavailable
        case .playbackFailed(let detail):
            return PlaybackNotice(
                title: String(localized: "Can't play “\(title)”", bundle: .module),
                message: detail)
        }
        return unavailableAppleMusic(title: title, reason: reason)
    }

    private static func message(for reason: AppleMusicAvailability) -> String {
        switch reason {
        case .playable:
            return ""
        case .notAuthorized:
            return String(
                localized: "Apple Music access is off. Connect Apple Music in Find and try again.",
                bundle: .module)
        case .subscriptionRequired:
            return String(
                localized: "This track needs an active Apple Music subscription. It may have become unavailable after a subscription change.",
                bundle: .module)
        case .unavailable:
            return String(
                localized: "This track is no longer available in Apple Music. It may have been removed or hidden in the catalog or your library.",
                bundle: .module)
        }
    }
}

/// The engine seam between `AudioPlayer` (queue owner) and MusicKit (audio
/// renderer). `AudioPlayer` advances the queue; the engine only starts,
/// pauses, seeks, and stops the current Apple Music song.
@MainActor
public protocol AppleMusicPlaybackEngine: AnyObject {
    var appleMusicIsAuthorized: Bool { get }
    var appleMusicCanPlayCatalogContent: Bool { get }

    /// Resolves the reference through MusicKit and starts one song. Returns
    /// only after the song has been prepared and playback requested.
    func playAppleMusic(_ reference: AppleMusicTrackReference, startAt: Double) async throws

    func pauseAppleMusic()

    func resumeAppleMusic() async throws

    func stopAppleMusic()

    func seekAppleMusic(to seconds: Double)
}
