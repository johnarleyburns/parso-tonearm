import Foundation

public enum SourceKind: String, Codable, CaseIterable, Sendable {
    case local
    case iaItem
    case iaList
    case iaCollection
    case iaFavorites
    case subsonic
    case webDAV
    case smb
    case jellyfin
    case plex
    case dropbox
    case googleDrive
    case oneDrive
    case pCloud
    case box
    case yandexDisk
    case emby
    /// A Creative-Commons genre library from the Jamendo catalogue (§18A). The
    /// source's `iaIdentifier` is the genre path (`electronic/techno`), so a
    /// sub-genre is a different library from its parent (§18A.3).
    case jamendoGenre
    /// One followed show from Apple's public podcast catalog. `iaIdentifier`
    /// is the Apple collection ID and `originalURL` is the publisher's RSS
    /// feed. Episodes are ordinary remote tracks under this source.
    case podcast
    /// The one hidden source that anchors Apple Music queue/playlist rows.
    /// Its tracks are identifying metadata only; MusicKit plays them and the
    /// source is never shown in My Music, Listen, search, or source management.
    case appleMusic
}

public enum AssetKind: String, Codable, Sendable {
    case localRef
    case managedCopy
    case remote
    case builtIn
    /// A MusicKit-backed Apple Music song. `remoteURL` is the durable
    /// `applemusic://song/<id>` locator, never an audio URL.
    case appleMusic
}

public enum PlaylistKind: String, Codable, Sendable {
    case manual
    case folder
}

public struct Source: Identifiable, Equatable, Codable, Hashable, Sendable {
    public var id: Int64?
    public var kind: SourceKind
    public var iaIdentifier: String?
    public var originalURL: String?
    public var title: String
    public var addedAt: Date
    public var lastResolvedAt: Date?
    public var followUpdates: Bool
    public var licenseText: String?
    public var memberCapHit: Bool
    /// For `.local` sources: distinguishes a folder import (true) from the
    /// "Local Files" bucket (false). Drives the no-artwork fallback icon.
    public var localIsFolder: Bool = false
    /// Canonical resolved path for a folder import (schema v14).
    public var folderPath: String? = nil
    /// Remembers which track's embedded artwork represents this source, so the
    /// representative cover is cached and stable across launches.
    public var artworkTrackId: Int64? = nil
    /// Stable cross-device identity (schema v7). Local `Int64` PKs remain the
    /// internal FK join key; `syncID` is the durable identity used by the Watch
    /// handoff and by queue restore after a reinstall.
    public var syncID: String? = nil
    /// Remembers the last folder browsed in a remote source's browser (schema
    /// v45), so reopening it returns there instead of always restarting at the
    /// root. Already the provider's own permanent item ID for every provider
    /// except WebDAV/SMB (see `RemoteNode.path`), so this is durable.
    public var lastBrowsedPath: String? = nil
    /// "Watch this folder for new files" (schema v52), for a folder-imported local source. Mirrors
    /// `Playlist.watch`/`Playlist.folderBookmark`, which `FolderWatchService` already reads for
    /// folders imported before this field existed — both are watched side by side so legacy
    /// watched folders keep working unchanged while new imports (which no longer create a
    /// playlist at all) use this field instead. Optional (not a plain `Bool`), same as
    /// `lastBrowsedPath`/`artworkTrackId`/`syncID` above: a non-optional stored property requires
    /// its column to exist for every Codable-based row decode, which breaks any migration test
    /// that fetches a `Source` from a schema snapshot older than v52 — `nil` decodes safely from a
    /// missing column and simply means "not watched."
    public var watch: Bool? = nil
    /// Security-scoped bookmark for a watched folder import (schema v52). Device-specific — never
    /// persisted, the same deliberate exclusion `Playlist.folderBookmark` already has.
    public var folderBookmark: Data? = nil

    public init(id: Int64?,
                kind: SourceKind,
                iaIdentifier: String?,
                originalURL: String?,
                title: String,
                addedAt: Date,
                lastResolvedAt: Date?,
                followUpdates: Bool,
                licenseText: String?,
                memberCapHit: Bool,
                localIsFolder: Bool = false,
                folderPath: String? = nil,
                artworkTrackId: Int64? = nil,
                syncID: String? = nil,
                lastBrowsedPath: String? = nil,
                watch: Bool? = nil,
                folderBookmark: Data? = nil) {
        self.id = id
        self.kind = kind
        self.iaIdentifier = iaIdentifier
        self.originalURL = originalURL
        self.title = title
        self.addedAt = addedAt
        self.lastResolvedAt = lastResolvedAt
        self.followUpdates = followUpdates
        self.licenseText = licenseText
        self.memberCapHit = memberCapHit
        self.localIsFolder = localIsFolder
        self.folderPath = folderPath
        self.artworkTrackId = artworkTrackId
        self.syncID = syncID
        self.lastBrowsedPath = lastBrowsedPath
        self.watch = watch
        self.folderBookmark = folderBookmark
    }

    /// SF Symbol shown over the gradient when no real artwork resolves.
    public var fallbackIcon: String {
        switch kind {
        case .local:
            return localIsFolder ? "folder.fill" : "music.note.list"
        case .iaList, .iaCollection, .iaFavorites:
            return "square.stack.fill"
        case .iaItem:
            return "music.note"
        case .subsonic, .jellyfin, .plex, .emby:
            return "server.rack"
        case .webDAV, .smb, .dropbox, .googleDrive, .oneDrive, .pCloud, .box, .yandexDisk:
            return "externaldrive.connected.to.line.below"
        case .jamendoGenre:
            return "music.note.list"
        case .podcast:
            return "mic"
        case .appleMusic:
            return "music.note"
        }
    }

    /// Apple Music's hidden anchor source exists only so queue and playlist
    /// foreign keys keep working. It must never appear in library chrome.
    public var isHiddenFromLibrary: Bool { kind == .appleMusic }
}

public struct Album: Identifiable, Equatable, Codable, Hashable, Sendable {
    public var id: Int64?
    public var sourceId: Int64
    public var title: String
    public var artist: String?
    public var artistId: Int64? = nil
    public var albumArtist: String? = nil
    public var genre: String? = nil
    public var year: Int?
    public var artworkId: String?
    public var syncID: String? = nil

    public init(id: Int64?,
                sourceId: Int64,
                title: String,
                artist: String?,
                artistId: Int64? = nil,
                albumArtist: String? = nil,
                genre: String? = nil,
                year: Int? = nil,
                artworkId: String? = nil,
                syncID: String? = nil) {
        self.id = id
        self.sourceId = sourceId
        self.title = title
        self.artist = artist
        self.artistId = artistId
        self.albumArtist = albumArtist
        self.genre = genre
        self.year = year
        self.artworkId = artworkId
        self.syncID = syncID
    }
}

public struct Artist: Identifiable, Equatable, Codable, Hashable, Sendable {
    public var id: Int64?
    public var name: String
    public var sortName: String
    public var syncID: String? = nil
}

public struct Track: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var albumId: Int64?
    public var sourceId: Int64
    public var title: String
    public var trackNo: Int?
    public var discNo: Int?
    public var durationSec: Double?
    public var codec: String?
    public var sampleRate: Int?
    public var bitDepthOrBitrate: String?
    public var sortKey: String
    public var genre: String? = nil
    public var composer: String? = nil
    public var artistId: Int64? = nil
    public var rgTrackGain: Double? = nil
    public var rgAlbumGain: Double? = nil
    public var rgTrackPeak: Double? = nil
    public var rgAlbumPeak: Double? = nil
    public var syncID: String? = nil

    public init(id: Int64?,
                albumId: Int64?,
                sourceId: Int64,
                title: String,
                trackNo: Int?,
                discNo: Int?,
                durationSec: Double?,
                codec: String?,
                sampleRate: Int?,
                bitDepthOrBitrate: String?,
                sortKey: String,
                genre: String? = nil,
                composer: String? = nil,
                artistId: Int64? = nil,
                rgTrackGain: Double? = nil,
                rgAlbumGain: Double? = nil,
                rgTrackPeak: Double? = nil,
                rgAlbumPeak: Double? = nil,
                syncID: String? = nil) {
        self.id = id
        self.albumId = albumId
        self.sourceId = sourceId
        self.title = title
        self.trackNo = trackNo
        self.discNo = discNo
        self.durationSec = durationSec
        self.codec = codec
        self.sampleRate = sampleRate
        self.bitDepthOrBitrate = bitDepthOrBitrate
        self.sortKey = sortKey
        self.genre = genre
        self.composer = composer
        self.artistId = artistId
        self.rgTrackGain = rgTrackGain
        self.rgAlbumGain = rgAlbumGain
        self.rgTrackPeak = rgTrackPeak
        self.rgAlbumPeak = rgAlbumPeak
        self.syncID = syncID
    }
}

public struct Asset: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var trackId: Int64
    public var kind: AssetKind
    public var bookmark: Data?
    public var relPath: String?
    public var remoteURL: String?
    public var altRemoteURL: String?
    /// Opus derivative URL for this track, if the IA item offers one. Fetched and
    /// remuxed to CAF by the prefetcher so the next play upgrades to Opus (T2.4).
    public var opusRemoteURL: String? = nil
    public var sizeBytes: Int64?
    /// First+last 128 KB SHA-256 sample (see `DuplicateDetection`), stored for
    /// local files so a re-add with different/missing duration metadata still
    /// matches the same bytes.
    public var contentSampleHash: String? = nil
    public var unsupportedReason: String?
    /// The provider's own MIME type for this `.remote` asset's file (from
    /// `RemoteNode.contentType`), when known. Real report: a Google Drive track
    /// with an extensionless cached file played fine on first stream but failed
    /// on the second, cached-file play — `AVURLAsset` had no extension or MIME
    /// hint to infer the format from. Threaded through so playback can give
    /// AVFoundation an explicit format hint instead of guessing from the URL.
    public var remoteContentType: String? = nil
    /// Set on a device where the asset's local file can't be resolved after an
    /// library restore (the device-specific bookmark doesn't cross devices). The
    /// track shows greyed / "not on this device" until re-imported (C4).
    public var needsReimport: Bool = false
    public var syncID: String? = nil
    /// The provider-native `RemoteNode.id`/`.path` this `.remote` asset was
    /// browsed from — genuinely persisted (unlike the transient fields below),
    /// so a background caller (e.g. "Make Offline", or a future sparse-index
    /// pass) can reconstruct a `RemoteNode` and call
    /// `RemoteLibraryProvider.resolve(node:)` again to get a fresh, working
    /// URL/headers. Without this, only the once-resolved `remoteURL` survived
    /// a save — dead on reload for every provider whose auth lives in a
    /// header or whose resolved URL itself expires (see
    /// docs/plans/remote-sparse-indexing.md, "Phase 0" investigation).
    /// `nil` for every non-remote asset kind and for any `.remote` asset
    /// persisted before this field existed.
    public var remoteNodeID: String? = nil
    public var remoteNodePath: String? = nil
    /// Runtime-only headers for browsed remote-library queue rows. Not persisted:
    /// credentials remain in the Keychain/provider layer.
    public var transientRemoteHeaders: [String: String] = [:]
    /// Runtime-only range capability from the provider resolution. Not persisted.
    public var transientRemoteSupportsByteRanges: Bool = true
    /// Runtime-only provider artwork reference for browsed remote-library rows.
    /// Authenticated URLs and headers stay transient and are never written to DB.
    public var transientArtwork: RemoteArtwork? = nil
    /// Runtime-only provider metadata (artist, album, year, genre) for a
    /// browsed row. `AppState.persistRemoteTrack` reconstructs a `RemoteNode`
    /// from the asset, so without this the provider's real artist/year/album
    /// would be lost the moment a Find tap saved the row.
    public var transientMetadata: RemoteTrackMetadata? = nil
    /// A stable, PUBLIC, non-authenticated artwork URL safe to persist —
    /// unlike `transientArtwork` above (which exists specifically because
    /// most provider artwork needs auth headers/expiring URLs that don't
    /// survive a save). Real report: "none of the Jamendo artwork is
    /// loading" — a genuinely-imported `.remote` Jamendo track never had
    /// anywhere to remember its real `album_image` URL (Jamendo's own
    /// `JamendoTrack.albumImage`, a plain CDN URL needing no auth), so it
    /// fell through to embedded-tag/iTunes-search fallbacks that usually
    /// miss for obscure CC tracks. `ArtworkService.remoteProviderArtwork`
    /// reads this field directly after a reload.
    public var persistedArtworkURL: String? = nil

    public init(id: Int64?,
                trackId: Int64,
                kind: AssetKind,
                bookmark: Data?,
                relPath: String?,
                remoteURL: String?,
                altRemoteURL: String?,
                opusRemoteURL: String? = nil,
                sizeBytes: Int64?,
                contentSampleHash: String? = nil,
                unsupportedReason: String?,
                needsReimport: Bool = false,
                syncID: String? = nil,
                remoteNodeID: String? = nil,
                remoteNodePath: String? = nil,
                remoteContentType: String? = nil,
                transientRemoteHeaders: [String: String] = [:],
                transientRemoteSupportsByteRanges: Bool = true,
                transientArtwork: RemoteArtwork? = nil,
                persistedArtworkURL: String? = nil) {
        self.id = id
        self.trackId = trackId
        self.kind = kind
        self.bookmark = bookmark
        self.relPath = relPath
        self.remoteURL = remoteURL
        self.altRemoteURL = altRemoteURL
        self.opusRemoteURL = opusRemoteURL
        self.sizeBytes = sizeBytes
        self.contentSampleHash = contentSampleHash
        self.unsupportedReason = unsupportedReason
        self.needsReimport = needsReimport
        self.syncID = syncID
        self.remoteNodeID = remoteNodeID
        self.remoteNodePath = remoteNodePath
        self.remoteContentType = remoteContentType
        self.transientRemoteHeaders = transientRemoteHeaders
        self.transientRemoteSupportsByteRanges = transientRemoteSupportsByteRanges
        self.transientArtwork = transientArtwork
        self.persistedArtworkURL = persistedArtworkURL
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case trackId
        case kind
        case bookmark
        case relPath
        case remoteURL
        case altRemoteURL
        case opusRemoteURL
        case sizeBytes
        case contentSampleHash
        case unsupportedReason
        case needsReimport
        case syncID
        case remoteNodeID
        case remoteNodePath
        case remoteContentType
        case persistedArtworkURL
    }
}

public struct CacheEntry: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var assetId: Int64
    public var relPath: String
    public var totalBytes: Int64?
    public var byteRanges: Data
    public var complete: Bool
    public var lastAccessedAt: Date
    public var createdAt: Date
}

public struct Playlist: Identifiable, Equatable, Codable, Hashable, Sendable {
    public var id: Int64?
    public var title: String
    public var kind: PlaylistKind
    public var sourceId: Int64?
    public var folderBookmark: Data?
    public var watch: Bool
    /// Membership in the built-in DJ Crate grouping.
    public var isInCrate: Bool = false
    public var syncID: String? = nil

    public init(id: Int64?,
                title: String,
                kind: PlaylistKind,
                sourceId: Int64? = nil,
                folderBookmark: Data?,
                watch: Bool,
                isInCrate: Bool = false,
                syncID: String? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.sourceId = sourceId
        self.folderBookmark = folderBookmark
        self.watch = watch
        self.isInCrate = isInCrate
        self.syncID = syncID
    }
}

public struct PlaylistItem: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var playlistId: Int64
    public var position: Int
    public var trackId: Int64
    public var sectionTitle: String?
    public var syncID: String? = nil
}

public struct PlayEvent: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var trackId: Int64
    public var playedAt: Date
    /// Seconds actually heard before the play was credited. Legacy rows are
    /// backfilled by migration v57; never the track's full duration.
    public var listenedSeconds: TimeInterval = 0
    public var syncID: String? = nil
}

public struct JumpBackInDismissal: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var trackId: Int64
    public var dismissedAt: Date
    public var syncID: String? = nil
}

public struct Favorite: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64?
    public var trackId: Int64
    public var favoritedAt: Date
    public var syncID: String? = nil
}
