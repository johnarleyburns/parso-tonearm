import Foundation
import GRDB

/// Album/track/asset ingestion and lookup, plus full-text search — split
/// out of `LibraryStore.swift` (pure reorganization). The shared hydration
/// and search-index helpers (`hydrate`, `artistID`, `refreshSearchIndex`,
/// `searchFilename`) stay in the primary file since other extensions use them
/// too.
extension LibraryStore {

    // MARK: - Albums / Tracks / Assets

    /// Seeds a bundled track's precomputed musical analysis (BPM, Camelot key, energy) exactly as
    /// the on-device indexer would have stored it, and marks that stage complete on its job.
    public func seedBuiltInMusicalAnalysis(
        trackId: Int64, assetId: Int64, analysisVersion: Int, bpm: Double?, key: String?,
        energy: Double?, scopeSeconds: Double, completedAt: Date
    ) throws {
        try dbQueue.write { db in
            var analysis = DiscoveryTrackAnalysis(
                trackId: trackId, assetId: assetId, assetRevision: 1,
                analysisVersion: analysisVersion, bpm: bpm, key: key, energy: energy,
                phraseSummary: nil, analysisScopeSeconds: scopeSeconds, completedAt: completedAt)
            try analysis.upsert(db)
            try db.execute(sql: """
                UPDATE discovery_index_job SET musicalAnalysisStageState = ?
                WHERE trackId = ?
                """, arguments: [DiscoveryStageState.complete.rawValue, trackId])
        }
    }

    @discardableResult
    public func insertAlbum(_ album: Album) throws -> Album {
        try dbQueue.write { db in
            var a = album
            try a.insert(db)
            return a
        }
    }

    @discardableResult
    public func insertArtist(_ artist: Artist) throws -> Artist {
        try dbQueue.write { db in
            var a = artist
            try a.insert(db)
            return a
        }
    }

    public func allArtists() throws -> [Artist] {
        try dbQueue.read { db in
            try Artist.order(Column("sortName"), Column("name")).fetchAll(db)
        }
    }

    public func albums(forArtist artistName: String) throws -> [Album] {
        try dbQueue.read { db in
            try Album.fetchAll(db, sql: """
                SELECT album.* FROM album
                LEFT JOIN artist ON artist.id = album.artistId
                WHERE album.albumArtist = ? COLLATE NOCASE
                   OR album.artist = ? COLLATE NOCASE
                   OR artist.name = ? COLLATE NOCASE
                ORDER BY album.title COLLATE NOCASE, album.year
                """, arguments: [artistName, artistName, artistName])
        }
    }

    public func tracks(forArtist artistName: String) throws -> [TrackRow] {
        try dbQueue.read { db in
            let tracks = try Track.fetchAll(db, sql: """
                SELECT track.* FROM track
                LEFT JOIN album ON album.id = track.albumId
                LEFT JOIN artist track_artist ON track_artist.id = track.artistId
                LEFT JOIN artist album_artist ON album_artist.id = album.artistId
                WHERE album.albumArtist = ? COLLATE NOCASE
                   OR album.artist = ? COLLATE NOCASE
                   OR track_artist.name = ? COLLATE NOCASE
                   OR album_artist.name = ? COLLATE NOCASE
                ORDER BY track.sortKey
                """, arguments: [artistName, artistName, artistName, artistName])
            return try tracks.map { try self.hydrate($0, db: db) }
        }
    }

    public func allGenres() throws -> [String] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT genre FROM (
                    SELECT genre FROM album WHERE genre IS NOT NULL AND TRIM(genre) <> ''
                    UNION
                    SELECT genre FROM track WHERE genre IS NOT NULL AND TRIM(genre) <> ''
                )
                ORDER BY genre COLLATE NOCASE
                """)
            return rows.compactMap { row in
                let value: String? = row["genre"]
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? nil : trimmed
            }
        }
    }

    public func findOrCreateArtist(name: String, sortName: String) throws -> Artist {
        try dbQueue.write { db in
            if let existing = try Artist.fetchOne(
                db,
                sql: "SELECT * FROM artist WHERE name = ? COLLATE NOCASE",
                arguments: [name])
            {
                return existing
            }
            var artist = Artist(id: nil, name: name, sortName: sortName, syncID: UUID().uuidString)
            try artist.insert(db)
            return artist
        }
    }

    /// Owner-editable title/artist/album correction (real report: an imported
    /// file's own embedded tags were wrong — "Calming Nature 4k" tagged with
    /// two different, both-incorrect artist names across two duplicate
    /// imports). Mirrors the "Change Artwork" pattern: a per-track fix, never
    /// mutating the shared `album` row other tracks in the same album/folder
    /// import batch also point to.
    ///
    /// `artistName: nil` leaves the track's artist untouched; an
    /// empty/whitespace-only name clears it. `albumTitle` follows the same
    /// convention: `nil` leaves the album untouched, an empty string detaches
    /// the track from its album (shown as Unknown Album), and a non-empty
    /// title moves only this track to the matching album in its source — or
    /// creates that album when it does not exist yet.
    public func updateTrackMetadata(
        trackId: Int64, title: String, artistName: String?, albumTitle: String? = nil
    ) throws {
        var resolvedArtistId: Int64??
        var resolvedArtistName: String?
        if let artistName {
            if let normalized = ArtistNamePolicy.normalize(artistName) {
                let artist = try findOrCreateArtist(
                    name: normalized, sortName: ArtistNamePolicy.sortName(for: normalized))
                resolvedArtistId = .some(artist.id)
                resolvedArtistName = normalized
            } else {
                resolvedArtistId = .some(nil)
            }
        }
        try dbQueue.write { db in
            guard var track = try Track.fetchOne(db, key: trackId) else { return }
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTitle.isEmpty { track.title = trimmedTitle }
            if let resolvedArtistId { track.artistId = resolvedArtistId }
            if let albumTitle {
                let trimmedAlbum = albumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedAlbum.isEmpty {
                    track.albumId = nil
                } else if let existing = try Album.fetchOne(
                    db,
                    sql: """
                        SELECT * FROM album
                        WHERE sourceId = ? AND title = ? COLLATE NOCASE
                        LIMIT 1
                        """,
                    arguments: [track.sourceId, trimmedAlbum])
                {
                    track.albumId = existing.id
                } else {
                    let effectiveArtistId: Int64? = {
                        if let resolvedArtistId { return resolvedArtistId }
                        return track.artistId
                    }()
                    let effectiveArtistName: String? = resolvedArtistName
                        ?? effectiveArtistId.flatMap { id in
                            (try? Artist.fetchOne(db, key: id))?.name
                        }
                    var album = Album(
                        id: nil, sourceId: track.sourceId, title: trimmedAlbum,
                        artist: effectiveArtistName, artistId: effectiveArtistId,
                        albumArtist: effectiveArtistName, genre: nil, year: nil,
                        artworkId: nil)
                    try album.insert(db)
                    track.albumId = album.id
                }
            }
            try track.update(db)
            try TrackIdentityStore.rebuild(trackId: trackId, db: db)
            // FTS is a separate materialized copy of title/artist/album.
            // Without this, Find keeps returning the track for its old names
            // even though the list rows have already changed.
            try Self.refreshSearchIndex(trackID: trackId, db: db)
        }
    }

    /// A byte-size + duration match against every already-ingested track —
    /// the cheap composite key that catches an exact byte-identical file
    /// re-imported from a second folder (real report: "same track in two
    /// different [local folders]... shows up twice") without reading/hashing
    /// the whole file again. Duration is compared with a small tolerance
    /// (float precision, not exact re-encodes — a genuinely different
    /// encode of the same song has a different byte size anyway, so this
    /// deliberately does NOT try to catch that case).
    public func findExistingTrackId(sizeBytes: Int64, durationSec: Double) throws -> Int64? {
        try dbQueue.read { db in
            try Int64.fetchOne(
                db,
                sql: """
                    SELECT t.id FROM track t JOIN asset a ON a.trackId = t.id
                    WHERE a.sizeBytes = ? AND ABS(t.durationSec - ?) < 0.75
                    LIMIT 1
                    """,
                arguments: [sizeBytes, durationSec])
        }
    }

    /// Content-identity match for a local file whose metadata duration is
    /// missing or slightly different from the already-ingested copy.
    public func findExistingTrackId(sizeBytes: Int64, contentSampleHash: String) throws -> Int64? {
        try dbQueue.read { db in
            try Int64.fetchOne(
                db,
                sql: """
                    SELECT t.id FROM track t JOIN asset a ON a.trackId = t.id
                    WHERE a.kind = 'localRef' AND a.sizeBytes = ?
                      AND a.contentSampleHash = ?
                    LIMIT 1
                    """,
                arguments: [sizeBytes, contentSampleHash])
        }
    }

    /// Local assets that predate the content-fingerprint column. Returned in
    /// id order so a bounded background backfill resumes where it left off.
    public func localFingerprintCandidates(limit: Int = 200) throws -> [LocalFingerprintCandidate] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT id, bookmark, relPath, remoteURL FROM asset
                WHERE kind = 'localRef' AND contentSampleHash IS NULL
                ORDER BY id LIMIT ?
                """, arguments: [limit]).map {
                    LocalFingerprintCandidate(
                        assetId: $0["id"], bookmark: $0["bookmark"],
                        relPath: $0["relPath"], remoteURL: $0["remoteURL"])
                }
        }
    }

    public func applyContentFingerprints(
        _ values: [(assetId: Int64, hash: String, sizeBytes: Int64)]
    ) throws {
        guard !values.isEmpty else { return }
        try dbQueue.write { db in
            for value in values {
                try db.execute(sql: """
                    UPDATE asset SET contentSampleHash = ?,
                        sizeBytes = COALESCE(sizeBytes, ?)
                    WHERE id = ?
                    """, arguments: [value.hash, value.sizeBytes, value.assetId])
            }
        }
    }

    /// Merges one duplicate group chosen by the Tools scanner, moving
    /// favorites/history/playlist rows onto the chosen survivor instead of
    /// deleting them with the loser.
    @discardableResult
    public func mergeDuplicateTracks(trackIDs: [Int64]) throws -> Int {
        try dbQueue.write { db in
            let unique = Array(Set(trackIDs))
            guard unique.count > 1 else { return 0 }
            let survivor = try TrackMerger.chooseSurvivor(db: db, tracks: unique)
            let losers = unique.filter { $0 != survivor }
            guard !losers.isEmpty else { return 0 }
            try TrackMerger.mergeGroup(db: db, survivor: survivor, losers: losers)
            try Self.refreshSearchIndex(trackID: survivor, db: db)
            return losers.count
        }
    }

    public func consolidateLocalDuplicates() throws -> (groupsMerged: Int, tracksRemoved: Int) {
        try dbQueue.write { db in
            let report = try LocalTrackConsolidator.run(db: db)
            return (report.groupsMerged, report.tracksRemoved)
        }
    }

    /// Old source ids whose Keychain credentials should be removed after v53
    /// merged their source rows into a canonical one.
    public func mergedSourceAudit() throws -> [(oldSourceId: Int64, kind: SourceKind)] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT oldSourceId, kind FROM merged_source")
                .compactMap { row -> (oldSourceId: Int64, kind: SourceKind)? in
                    let kindRaw: String = row["kind"]
                    let oldSourceId: Int64 = row["oldSourceId"]
                    guard let kind = SourceKind(rawValue: kindRaw) else { return nil }
                    return (oldSourceId, kind)
                }
        }
    }

    public func clearMergedSourceAudit() throws {
        try dbQueue.write { db in try db.execute(sql: "DELETE FROM merged_source") }
    }

    public func fillAlbumMetadataIfEmpty(
        id: Int64,
        artistId: Int64?,
        albumArtist: String?,
        genre: String?,
        year: Int?
    ) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: """
                    UPDATE album
                    SET artistId = COALESCE(artistId, ?),
                        artist = COALESCE(artist, ?),
                        albumArtist = COALESCE(albumArtist, ?),
                        genre = COALESCE(genre, ?),
                        year = COALESCE(year, ?)
                    WHERE id = ?
                    """,
                arguments: [artistId, albumArtist, albumArtist, genre, year, id])
            let trackIDs = try Int64.fetchAll(
                db,
                sql: "SELECT id FROM track WHERE albumId = ?",
                arguments: [id])
            for trackID in trackIDs {
                try self.refreshSearchIndex(trackID: trackID, db: db)
            }
        }
    }

    @discardableResult
    public func insertTrack(_ track: Track) throws -> Track {
        try dbQueue.write { db in
            var t = track
            try t.insert(db)
            if let id = t.id { try TrackIdentityStore.rebuild(trackId: id, db: db) }
            try self.refreshSearchIndex(trackID: t.id, db: db)
            return t
        }
    }

    @discardableResult
    public func insertAsset(_ asset: Asset) throws -> Asset {
        try dbQueue.write { db in
            var a = asset
            try a.insert(db)
            try self.refreshSearchIndex(trackID: a.trackId, db: db)
            return a
        }
    }

    /// Rewrites only the remote asset row of `trackID` (refreshed locator/size); throws when it has none.
    public func updateRemoteAssetURL(trackID: Int64, remoteURL: URL, sizeBytes: Int64?) throws {
        try dbQueue.write { db in
            guard var asset = try Asset.filter(Column("trackId") == trackID).fetchOne(db),
                  asset.kind == .remote else { throw LibraryStoreError.assetNotFound(trackID) }
            asset.remoteURL = remoteURL.absoluteString
            asset.sizeBytes = sizeBytes ?? asset.sizeBytes
            try asset.update(db)
        }
    }

    public func tracks(forSource sourceId: Int64) throws -> [TrackRow] {
        try dbQueue.read { db in
            let tracks = try Track.filter(Column("sourceId") == sourceId)
                .order(Column("sortKey"))
                .fetchAll(db)
            return try tracks.map { try self.hydrate($0, db: db) }
        }
    }

    public func allTrackRows() throws -> [TrackRow] {
        try dbQueue.read { db in
            try self.hydrateAll(Track.order(Column("sortKey")).fetchAll(db), db: db)
        }
    }

    public func smartPlaylistRows(_ playlist: SmartPlaylist) throws -> [TrackRow] {
        let query = playlist.compiledQuery()
        return try dbQueue.read { db in
            try self.hydrateAll(Track.fetchAll(db, sql: query.sql, arguments: query.arguments), db: db)
        }
    }

    @discardableResult
    public func applyTagEditPlan(_ plan: TagEdit.Plan) throws -> Int {
        guard plan.canApply else { return 0 }
        return try dbQueue.write { db in
            var applied = 0
            for operation in plan.operations {
                guard var track = try Track.fetchOne(db, key: operation.trackID) else { continue }
                var album = try track.albumId.flatMap { try Album.fetchOne(db, key: $0) }
                var changed = false
                var albumChanged = false

                for change in operation.changes {
                    switch change.field {
                    case .title:
                        if let value = change.after?.textValue {
                            track.title = value
                            changed = true
                        }
                    case .artist:
                        if let value = change.after?.textValue {
                            track.artistId = try self.artistID(for: value, db: db)
                        } else {
                            track.artistId = nil
                        }
                        changed = true
                    case .albumTitle:
                        if album != nil {
                            album?.title = change.after?.textValue ?? ""
                            albumChanged = true
                        }
                    case .albumArtist:
                        if album != nil {
                            album?.albumArtist = change.after?.textValue
                            album?.artist = change.after?.textValue
                            album?.artistId = try change.after?.textValue.flatMap { try self.artistID(for: $0, db: db) }
                            albumChanged = true
                        }
                    case .genre:
                        track.genre = change.after?.textValue
                        changed = true
                    case .composer:
                        track.composer = change.after?.textValue
                        changed = true
                    case .trackNumber:
                        track.trackNo = change.after?.integerValue
                        if let trackNo = track.trackNo {
                            track.sortKey = String(format: "%04d", trackNo)
                        }
                        changed = true
                    case .discNumber:
                        track.discNo = change.after?.integerValue
                        changed = true
                    case .year:
                        if album != nil {
                            album?.year = change.after?.integerValue
                            albumChanged = true
                        }
                    }
                }

                if changed {
                    try track.update(db)
                    if let id = track.id { try TrackIdentityStore.rebuild(trackId: id, db: db) }
                }
                if albumChanged, let album {
                    try album.update(db)
                    let albumTrackIDs = try Int64.fetchAll(db, sql: "SELECT id FROM track WHERE albumId = ?", arguments: [album.id])
                    for id in albumTrackIDs { try TrackIdentityStore.rebuild(trackId: id, db: db) }
                }
                if changed || albumChanged {
                    try self.refreshSearchIndex(trackID: track.id, db: db)
                    applied += 1
                }
            }
            return applied
        }
    }

    public func trackRow(id: Int64) throws -> TrackRow? {
        try dbQueue.read { db in
            guard let t = try Track.fetchOne(db, key: id) else { return nil }
            return try self.hydrate(t, db: db)
        }
    }

    /// Resolves a track by its stable `syncID` (used after reinstall
    /// resync when rowids have changed — G6).
    public func trackRow(syncID: String) throws -> TrackRow? {
        try dbQueue.read { db in
            guard let t = try Track.filter(Column("syncID") == syncID).fetchOne(db) else {
                return nil
            }
            return try self.hydrate(t, db: db)
        }
    }

    // MARK: - Genres

    /// The library's genres with at least `minimumTracks` tracks, A to Z
    /// (the Listen tab's genre tags). Reads the track_on_genre index only.
    public func genres(minimumTracks: Int = 3) throws -> [String] {
        let names = try dbQueue.read { db in
            try String.fetchAll(db, sql: """
                SELECT genre FROM track
                WHERE genre IS NOT NULL AND genre != ''
                GROUP BY genre HAVING COUNT(*) >= ?
                """, arguments: [minimumTracks])
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: - Search (FTS5)

    public func search(_ query: String) throws -> [TrackRow] {
        guard let expression = SearchQueryBuilder.matchExpression(for: query) else { return [] }
        return try dbQueue.read { db in
            let sql = """
            SELECT track.* FROM track
            JOIN track_fts ON track_fts.rowid = track.id
            WHERE track_fts MATCH ?
            ORDER BY rank, track.sortKey
            LIMIT 200
            """
            let tracks = try Track.fetchAll(db, sql: sql, arguments: [expression])
            return try tracks.map { try self.hydrate($0, db: db) }
        }
    }

}

public enum LibraryStoreError: Error, Equatable {
    case assetNotFound(Int64)
}

extension LibraryStore {
    /// Atomically gets or creates the one canonical library track for the asset's source-scoped
    /// remote identity, refreshing the locator in place on a match. See `RemoteTrackIdentity`.
    public func upsertRemoteTrack(sourceID: Int64, track: Track, asset: Asset,
                                  pathIsDurable: Bool = false) throws -> (trackID: Int64, created: Bool) {
        try dbQueue.write { db in
            let outcome = try RemoteTrackUpsert.upsert(db: db, sourceID: sourceID, track: track,
                                                       asset: asset, pathIsDurable: pathIsDurable)
            try self.refreshSearchIndex(trackID: outcome.trackID, db: db)
            return (outcome.trackID, outcome.created)
        }
    }

    /// Automatic maintenance pass (also run by migration v50): idempotent duplicate consolidation.
    @discardableResult
    public func consolidateRemoteDuplicates() throws -> RemoteTrackConsolidator.Report {
        try dbQueue.write { db in try RemoteTrackConsolidator.run(db: db) }
    }
}
