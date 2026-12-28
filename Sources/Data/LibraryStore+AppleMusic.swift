import Foundation
import GRDB

/// Apple Music's hidden persistence rows. One `source` row anchors every
/// MusicKit item so ordinary `playlist_item` and queue foreign keys keep
/// working; the tracks themselves stay out of every library projection.
extension LibraryStore {
    static let hiddenAppleMusicSourceKind = SourceKind.appleMusic.rawValue

    /// SQL predicate usable as `AND (...)` in catalog queries. Playlist and
    /// queue hydration intentionally never use this — they load by track id.
    static let visibleTrackPredicate =
        "track.sourceId NOT IN (SELECT id FROM source WHERE kind = '\(SourceKind.appleMusic.rawValue)' OR removedAt IS NOT NULL)"
    static let hiddenAppleMusicAlbumPredicate =
        "album.sourceId NOT IN (SELECT id FROM source WHERE kind = '\(SourceKind.appleMusic.rawValue)' OR removedAt IS NOT NULL)"

    /// Idempotent upsert by MusicKit song id. A re-add refreshes the visible
    /// metadata in place, so queue/playlist references never duplicate.
    @discardableResult
    public func upsertAppleMusicTrack(_ reference: AppleMusicTrackReference) throws -> TrackRow {
        try dbQueue.write { db in
            let source = try self.appleMusicSource(db: db)
            guard let sourceID = source.id else {
                throw LibraryStoreError.assetNotFound(-1)
            }

            var artist: Artist?
            if let rawArtist = reference.artistName?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !rawArtist.isEmpty {
                let name = ArtistNamePolicy.normalize(rawArtist) ?? rawArtist
                artist = try Artist.fetchOne(
                    db, sql: "SELECT * FROM artist WHERE name = ? COLLATE NOCASE",
                    arguments: [name])
                if artist == nil {
                    var created = Artist(
                        id: nil, name: name,
                        sortName: ArtistNamePolicy.sortName(for: name),
                        syncID: reference.artistID.map { "applemusic:artist/\($0)" })
                    try created.insert(db)
                    artist = created
                }
            }

            var album: Album?
            if let rawAlbum = reference.albumTitle?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !rawAlbum.isEmpty {
                if let albumID = reference.albumID, !albumID.isEmpty {
                    album = try Album.fetchOne(
                        db, sql: "SELECT * FROM album WHERE sourceId = ? AND syncID = ?",
                        arguments: [sourceID, "applemusic:album/\(albumID)"])
                }
                if album == nil {
                    album = try Album.fetchOne(
                        db,
                        sql: "SELECT * FROM album WHERE sourceId = ? AND title = ? COLLATE NOCASE",
                        arguments: [sourceID, rawAlbum])
                }
                if var existing = album {
                    existing.title = rawAlbum
                    existing.artist = reference.artistName ?? existing.artist
                    existing.albumArtist = reference.artistName ?? existing.albumArtist
                    existing.artistId = artist?.id ?? existing.artistId
                    if let albumID = reference.albumID, !albumID.isEmpty {
                        existing.syncID = "applemusic:album/\(albumID)"
                    }
                    try existing.update(db)
                    album = existing
                } else {
                    var created = Album(
                        id: nil,
                        sourceId: sourceID,
                        title: rawAlbum,
                        artist: reference.artistName,
                        artistId: artist?.id,
                        albumArtist: reference.artistName,
                        syncID: reference.albumID.map { "applemusic:album/\($0)" })
                    try created.insert(db)
                    album = created
                }
            }

            var track = try Track.fetchOne(
                db, sql: "SELECT * FROM track WHERE syncID = ?",
                arguments: [reference.syncID])
            if var existing = track {
                existing.albumId = album?.id
                existing.sourceId = sourceID
                existing.title = reference.title
                existing.durationSec = reference.duration ?? existing.durationSec
                existing.sortKey = reference.title.lowercased()
                existing.artistId = artist?.id
                existing.syncID = reference.syncID
                try existing.update(db)
                track = existing
            } else {
                var created = Track(
                    id: nil,
                    albumId: album?.id,
                    sourceId: sourceID,
                    title: reference.title,
                    trackNo: nil,
                    discNo: nil,
                    durationSec: reference.duration,
                    codec: nil,
                    sampleRate: nil,
                    bitDepthOrBitrate: nil,
                    sortKey: reference.title.lowercased(),
                    artistId: artist?.id,
                    syncID: reference.syncID)
                try created.insert(db)
                track = created
            }

            guard let track, let trackID = track.id else {
                throw LibraryStoreError.assetNotFound(-1)
            }

            let locator = reference.locator
            if var asset = try Asset.filter(Column("trackId") == trackID).fetchOne(db) {
                asset.kind = .appleMusic
                asset.bookmark = nil
                asset.relPath = nil
                asset.remoteURL = locator
                asset.altRemoteURL = nil
                asset.opusRemoteURL = nil
                asset.sizeBytes = nil
                asset.unsupportedReason = nil
                asset.needsReimport = false
                asset.remoteNodeID = nil
                asset.remoteNodePath = nil
                // A later upsert can come from a MusicKit response that omitted
                // `artwork`. Never erase a cover we already remembered just
                // because this reference has no URL.
                if let artworkURL = reference.artworkURL, !artworkURL.isEmpty {
                    asset.persistedArtworkURL = artworkURL
                }
                try asset.update(db)
            } else {
                var asset = Asset(
                    id: nil,
                    trackId: trackID,
                    kind: .appleMusic,
                    bookmark: nil,
                    relPath: nil,
                    remoteURL: locator,
                    altRemoteURL: nil,
                    sizeBytes: nil,
                    unsupportedReason: nil,
                    persistedArtworkURL: reference.artworkURL)
                try asset.insert(db)
            }

            try Self.refreshSearchIndex(trackID: trackID, db: db)
            return try self.hydrate(track, db: db)
        }
    }

    private func appleMusicSource(db: Database) throws -> Source {
        if let existing = try Source.filter(Column("kind") == Self.hiddenAppleMusicSourceKind)
            .order(Column("id"))
            .fetchOne(db) {
            return existing
        }
        var source = Source(
            id: nil,
            kind: .appleMusic,
            iaIdentifier: nil,
            originalURL: nil,
            title: "Apple Music",
            addedAt: Date(),
            lastResolvedAt: nil,
            followUpdates: false,
            licenseText: nil,
            memberCapHit: false,
            syncID: "applemusic:source")
        try source.insert(db)
        return source
    }
}
