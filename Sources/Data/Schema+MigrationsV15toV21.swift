import Foundation
import GRDB

// MARK: - Migrations v15-v26

extension Schema {
    static func registerV15toV21(_ migrator: inout DatabaseMigrator, upTo target: String?) {
        if shouldRegister("v15", upTo: target) {
            migrator.registerMigration("v15") { db in
                // Watch rearchitecture §8.1: the phone owns *desired download roots* and the
                // jobs that satisfy them. The v12 `watchTransfer` table cannot represent roots,
                // reference counts, retry attempts, or the watch's reported manifest, so this is
                // a fresh set of tables. The old tables stay until the Phase 6 cutover.
                try db.create(table: "watchDownloadRoot") { t in
                    t.column("rootID", .text).primaryKey()
                    t.column("kind", .text).notNull()
                    t.column("sourceID", .text).notNull()
                    t.column("title", .text).notNull().defaults(to: "")
                    t.column("desiredTrackIDs", .text).notNull()   // JSON array of watch track IDs
                    t.column("phoneRevision", .integer).notNull()
                    t.column("createdAt", .datetime).notNull()
                }
                try db.create(table: "watchDownloadJob") { t in
                    t.column("requestID", .text).primaryKey()
                    t.column("trackID", .text).notNull()
                    t.column("rootIDs", .text).notNull()           // JSON array
                    t.column("priority", .integer).notNull().defaults(to: 2)
                    t.column("state", .text).notNull()
                    t.column("failureClass", .text)
                    t.column("attempt", .integer).notNull().defaults(to: 0)
                    t.column("nextAttemptAt", .datetime)
                    t.column("expectedBytes", .integer)
                    t.column("expectedSHA256", .text)
                    t.column("errorCode", .text)
                    t.column("message", .text)
                    t.column("createdAt", .datetime).notNull()
                    t.column("updatedAt", .datetime).notNull()
                }
                try db.create(indexOn: "watchDownloadJob", columns: ["trackID"])
                try db.create(indexOn: "watchDownloadJob", columns: ["state"])
                // The watch's last reported installed truth (§1.6, second authority).
                try db.create(table: "watchDownloadManifestEntry") { t in
                    t.column("trackID", .text).primaryKey()
                    t.column("bytes", .integer).notNull()
                    t.column("manifestID", .text).notNull()
                    t.column("reportedAt", .datetime).notNull()
                }
                // Single-row monotonic revision for setDownloadRoots / removeAssets.
                try db.create(table: "watchDownloadRevision") { t in
                    t.column("id", .integer).primaryKey()
                    t.column("value", .integer).notNull()
                }
                try db.execute(sql: "INSERT INTO watchDownloadRevision (id, value) VALUES (1, 0)")
            }
        }

        if shouldRegister("v16", upTo: target) {
            migrator.registerMigration("v16") { db in
                // Watch rearchitecture Phase 8 (P3/P4): a desired-download root can be paused from
                // the iPhone. Pause is durable — a relaunch must not silently resume transfers the
                // owner stopped. Existing rows default to not paused, which is what they did before.
                try db.alter(table: "watchDownloadRoot") { t in
                    t.add(column: "paused", .boolean).notNull().defaults(to: false)
                }
            }
        }

        if shouldRegister("v17", upTo: target) {
            migrator.registerMigration("v17") { db in
                // Watch rearchitecture Phase 10 (§12): the pre-cutover watch transfer pipeline
                // is deleted. `watchTransfer` / `watchManifest` (v12) were superseded by the
                // v15 `watchDownloadRoot` / `watchDownloadJob` / `watchDownloadManifestEntry`
                // tables at the Phase 6 cutover and have had no reader or writer since. Drop
                // them so no legacy schema remains.
                try db.execute(sql: "DROP TABLE IF EXISTS watchTransfer")
                try db.execute(sql: "DROP TABLE IF EXISTS watchManifest")
            }
        }

        if shouldRegister("v18", upTo: target) {
            migrator.registerMigration("v18") { db in
                try DiscoveryMigrations.v18(db)
            }
        }

        if shouldRegister("v19", upTo: target) {
            migrator.registerMigration("v19") { db in
                try DiscoveryMigrations.v19(db)
            }
        }

        if shouldRegister("v20", upTo: target) {
            migrator.registerMigration("v20") { db in
                try DiscoveryMigrations.v20(db)
            }
        }

        if shouldRegister("v21", upTo: target) {
            migrator.registerMigration("v21") { db in
                // Album- and source-level custom artwork (mirrors the v5 track-level
                // `custom_artwork` table). Lets a user set one image for a whole
                // album or source, not just individual tracks. `syncID` is carried
                // for identity parity, but is not used by the app's local sync paths,
                // matching `custom_artwork`'s own current (unwired) syncID column.
                try db.create(table: "custom_artwork_album") { t in
                    t.column("albumId", .integer).notNull().unique()
                        .references("album", onDelete: .cascade)
                    t.column("artworkId", .text).notNull()
                    t.column("syncID", .text)
                }
                try db.create(indexOn: "custom_artwork_album", columns: ["syncID"], options: .unique)

                try db.create(table: "custom_artwork_source") { t in
                    t.column("sourceId", .integer).notNull().unique()
                        .references("source", onDelete: .cascade)
                    t.column("artworkId", .text).notNull()
                    t.column("syncID", .text)
                }
                try db.create(indexOn: "custom_artwork_source", columns: ["syncID"], options: .unique)
            }
        }

        if shouldRegister("v22", upTo: target) {
            migrator.registerMigration("v22") { db in
                // Real, persisted re-resolution reference for a `.remote` asset —
                // previously only the once-resolved `remoteURL` (and possibly
                // stale/expired) survived a save; the provider-native node
                // id/path a `RemoteLibraryProvider.resolve(node:)` call needs was
                // discarded entirely (docs/plans/remote-sparse-indexing.md,
                // "Prerequisite"/Phase 0 investigation). Without this, "Make
                // Offline"/"Download" silently used dead credentials/links for
                // every provider except Subsonic once reached outside a live
                // browse session — a real, separate bug this column fixes
                // alongside the field's other future use (sparse remote
                // indexing).
                try db.alter(table: "asset") { t in
                    t.add(column: "remoteNodeID", .text)
                    t.add(column: "remoteNodePath", .text)
                }
            }
        }

        if shouldRegister("v23", upTo: target) {
            migrator.registerMigration("v23") { db in
                // Transition Lab persistence
                // (docs/plans/UNIFIED_TONEARM_MY_MUSIC_TRANSITION_LAB_HANDOFF.md
                // §15) — deliberately separate from `discovery_track_analysis`
                // (bounded, up-to-60s-midpoint Discovery analysis) since this is
                // a full-song `PortableAnalysisV1` payload from
                // `ParsoAudioAnalysis.FullAnalysis`, a different schema/
                // algorithm entirely.
                try db.create(table: "transition_full_analysis") { t in
                    t.autoIncrementedPrimaryKey("id")
                    t.column("trackId", .integer).notNull()
                        .references("track", onDelete: .cascade)
                    t.column("assetId", .integer).notNull()
                        .references("asset", onDelete: .cascade)
                    t.column("assetRevision", .integer).notNull()
                    t.column("schemaVersion", .integer).notNull()
                    t.column("algorithmID", .text).notNull()
                    // The Codable `PortableAnalysisV1` JSON payload, as-is —
                    // its own `init(from:)` already rejects a schema/
                    // algorithm-ID mismatch or an out-of-range value, so a
                    // decode failure on read is the "stale, re-analyze"
                    // signal for free (no separate validity column needed).
                    t.column("payload", .blob).notNull()
                    t.column("completedAt", .datetime).notNull()
                }
                try db.create(
                    indexOn: "transition_full_analysis", columns: ["trackId"], options: .unique)

                // One row per prepared (or attempted) transition between two
                // adjacent tracks in a specific playlist — "status" lets Set
                // Practice show prepared/needs-work per edge without
                // re-running TransitionPlanner every time the screen opens.
                try db.create(table: "transition_playlist_edge") { t in
                    t.autoIncrementedPrimaryKey("id")
                    t.column("playlistId", .integer).notNull()
                        .references("playlist", onDelete: .cascade)
                    t.column("outgoingTrackId", .integer).notNull()
                        .references("track", onDelete: .cascade)
                    t.column("incomingTrackId", .integer).notNull()
                        .references("track", onDelete: .cascade)
                    t.column("outgoingRevision", .integer).notNull()
                    t.column("incomingRevision", .integer).notNull()
                    // The Codable `AudioTransitionProposal` the user picked/
                    // last previewed for this edge — nil-able because an
                    // edge can exist in "needsWork" status with no proposal
                    // yet chosen (e.g. TransitionPlanner returned no
                    // candidates for this pair).
                    t.column("proposalPayload", .blob)
                    t.column("status", .text).notNull()
                    t.column("updatedAt", .datetime).notNull()
                }
                try db.create(
                    indexOn: "transition_playlist_edge",
                    columns: ["playlistId", "outgoingTrackId", "incomingTrackId"], options: .unique)
            }
        }

        if shouldRegister("v24", upTo: target) {
            migrator.registerMigration("v24") { db in
                // Real report: "none of the Jamendo artwork is loading" — a
                // genuinely-imported `.remote` asset (Jamendo, or any future
                // provider) had nowhere to remember its real, public,
                // non-authenticated cover URL (Jamendo's `album_image`), so
                // it always fell through to embedded-tag/iTunes-search
                // fallbacks that usually miss for obscure CC tracks.
                // Deliberately separate from `remoteNodeID`/`remoteNodePath`
                // (v22, re-resolves an authenticated node) and from
                // `Asset.transientArtwork` (never persisted, because MOST
                // provider artwork needs auth headers/expiring URLs) — this
                // column is only ever populated with a URL already known to
                // be stable and public.
                try db.alter(table: "asset") { t in
                    t.add(column: "persistedArtworkURL", .text)
                }
            }
        }

        if shouldRegister("v25", upTo: target) {
            migrator.registerMigration("v25") { db in
                // docs/plans/macos-app-cloud-sync-plan.md §4.1 — these two
                // tables are the deliberate exception to
                // `DiscoveryMigrations.swift`'s "all discovery tables are
                // device-local" header comment: unlike the other eight
                // (jobs, checkpoints, asset state — device-specific
                // scratch/queue state with no meaning on another device),
                // these two hold indexing *outcomes*, which are exactly
                // what should carry across a user's own devices so a Mac
                // (more CPU, no thermal throttling) can index a large
                // library and have the phone see the results without
                // re-processing the audio itself. Existing rows get `NULL`
                // syncID, backfilled lazily the same way the v7
                // syncedTables migration's own synced types are — a UUID
                // generated the first time a row is actually mapped for
                // sync, not eagerly here.
                try db.alter(table: "discovery_embedding") { t in
                    t.add(column: "syncID", .text)
                }
                try db.create(indexOn: "discovery_embedding", columns: ["syncID"], options: .unique)

                try db.alter(table: "discovery_track_analysis") { t in
                    t.add(column: "syncID", .text)
                }
                try db.create(
                    indexOn: "discovery_track_analysis", columns: ["syncID"], options: .unique)
            }
        }

        if shouldRegister("v26", upTo: target) {
            migrator.registerMigration("v26") { db in
                // Crate is a virtual DJ grouping. Storing membership on the
                // playlist keeps it on the existing synced Playlist record
                // instead of introducing a second unsynced graph.
                try db.alter(table: "playlist") { t in
                    t.add(column: "isInCrate", .boolean).notNull().defaults(to: false)
                }
            }
        }

        if shouldRegister("v27", upTo: target) {
            migrator.registerMigration("v27") { db in
                try db.create(table: "dj_track_prep") { t in
                    t.column("trackId", .integer).primaryKey().references("track", onDelete: .cascade)
                    t.column("hotCuesJSON", .text).notNull().defaults(to: "{}")
                    t.column("cuePointSeconds", .double)
                    t.column("loopInSeconds", .double)
                    t.column("loopOutSeconds", .double)
                    t.column("hotCuesUpdatedAt", .datetime)
                    t.column("analysisPayload", .blob)
                    t.column("analysisAlgorithm", .text)
                    t.column("analysisPayloadVersion", .integer)
                    t.column("sourceSampleRate", .double)
                    t.column("sourceFrameCount", .integer)
                    t.column("bpm", .double)
                    t.column("camelotKey", .text)
                    t.column("analysisUpdatedAt", .datetime)
                    t.column("syncID", .text).unique()
                    t.check(sql: "(loopInSeconds IS NULL) = (loopOutSeconds IS NULL) AND (loopInSeconds IS NULL OR loopOutSeconds > loopInSeconds)")
                }
            }
        }

        if shouldRegister("v28", upTo: target) {
            migrator.registerMigration("v28") { db in
                try db.create(table: "track_identity") { t in
                    t.column("trackId", .integer).notNull().references("track", onDelete: .cascade)
                    t.column("strength", .text).notNull()
                    t.column("keyHash", .text).notNull()
                    t.primaryKey(["trackId", "strength"])
                }
                try db.create(indexOn: "track_identity", columns: ["keyHash"])
            }
        }

        if shouldRegister("v29", upTo: target) {
            migrator.registerMigration("v29") { db in
                try db.create(table: "sync_pending_record") { t in
                    t.column("recordName", .text).primaryKey()
                    t.column("recordType", .text).notNull()
                    t.column("payload", .blob).notNull()
                    t.column("trackKeys", .text).notNull().defaults(to: "[]")
                    t.column("receivedAt", .datetime).notNull()
                    t.column("attempts", .integer).notNull().defaults(to: 0)
                }
            }
        }

        if shouldRegister("v30", upTo: target) {
            migrator.registerMigration("v30") { db in
                // v27 shipped the basic marking/analysis cache. These
                // overrides belong to the same track-prep record, but land in
                // a new migration so already-installed v29 stores upgrade
                // without rewriting a completed migration.
                try db.alter(table: "dj_track_prep") { t in
                    t.add(column: "bpmOverride", .double)
                    t.add(column: "firstBeatOverride", .double)
                    t.add(column: "keyShiftSemitones", .integer).notNull().defaults(to: 0)
                }

                // v28 created the identity table; v30 also backfills rows
                // imported before identity keys existed. This is synchronous
                // launch migration work, not an invisible background job.
                let tracks = try Track.fetchAll(db)
                for track in tracks {
                    let asset = try Asset.filter(Column("trackId") == track.id).fetchOne(db)
                    let source = try Source.fetchOne(db, key: track.sourceId)
                    let artist = try track.artistId.flatMap { try Artist.fetchOne(db, key: $0) }?.name
                    let album = try track.albumId.flatMap { try Album.fetchOne(db, key: $0) }?.title
                    for key in TrackIdentity.keys(track: track, asset: asset, source: source,
                                                  artist: artist, album: album) {
                        try db.execute(sql: """
                            INSERT OR REPLACE INTO track_identity (trackId, strength, keyHash)
                            VALUES (?, ?, ?)
                            """, arguments: [track.id, key.strength.rawValue, key.value])
                    }
                }
            }
        }

        if shouldRegister("v31", upTo: target) {
            migrator.registerMigration("v31") { db in
                try db.create(table: "playlist_mix") { t in
                    t.column("playlistId", .integer).primaryKey()
                        .references("playlist", onDelete: .cascade)
                    t.column("shape", .text).notNull().defaults(to: "risingBPM")
                    t.column("seed", .integer).notNull().defaults(to: 0)
                    t.column("lockedJSON", .blob).notNull().defaults(to: "{}")
                    t.column("transitionOverridesJSON", .blob).notNull().defaults(to: "{}")
                    t.column("updatedAt", .datetime).notNull()
                    t.column("syncID", .text).unique()
                }
            }
        }
        if shouldRegister("v32", upTo: target) {
            migrator.registerMigration("v32") { db in
                try db.alter(table: "watchDownloadJob") { t in
                    t.add(column: "deliveryCompletedAt", .datetime)
                }
            }
        }
        if shouldRegister("v33", upTo: target) {
            migrator.registerMigration("v33") { db in
                // Every track row looks up its asset by track, and the starter merge looks
                // artists up by name: without these, both scanned whole tables per row, so
                // loading a 40k-track library took ~23 s and merging the starter ~1 minute.
                try db.execute(sql: "CREATE INDEX IF NOT EXISTS asset_on_trackId ON asset(trackId)")
                try db.execute(sql: "CREATE INDEX IF NOT EXISTS artist_on_name_nocase ON artist(name COLLATE NOCASE)")
            }
        }
        if shouldRegister("v34", upTo: target) {
            migrator.registerMigration("v34") { db in
                // The Listen tab's genre tags filter by exact genre (and list the
                // library's genres): indexed, not a scan of every track.
                try db.execute(sql: "CREATE INDEX IF NOT EXISTS track_on_genre ON track(genre)")
            }
        }
        if shouldRegister("v35", upTo: target) {
            migrator.registerMigration("v35") { db in
                // Blend catalog lifecycle (unindexed → blendEligible → edgePlanned) with every fact a
                // blend needs, plus concrete edge plans. Seeded with the pinned Starter pack's tracks and
                // supplied plans: the rows themselves are seeded by v36, once their columns exist.
                try db.create(table: "blend_catalog_track") { t in
                    t.column("catalogKey", .text).primaryKey()
                    t.column("packTag", .text).notNull()
                    t.column("state", .text).notNull().defaults(to: "unindexed")
                    t.column("durationSeconds", .double)
                    t.column("bpm", .double)
                    t.column("beatPeriod", .double)
                    t.column("beatPhase", .double)
                    t.column("rmsDB", .double)
                    t.column("updatedAt", .datetime).notNull()
                }
                try db.create(table: "blend_catalog_edge") { t in
                    t.column("fromKey", .text).notNull()
                    t.column("toKey", .text).notNull()
                    t.column("packTag", .text).notNull()
                    t.column("planJSON", .blob).notNull()
                    t.primaryKey(["fromKey", "toKey"])
                }
            }
        }
        if shouldRegister("v36", upTo: target) {
            migrator.registerMigration("v36") { db in
                // Selection facts for new / Keep Playing edges: genre, optional subgenre, Camelot key,
                // source identity and analysis provenance. Older rows keep NULLs and stay unselectable.
                for column in ["genre", "subgenre", "camelotKey", "sourceURL", "analysisVersion"] {
                    try db.alter(table: "blend_catalog_track") { $0.add(column: column, .text) }
                }
            }
        }
        if shouldRegister("v37", upTo: target) {
            migrator.registerMigration("v37") { db in
                // Durable provider/catalog identity, kept apart from the local key and the pack tag.
                // Seeding lives here (not in v36) so every column it writes exists; existing rows keep
                // their grid, loudness and state while canonical fields are refreshed.
                // Seeding moved to v38, which adds the durable source columns the seed now writes.
                try db.alter(table: "blend_catalog_track") { $0.add(column: "catalogID", .text) }
            }
        }
        if shouldRegister("v38", upTo: target) {
            migrator.registerMigration("v38") { db in
                // Explicit durable audio source: a Starter Release asset, or Jamendo provider + stable track
                // ID with a refreshable cached URL. `sourceURL` stays for old readers but is no identity.
                try db.alter(table: "blend_catalog_track") { t in
                    t.add(column: "sourceKind", .text)
                    t.add(column: "providerTrackID", .text)
                    t.add(column: "cachedURL", .text)
                    t.add(column: "cachedURLExpiry", .datetime)
                }
                try LibraryStore.backfillCatalogSources(db)
            }
        }
        if shouldRegister("v39", upTo: target) {
            migrator.registerMigration("v39") { db in
                try DiscoveryMigrations.v39(db)
            }
        }
        if shouldRegister("v40", upTo: target) {
            migrator.registerMigration("v40") { db in
                try DiscoveryMigrations.v40(db)
            }
        }
        if shouldRegister("v41", upTo: target) {
            migrator.registerMigration("v41") { db in
                // Repairs rows v38 left with providerTrackID == "" instead of nil (real report:
                // see LibraryStore.repairEmptyProviderTrackIDs' doc comment).
                try LibraryStore.repairEmptyProviderTrackIDs(db)
            }
        }
        if shouldRegister("v42", upTo: target) {
            migrator.registerMigration("v42") { db in
                // Real report: a Google Drive track with an extensionless cached file played
                // fine on first stream but failed on the second, cached-file play —
                // `AVURLAsset` had no extension or MIME hint to infer the format from. This
                // persists the provider's own MIME type (`RemoteNode.contentType`) alongside
                // the re-resolution reference added in v22, so a cached-file replay can give
                // AVFoundation an explicit format hint instead of guessing from the URL.
                try db.alter(table: "asset") { t in
                    t.add(column: "remoteContentType", .text)
                }
            }
        }
        if shouldRegister("v43", upTo: target) {
            migrator.registerMigration("v43") { db in
                // `discovery_transition_profile` (v40) and everything that wrote to it
                // (BoundedIndexWorker.persistTransitionProfileBestEffort, two extra
                // FullAnalysis.run calls per track for a head/tail window) fed
                // ProfileTransitionPlanner/DropAwareEdgePlanner, confirmed to have zero
                // production callers on either the write or read side — indexing now
                // computes only bpm/beatgrid/key/energy (LeanAnalysis) and this table,
                // and everything that wrote it, is removed entirely.
                try db.execute(sql: "DROP TABLE discovery_transition_profile")
            }
        }
        if shouldRegister("v44", upTo: target) {
            migrator.registerMigration("v44") { db in
                // dj_track_prep (v27/v30): of its 17 non-key columns, only bpm, camelotKey,
                // bpmOverride (read by djLoadTrackInfo), syncID and analysisUpdatedAt (sync
                // bookkeeping) have any reader anywhere — the DJ console that wrote hot cues,
                // loops, and a full analysis-payload blob into the other 13 is gone. A plain
                // `ALTER TABLE ... DROP COLUMN` can't remove loopInSeconds/loopOutSeconds:
                // SQLite refuses to drop a column its own CHECK constraint (v27) references.
                // Rebuild the table instead — the standard SQLite-recommended shape for a
                // schema change `DROP COLUMN` itself can't make (default `foreignKeyChecks:
                // .deferred` disables FK enforcement for this migration's body, same as SQLite's
                // own documented 12-step table-rebuild procedure, then re-verifies at the end).
                try db.create(table: "dj_track_prep_v44") { t in
                    t.column("trackId", .integer).primaryKey().references("track", onDelete: .cascade)
                    t.column("bpm", .double)
                    t.column("camelotKey", .text)
                    t.column("analysisUpdatedAt", .datetime)
                    t.column("syncID", .text).unique()
                    t.column("bpmOverride", .double)
                }
                try db.execute(sql: """
                    INSERT INTO dj_track_prep_v44 (trackId, bpm, camelotKey, analysisUpdatedAt, syncID, bpmOverride)
                    SELECT trackId, bpm, camelotKey, analysisUpdatedAt, syncID, bpmOverride FROM dj_track_prep
                    """)
                try db.drop(table: "dj_track_prep")
                try db.rename(table: "dj_track_prep_v44", to: "dj_track_prep")
            }
        }
        if shouldRegister("v45", upTo: target) {
            migrator.registerMigration("v45") { db in
                // Remembers the last folder browsed in a remote source (Settings > Music
                // Libraries > a source), so reopening it returns there instead of always
                // restarting at the root. `RemoteNode.path` is already the provider's own
                // real, permanent item ID for every cloud-drive/Subsonic/Jellyfin/Plex/IA
                // provider (e.g. "folder/<driveFolderID>"), so persisting it is durable.
                try db.alter(table: "source") { t in
                    t.add(column: "lastBrowsedPath", .text)
                }
            }
        }
        if shouldRegister("v46", upTo: target) {
            migrator.registerMigration("v46") { db in
                // Real report (owner's own words): "why would mood EVER return non bpm/
                // camelot tracks: don't we index clap and bpm/camelot at the same time
                // so the tracks either have both or neither? We should not be having
                // some tracks with clap but missing bpm/camelot this breaks our mixing
                // model." Confirmed root cause, already documented as a known gap in
                // BoundedIndexWorker.finalizeEmbedding's own doc comment: the embedding
                // commit (discovery_embedding) and the musical-analysis commit
                // (discovery_track_analysis) are two separate transactions, moments
                // apart in the same scheduler tick but still a real window. `indexed`
                // is a single, cheap flag set TRUE only inside
                // BoundedIndexWorker.commitAnalysis's own transaction, the one commit
                // that can see both tables (musical analysis always runs strictly after
                // embedding reaches a terminal state within the same job, per
                // processNextUnit's dispatch guard), and only when discovery_embedding
                // genuinely exists for that track. Deliberately NOT used to gate general
                // CLAP/keyword search (VectorIndex, SearchRepository.eligibleTrackIDs'
                // default) -- only Mood's mix-compatible candidate pool
                // (`requireIndexed`) requires it; an embedding alone is still a
                // perfectly good semantic/keyword match for Discover.
                try db.alter(table: "track") { t in
                    t.add(column: "indexed", .boolean).notNull().defaults(to: false)
                }
                // Backfill the common, already-correct case instantly: a track whose
                // embedding AND analysis both already landed (however the old,
                // non-atomic code got there) is retroactively marked indexed with no
                // re-processing needed.
                try db.execute(sql: """
                    UPDATE track SET indexed = 1 WHERE id IN (
                        SELECT e.trackId FROM discovery_embedding e
                        INNER JOIN discovery_track_analysis a ON a.trackId = e.trackId
                    )
                    """)
                // The genuinely inconsistent case: a job already marked terminal-
                // complete on both stages whose track still lacks one of the two
                // tables -- the exact "stuck half-indexed forever" bug, since nothing
                // else would ever reclaim an already-terminal job. Reset it to a
                // fresh, re-triable state so the scheduler picks it back up under the
                // now-atomic commit path.
                try db.execute(sql: """
                    UPDATE discovery_index_job
                    SET state = 'queued', embeddingStageState = 'pending',
                        musicalAnalysisStageState = 'pending', nextAttemptAt = NULL,
                        attemptCount = 0, leaseToken = NULL, leaseExpiresAt = NULL,
                        errorCode = NULL, errorMessage = NULL, completedWindows = 0, totalWindows = 0
                    WHERE embeddingStageState IN ('complete', 'failed', 'unsupported')
                      AND musicalAnalysisStageState IN ('complete', 'failed', 'unsupported')
                      AND trackId NOT IN (SELECT id FROM track WHERE indexed = 1)
                    """)
            }
        }
        if shouldRegister("v47", upTo: target) {
            migrator.registerMigration("v47") { db in
                // Durable upstream identity for a starter-merged track — (provider,
                // providerTrackID), e.g. ("jamendo", "123456") — never the stream URL, which the
                // shard pipeline can reissue for the same track. LibraryStore.mergeStarterLibrary
                // looks up by this identity, not asset.remoteURL, so a changed URL updates the
                // existing track/asset in place instead of inserting a duplicate.
                try db.create(table: "starter_identity") { t in
                    t.column("provider", .text).notNull()
                    t.column("providerTrackID", .text).notNull()
                    t.column("trackId", .integer).notNull().references("track", onDelete: .cascade)
                    t.column("assetId", .integer).notNull().references("asset", onDelete: .cascade)
                    t.primaryKey(["provider", "providerTrackID"])
                }
            }
        }

        if shouldRegister("v48", upTo: target) {
            migrator.registerMigration("v48") { db in
                // Per-track, temporary "Remove from Jump Back In" dismissal. A track is hidden
                // only while its dismissedAt is newer than its last play_history row.
                try db.create(table: "jump_back_in_dismissal") { t in
                    t.autoIncrementedPrimaryKey("id")
                    t.column("trackId", .integer).notNull().unique().references("track", onDelete: .cascade)
                    t.column("dismissedAt", .datetime).notNull()
                    t.column("syncID", .text)
                }
            }
        }

        if shouldRegister("v49", upTo: target) {
            migrator.registerMigration("v49") { db in
                // Durable "never recommend" identity: a plain snapshot of
                // (sourceKind, remoteNodeID) with deliberately NO foreign key to track/asset, so
                // it survives deleting and re-adding the track (unlike starter_identity).
                try db.create(table: "recommendation_exclusion") { t in
                    t.column("sourceKind", .text).notNull()
                    t.column("remoteNodeID", .text).notNull()
                    t.column("reason", .text).notNull()
                    t.column("excludedAt", .datetime).notNull()
                    t.primaryKey(["sourceKind", "remoteNodeID"])
                }
            }
        }

        if shouldRegister("v50", upTo: target) {
            migrator.registerMigration("v50") { db in
                // Database-enforced "one library track per (sourceId, canonical remote identity)".
                // Deleting the track removes its identity row (cascade).
                try db.create(table: "remote_track_identity") { t in
                    t.column("sourceId", .integer).notNull().references("source", onDelete: .cascade)
                    t.column("identity", .text).notNull()
                    t.column("trackId", .integer).notNull().references("track", onDelete: .cascade)
                    t.primaryKey(["sourceId", "identity"])
                }
                try db.create(indexOn: "remote_track_identity", columns: ["trackId"])
                // Backfill and consolidate existing duplicates atomically with the migration.
                try RemoteTrackConsolidator.run(db: db)
            }
        }

        if shouldRegister("v51", upTo: target) {
            migrator.registerMigration("v51") { db in
                // The bundled Jamendo starter pack (StarterLibrary/mergeStarterLibrary, and
                // everything that wrote to it) is removed entirely -- on-device indexing of the
                // user's own library is the sole source going forward. starter_identity (v47)
                // was this mechanism's own match key (provider+providerTrackID), with no other
                // reader or writer anywhere in the codebase.
                try db.execute(sql: "DROP TABLE starter_identity")
            }
        }

        if shouldRegister("v52", upTo: target) {
            migrator.registerMigration("v52") { db in
                // Folder imports no longer auto-create/populate a playlist (real report: "do not
                // add any of the files shown to a playlist automatically"), so "watch this folder"
                // moves onto Source itself rather than Playlist -- mirrors Playlist's own
                // watch/folderBookmark column types exactly. Additive only: existing folder
                // playlists (and FolderWatchService's existing Playlist-based watch loop) are
                // untouched, so pre-update watched folders keep working unchanged.
                try db.alter(table: "source") { t in
                    // Nullable, no default: `Source.watch` is `Bool?` (see its doc comment) so
                    // every Codable-based row decode from a pre-v52 schema snapshot survives —
                    // a NOT NULL column would reject that same `nil` on every fresh INSERT that
                    // doesn't explicitly set `watch`, which is most of them.
                    t.add(column: "watch", .boolean)
                    t.add(column: "folderBookmark", .blob)
                }
            }
        }
        if shouldRegister("v53", upTo: target) {
            migrator.registerMigration("v53") { db in
                // Content identity for local re-adds (add a file, then add the
                // folder containing it) and the one-time cleanup of sources
                // duplicated by detach/reattach (Google Drive and every other
                // account/endpoint-based provider).
                try db.alter(table: "asset") { t in
                    t.add(column: "contentSampleHash", .text)
                }
                // Audit rows let the app delete the orphaned Keychain item for
                // a source row the migration merges away. The canonical source
                // is the newest one, so its credential is the one kept.
                try db.create(table: "merged_source") { t in
                    t.column("oldSourceId", .integer).primaryKey()
                    t.column("canonicalSourceId", .integer).notNull()
                    t.column("kind", .text).notNull()
                }
                // Merge duplicate remote sources, then the duplicate tracks
                // those sources contained. Local byte-identical files that
                // arrived via different routes are consolidated too.
                try SourceConsolidator.run(db: db)
                try LocalTrackConsolidator.run(db: db)
            }
        }

        if shouldRegister("v54", upTo: target) {
            migrator.registerMigration("v54") { db in
                // A raw bearer token or an older OAuth token response may not
                // carry an account label, leaving two cloud Sources for the
                // same account. Provider-native node IDs are stable and unique
                // per file, so near-total overlap proves the same account even
                // without a label. Disjoint/weakly-overlapping accounts stay
                // separate.
                try SourceConsolidator.runNodeOverlap(db: db)
            }
        }

        if shouldRegister("v55", upTo: target) {
            migrator.registerMigration("v55") { db in
                try DiscoveryMigrations.v55(db)
            }
        }

        if shouldRegister("v56", upTo: target) {
            migrator.registerMigration("v56") { db in
                try DiscoveryMigrations.v56(db)
            }
        }

        if shouldRegister("v57", upTo: target) {
            migrator.registerMigration("v57") { db in
                // Old play_history rows only stored that a play happened. Give
                // them a conservative 30-second credit instead of continuing
                // to treat every play as the track's full duration; otherwise
                // a four-hour mix that was skipped after a few seconds keeps
                // dominating listening time forever.
                try db.alter(table: "play_history") { t in
                    t.add(column: "listenedSeconds", .double)
                        .notNull()
                        .defaults(to: 0)
                }
                try db.execute(sql: """
                    UPDATE play_history
                    SET listenedSeconds = MAX(
                        0,
                        MIN(30.0, COALESCE(
                            (SELECT durationSec FROM track WHERE track.id = play_history.trackId),
                            30.0)))
                    WHERE listenedSeconds = 0
                    """)
            }
        }

        if shouldRegister("v58", upTo: target) {
            migrator.registerMigration("v58") { db in
                // Google Drive moved from the restricted drive.readonly
                // connector to drive.file + Google Picker. Normalize the
                // short-lived Picker-prototype kind, but PRESERVE originalURL:
                // Picker sources keep their selected file IDs there. The old
                // version of this migration nulled every Drive row's
                // originalURL, and a launch-time purge then deleted every
                // Google Drive library with its tracks, albums, playlists and
                // play history. Never turn a schema migration into data loss.
                try db.execute(sql: """
                    UPDATE source
                    SET kind = 'googleDrive'
                    WHERE kind = 'googleDrivePicker'
                    """)
            }
        }

        if shouldRegister("v59", upTo: target) {
            migrator.registerMigration("v59") { db in
                // Best-effort recovery for stores that already ran the
                // destructive v58 body but were not purged yet: rebuild the
                // Picker selection from the Google Drive media URLs stored on
                // each track's asset. A source whose rows were already
                // cascaded away has nothing left to recover.
                let rows = try Row.fetchAll(db, sql: """
                    SELECT s.id AS sourceId, a.remoteURL AS remoteURL
                    FROM source s
                    JOIN track t ON t.sourceId = s.id
                    JOIN asset a ON a.trackId = t.id
                    WHERE s.kind = 'googleDrive'
                      AND (s.originalURL IS NULL OR s.originalURL = '')
                      AND a.remoteURL LIKE '%/drive/v3/files/%'
                    """)
                var idsBySource: [Int64: Set<String>] = [:]
                for row in rows {
                    guard let sourceId: Int64 = row["sourceId"],
                          let raw: String = row["remoteURL"],
                          let url = URL(string: raw) else { continue }
                    let parts = url.pathComponents
                    guard let files = parts.firstIndex(of: "files"),
                          parts.indices.contains(files + 1) else { continue }
                    let id = parts[files + 1].removingPercentEncoding ?? parts[files + 1]
                    guard !id.isEmpty else { continue }
                    idsBySource[sourceId, default: []].insert(id)
                }
                for (sourceId, ids) in idsBySource {
                    let selection = GoogleDrivePickerServerPolicy.selection(ids.sorted())
                    try db.execute(sql: "UPDATE source SET originalURL = ? WHERE id = ?",
                                   arguments: [selection, sourceId])
                }
            }
        }

        if shouldRegister("v60", upTo: target) {
            migrator.registerMigration("v60") { db in
                // The Find "Not interested" blocklist reuses
                // recommendation_exclusion instead of adding a parallel table.
                // These nullable snapshot columns let Settings show a human
                // name for the blocked identity while older, metadata-less
                // exclusions keep working and display their node ID.
                try db.alter(table: "recommendation_exclusion") { t in
                    t.add(column: "displayTitle", .text)
                    t.add(column: "displayArtist", .text)
                    t.add(column: "displayAlbum", .text)
                    t.add(column: "sourceTitle", .text)
                    t.add(column: "artworkURL", .text)
                }
            }
        }

        if shouldRegister("v61", upTo: target) {
            migrator.registerMigration("v61") { db in
                // Repair plays recorded by the early ListeningHistorySession
                // bug: the session wrote the first eligible tick (~1 s) once
                // and never updated that row as the track kept playing, so an
                // hour of listening could display as "0m". Those rows are
                // identifiable by a tiny non-zero credit. Keep the repair
                // conservative (30 s, capped by the real duration) rather than
                // pretending a skipped track was heard in full.
                try db.execute(sql: """
                    UPDATE play_history
                    SET listenedSeconds = MAX(
                        listenedSeconds,
                        MIN(30.0, COALESCE(
                            (SELECT durationSec FROM track WHERE track.id = play_history.trackId),
                            30.0)))
                    WHERE listenedSeconds > 0 AND listenedSeconds <= 2.0
                    """)
            }
        }

        if shouldRegister("v62", upTo: target) {
            migrator.registerMigration("v62") { db in
                // Removing a library hides it instead of deleting its rows. Every library that
                // exists today stays visible (NULL).
                try db.alter(table: "source") { t in
                    t.add(column: "removedAt", .datetime)
                }
            }
        }

    }
}
