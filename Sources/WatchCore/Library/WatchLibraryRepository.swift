import Foundation
import SwiftData

/// Watch-local truth. Owns the SwiftData store and hands out `Sendable` value snapshots only.
public actor WatchLibraryRepository {
    private let container: ModelContainer
    private let audioDirectory: URL
    private let artworkDirectory: URL?

    public init(container: ModelContainer, audioDirectory: URL, artworkDirectory: URL? = nil) {
        self.container = container; self.audioDirectory = audioDirectory; self.artworkDirectory = artworkDirectory
    }

    // MARK: - Ingest

    @discardableResult
    public func upsertTrack(_ value: WatchTrackUpsert) throws -> WatchUpsertOutcome {
        let context = ModelContext(container)
        let id = value.trackID
        var descriptor = FetchDescriptor<WatchTrackModel>(predicate: #Predicate { $0.trackID == id })
        descriptor.fetchLimit = 1
        let existing = try context.fetch(descriptor).first
        guard let model = existing else {
            context.insert(WatchTrackModel(
                trackID: id, title: value.title, artist: value.artist, albumTitle: value.albumTitle,
                genre: value.genre,
                durationSeconds: value.durationSeconds, trackNumber: value.trackNumber,
                discNumber: value.discNumber, artworkID: value.artworkID,
                coverArtworkID: value.coverArtworkID, customArtworkID: value.customArtworkID,
                localThumbnailFilename: value.localThumbnailFilename, codec: value.codec,
                expectedBytes: value.expectedBytes, expectedSHA256: value.expectedSHA256,
                phoneRevision: value.phoneRevision))
            try context.save()
            return .inserted
        }
        // §5.4: stale revisions are acknowledged, never applied over newer metadata.
        guard value.phoneRevision >= model.phoneRevision else { return .staleIgnored }
        model.title = value.title; model.normalizedTitle = WatchTextNormalizer.normalize(value.title)
        model.artist = value.artist; model.normalizedArtist = WatchTextNormalizer.normalize(value.artist)
        model.albumTitle = value.albumTitle; model.normalizedAlbum = WatchTextNormalizer.normalize(value.albumTitle)
        model.genre = value.genre
        model.durationSeconds = value.durationSeconds; model.trackNumber = value.trackNumber
        model.discNumber = value.discNumber; model.artworkID = value.artworkID
        model.coverArtworkID = value.coverArtworkID
        model.customArtworkID = value.customArtworkID
        model.localThumbnailFilename = value.localThumbnailFilename; model.codec = value.codec
        model.expectedBytes = value.expectedBytes; model.expectedSHA256 = value.expectedSHA256
        model.phoneRevision = value.phoneRevision; model.metadataUpdatedAt = Date()
        try context.save()
        try sweepUnreferencedArtwork(context: context)
        return .updated
    }

    @discardableResult
    public func upsertPlaylist(_ value: WatchPlaylistUpsert, desiredOnWatch: Bool = false) throws -> WatchUpsertOutcome {
        let context = ModelContext(container)
        let id = value.playlistID
        var descriptor = FetchDescriptor<WatchPlaylistModel>(predicate: #Predicate { $0.playlistID == id })
        descriptor.fetchLimit = 1
        let playlist: WatchPlaylistModel
        let outcome: WatchUpsertOutcome
        if let existing = try context.fetch(descriptor).first {
            guard value.phoneRevision >= existing.phoneRevision else {
                // A stale membership edit must not resurrect removed tracks; the desire flag is
                // watch-local, so it still applies.
                if desiredOnWatch, !existing.desiredOnWatch { existing.desiredOnWatch = true; try context.save() }
                return .staleIgnored
            }
            playlist = existing; playlist.title = value.title
            playlist.normalizedTitle = WatchTextNormalizer.normalize(value.title)
            playlist.phoneRevision = value.phoneRevision
            playlist.desiredOnWatch = playlist.desiredOnWatch || desiredOnWatch
            for entry in playlist.entries { context.delete(entry) }
            playlist.entries.removeAll()
            outcome = .updated
        } else {
            playlist = WatchPlaylistModel(playlistID: id, title: value.title, phoneRevision: value.phoneRevision,
                                          desiredOnWatch: desiredOnWatch)
            context.insert(playlist)
            outcome = .inserted
        }
        playlist.entries = value.trackIDs.enumerated().map { offset, trackID in
            WatchPlaylistEntryModel(entryID: "\(id):\(offset)", trackID: trackID, ordinal: offset)
        }
        playlist.lastReconciledAt = Date()
        try context.save()
        return outcome
    }

    public func markAsset(trackID: String, relativeFilename: String, installedBytes: Int64,
                          sha256: String, state: WatchAssetValidationState) throws {
        let context = ModelContext(container)
        var trackDescriptor = FetchDescriptor<WatchTrackModel>(predicate: #Predicate { $0.trackID == trackID })
        trackDescriptor.fetchLimit = 1
        guard let track = try context.fetch(trackDescriptor).first else { throw WatchLibraryError.unknownTrack(trackID) }
        var assetDescriptor = FetchDescriptor<WatchAssetModel>(predicate: #Predicate { $0.trackID == trackID })
        assetDescriptor.fetchLimit = 1
        let asset = try context.fetch(assetDescriptor).first ?? WatchAssetModel(
            trackID: trackID, relativeFilename: relativeFilename, installedBytes: installedBytes,
            sha256: sha256, validationState: state)
        if asset.modelContext == nil { context.insert(asset) }
        asset.relativeFilename = relativeFilename; asset.installedBytes = installedBytes
        asset.sha256 = sha256; asset.validationState = state; asset.installedAt = Date(); asset.track = track
        track.asset = asset
        try context.save()
        if state == .ready {
            updateJournal { $0[trackID] = WatchAudioJournalEntry(relativeFilename: relativeFilename, bytes: installedBytes, sha256: sha256) }
        }
    }

    // MARK: - Audio journal

    /// Survives a store rebuild: the journal lives beside, not inside, the SwiftData store, so the
    /// track-to-file pairing is still known when an unreadable store is quarantined and recreated.
    private var journalURL: URL {
        audioDirectory.deletingLastPathComponent().appendingPathComponent("audio-journal.json")
    }

    private func readJournal() -> [String: WatchAudioJournalEntry] {
        guard let data = try? Data(contentsOf: journalURL),
              let decoded = try? JSONDecoder().decode([String: WatchAudioJournalEntry].self, from: data) else { return [:] }
        return decoded
    }

    private func updateJournal(_ change: (inout [String: WatchAudioJournalEntry]) -> Void) {
        var journal = readJournal()
        change(&journal)
        guard let data = try? JSONEncoder().encode(journal) else { return }
        try? data.write(to: journalURL, options: .atomic)
    }

    /// The track a recovered file belonged to before the store was rebuilt, if the journal knows it.
    public func journaledTrackID(for orphan: WatchOrphanSnapshot) -> String? {
        readJournal().first { $0.value.relativeFilename == orphan.relativeFilename }?.key
    }

    /// Re-attach a surviving file to the track it was installed for. True only when the journal,
    /// the track row and the file's measured bytes/checksum all agree.
    @discardableResult
    public func adoptJournaledOrphan(_ orphan: WatchOrphanSnapshot) -> Bool {
        guard let trackID = journaledTrackID(for: orphan),
              let entry = readJournal()[trackID],
              entry.bytes == orphan.bytes, entry.sha256 == orphan.sha256 else { return false }
        return (try? adoptOrphan(orphan, forTrackID: trackID)) != nil
    }

    public func markArtworkAsset(artworkID: String, relativeFilename: String,
                                 installedBytes: Int64, state: WatchAssetValidationState) throws {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchArtworkAssetModel>(predicate: #Predicate { $0.artworkID == artworkID })
        descriptor.fetchLimit = 1
        let asset = try context.fetch(descriptor).first ?? WatchArtworkAssetModel(
            artworkID: artworkID, relativeFilename: relativeFilename, bytes: installedBytes,
            validationState: state)
        if asset.modelContext == nil { context.insert(asset) }
        asset.relativeFilename = relativeFilename; asset.bytes = installedBytes
        asset.validationState = state; asset.installedAt = Date()
        refreshArtworkThumbnails(context: context)
        try context.save()
    }

    public func artworkAsset(artworkID: String) throws -> WatchArtworkAssetSnapshot? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchArtworkAssetModel>(predicate: #Predicate { $0.artworkID == artworkID })
        descriptor.fetchLimit = 1
        guard let asset = try context.fetch(descriptor).first else { return nil }
        return WatchArtworkAssetSnapshot(artworkID: asset.artworkID, relativeFilename: asset.relativeFilename,
                                         bytes: asset.bytes, validationState: asset.validationState)
    }

    public func hasArtworkReference(artworkID: String) throws -> Bool {
        let context = ModelContext(container)
        let id = artworkID.lowercased()
        return try context.fetch(FetchDescriptor<WatchTrackModel>()).contains {
            $0.coverArtworkID?.lowercased() == id || $0.customArtworkID?.lowercased() == id
        }
    }

    public func removeArtworkAsset(artworkID: String) throws {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchArtworkAssetModel>(predicate: #Predicate { $0.artworkID == artworkID })
        descriptor.fetchLimit = 1
        if let asset = try context.fetch(descriptor).first { context.delete(asset) }
        refreshArtworkThumbnails(context: context)
        try context.save()
    }

    /// §5.3 `removeAssets`: drop the track, its asset row, and its on-disk audio. Returns the IDs
    /// actually removed so the caller can report an accurate manifest. A track that is a member of a
    /// still-desired playlist is still removed here — the phone resolved references before sending.
    @discardableResult
    public func removeTracks(_ trackIDs: [String]) throws -> [String] {
        let context = ModelContext(container)
        let wanted = Set(trackIDs)
        var removed: [String] = []
        for track in try context.fetch(FetchDescriptor<WatchTrackModel>()) where wanted.contains(track.trackID) {
            if let filename = track.asset?.relativeFilename {
                try? FileManager.default.removeItem(at: audioDirectory.appendingPathComponent(filename))
            }
            context.delete(track)
            removed.append(track.trackID)
        }
        updateJournal { journal in removed.forEach { journal[$0] = nil } }
        // A playlist entry pointing at a now-deleted track is left in place: membership is the
        // phone's, and `WatchPlaylistSnapshot.isPartial` already tells the UI the row is incomplete.
        try context.save()
        try sweepUnreferencedArtwork(context: context)
        return removed.sorted()
    }

    private func sweepUnreferencedArtwork(context: ModelContext) throws {
        let referenced = Set(try context.fetch(FetchDescriptor<WatchTrackModel>()).flatMap { track in
            [track.coverArtworkID, track.customArtworkID].compactMap { $0?.lowercased() }
        })
        for asset in try context.fetch(FetchDescriptor<WatchArtworkAssetModel>())
            where !referenced.contains(asset.artworkID.lowercased()) {
            if let artworkDirectory { try? FileManager.default.removeItem(at: artworkDirectory.appendingPathComponent(asset.relativeFilename)) }
            context.delete(asset)
        }
        try context.save()
    }

    private func refreshArtworkThumbnails(context: ModelContext) {
        let installed = (try? context.fetch(FetchDescriptor<WatchArtworkAssetModel>()))?.reduce(into: [String: String]()) {
            if $1.validationState == .ready { $0[$1.artworkID.lowercased()] = $1.relativeFilename }
        } ?? [:]
        if let tracks = try? context.fetch(FetchDescriptor<WatchTrackModel>()) {
            for track in tracks {
                let resolved = WatchArtworkResolver.resolve(
                    customArtworkID: track.customArtworkID, coverArtworkID: track.coverArtworkID,
                    installed: { installed[$0.lowercased()] != nil })
                track.localThumbnailFilename = resolved.artworkID.flatMap { installed[$0.lowercased()] }
            }
        }
    }

    // MARK: - Queries

    /// Forget the former full-library mirror without deleting validated audio.
    public func retainDownloadMetadata(trackIDs: Set<String>, playlistIDs: Set<String>) throws {
        let context = ModelContext(container)
        let tracks = try context.fetch(FetchDescriptor<WatchTrackModel>())
        let installed = Set(tracks.filter { $0.asset?.validationState == .ready }.map(\.trackID))
        for track in tracks where !trackIDs.contains(track.trackID) && !installed.contains(track.trackID) {
            context.delete(track)
        }
        for playlist in try context.fetch(FetchDescriptor<WatchPlaylistModel>()) {
            if !playlistIDs.contains(playlist.playlistID) && !playlist.entries.contains(where: { installed.contains($0.trackID) }) {
                context.delete(playlist)
            }
        }
        try context.save()
        try sweepUnreferencedArtwork(context: context)
    }

    public func tracks(readyOnly: Bool = false) throws -> [WatchTrackSnapshot] {
        let context = ModelContext(container)
        let installedArtwork = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<WatchArtworkAssetModel>())
            .filter { $0.validationState == .ready }.map { ($0.artworkID.lowercased(), $0.relativeFilename) })
        return try context.fetch(FetchDescriptor<WatchTrackModel>()).compactMap {
            let ready = $0.asset?.validationState == .ready
            guard !readyOnly || ready else { return nil }
            return Self.snapshot($0, installedArtwork: installedArtwork)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func lastAudioInstallationDate() throws -> Date? {
        let context = ModelContext(container)
        return try context.fetch(FetchDescriptor<WatchAssetModel>())
            .filter { $0.validationState == .ready
                && FileManager.default.fileExists(atPath: audioDirectory.appendingPathComponent($0.relativeFilename).path) }
            .map(\.installedAt).max()
    }

    public func playlists() throws -> [WatchPlaylistSnapshot] {
        let context = ModelContext(container)
        let ready = Set(try context.fetch(FetchDescriptor<WatchAssetModel>()).filter { $0.validationState == .ready }.map(\.trackID))
        return try context.fetch(FetchDescriptor<WatchPlaylistModel>()).map { playlist in
            let ids = playlist.entries.sorted { $0.ordinal < $1.ordinal }.map(\.trackID)
            return WatchPlaylistSnapshot(id: playlist.playlistID, title: playlist.title,
                                         trackIDs: ids, readyTrackIDs: ids.filter { ready.contains($0) })
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// §6.2 offline search: normalized substring match on the stored normalized columns, every term
    /// required, ranked title-prefix → title → artist → album.
    public func search(_ query: String, readyOnly: Bool = true) throws -> [WatchTrackSnapshot] {
        let terms = WatchTextNormalizer.normalize(query).split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return [] }
        let context = ModelContext(container)
        return try context.fetch(FetchDescriptor<WatchTrackModel>()).compactMap { model -> (Int, WatchTrackSnapshot)? in
            let ready = model.asset?.validationState == .ready
            guard !readyOnly || ready else { return nil }
            let title = model.normalizedTitle, artist = model.normalizedArtist, album = model.normalizedAlbum
            var score = 0
            for term in terms {
                if title.hasPrefix(term) { score += 100 }
                else if title.contains(term) { score += 50 }
                else if artist.hasPrefix(term) { score += 25 }
                else if artist.contains(term) { score += 15 }
                else if album.contains(term) { score += 10 }
                else { return nil }
            }
            let installedArtwork = Dictionary(uniqueKeysWithValues: (try? context.fetch(FetchDescriptor<WatchArtworkAssetModel>()).filter { $0.validationState == .ready }.map { ($0.artworkID.lowercased(), $0.relativeFilename) }) ?? [])
            return (score, Self.snapshot(model, installedArtwork: installedArtwork))
        }.sorted { $0.0 == $1.0 ? $0.1.id < $1.1.id : $0.0 > $1.0 }.map(\.1)
    }

    public func searchPlaylists(_ query: String) throws -> [WatchPlaylistSnapshot] {
        let normalized = WatchTextNormalizer.normalize(query)
        guard !normalized.isEmpty else { return [] }
        return try playlists().filter { WatchTextNormalizer.normalize($0.title).contains(normalized) }
    }

    public func manifest() throws -> WatchManifestSnapshot {
        let context = ModelContext(container)
        let assets = try context.fetch(FetchDescriptor<WatchAssetModel>()).filter { $0.validationState == .ready }.sorted { $0.trackID < $1.trackID }
        let artwork = (try? context.fetch(FetchDescriptor<WatchArtworkAssetModel>()).filter { $0.validationState == .ready }.sorted { $0.artworkID < $1.artworkID }) ?? []
        let payload = assets.map { "\($0.trackID):\($0.installedBytes):\($0.sha256)" }.joined(separator: "|") + artwork.map { "art:\($0.artworkID):\($0.bytes)" }.joined(separator: "|")
        return WatchManifestSnapshot(manifestID: WatchFileDigest.hex(Data(payload.utf8)), readyTrackIDs: assets.map(\.trackID),
                                     installedBytes: assets.reduce(0) { $0 + $1.installedBytes },
                                     installedArtworkIDs: artwork.map(\.artworkID))
    }

    public func storage() throws -> WatchStorageSnapshot {
        let context = ModelContext(container)
        let assets = try context.fetch(FetchDescriptor<WatchAssetModel>())
        let artwork = try context.fetch(FetchDescriptor<WatchArtworkAssetModel>())
        let knownAudio = Set(assets.map(\.relativeFilename))
        let knownArtwork = Set(artwork.map(\.relativeFilename))
        let audioOrphans = Self.audioFiles(at: audioDirectory)
            .filter { !knownAudio.contains($0.lastPathComponent) }
        let artworkOrphans = artworkDirectory.map { directory in
            Self.audioFiles(at: directory).filter { !knownArtwork.contains($0.lastPathComponent) }
        } ?? []
        let orphanBytes = (audioOrphans + artworkOrphans).reduce(Int64(0)) { $0 + Self.fileSize($1) }
        let stagingDirectories = [
            audioDirectory.deletingLastPathComponent().appendingPathComponent("Staging", isDirectory: true),
            artworkDirectory?.deletingLastPathComponent().appendingPathComponent("StagingArtwork", isDirectory: true)
        ].compactMap { $0 }
        let diskStagingBytes = stagingDirectories.flatMap(Self.audioFiles(at:))
            .reduce(Int64(0)) { $0 + Self.fileSize($1) }
        // `volumeAvailableCapacityForImportantUsage` does not exist on watchOS; the plain
        // available-capacity key is the conservative number §2.5 wants anyway.
        let volume = try? audioDirectory.resourceValues(forKeys: [
            .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        return WatchStorageSnapshot(
            readyBytes: assets.filter { $0.validationState == .ready }.reduce(0) { $0 + $1.installedBytes } + artwork.filter { $0.validationState == .ready }.reduce(0) { $0 + $1.bytes },
            stagingBytes: assets.filter { $0.validationState == .installing }.reduce(0) { $0 + $1.installedBytes } + diskStagingBytes,
            orphanBytes: orphanBytes,
            freeBytes: Int64(volume?.volumeAvailableCapacity ?? 0),
            capacityBytes: Int64(volume?.volumeTotalCapacity ?? 0))
    }

    // MARK: - File reconciliation

    public func reconcileFiles() throws -> WatchReconciliationSnapshot {
        let context = ModelContext(container)
        let assets = try context.fetch(FetchDescriptor<WatchAssetModel>())
        var missing: [String] = [], corrupt: [String] = []
        let known = Set(assets.map(\.relativeFilename))
        for asset in assets where asset.validationState == .ready {
            let url = audioDirectory.appendingPathComponent(asset.relativeFilename)
            guard FileManager.default.fileExists(atPath: url.path) else {
                asset.validationState = .corrupt; missing.append(asset.trackID); continue
            }
            let measured = try WatchFileDigest.measure(url)
            if measured.bytes != asset.installedBytes || measured.sha256 != asset.sha256 {
                asset.validationState = .corrupt; corrupt.append(asset.trackID)
            }
        }
        let orphans = try Self.audioFiles(at: audioDirectory).filter { !known.contains($0.lastPathComponent) }.map { url in
            let measured = try WatchFileDigest.measure(url)
            return WatchOrphanSnapshot(relativeFilename: url.lastPathComponent,
                                       bytes: measured.bytes, sha256: measured.sha256)
        }.sorted { $0.relativeFilename < $1.relativeFilename }
        try context.save()
        return WatchReconciliationSnapshot(missingTrackIDs: missing.sorted(), corruptTrackIDs: corrupt.sorted(), orphans: orphans)
    }

    /// Rebuild artwork rows from content-addressed files left behind by a store recovery.
    /// Filename hashes are self-authenticating; bindings are applied when track metadata arrives.
    public func reconcileArtworkFiles() throws {
        guard let artworkDirectory else { return }
        let context = ModelContext(container)
        let assets = try context.fetch(FetchDescriptor<WatchArtworkAssetModel>())
        for asset in assets where asset.validationState == .ready {
            let url = artworkDirectory.appendingPathComponent(asset.relativeFilename)
            guard FileManager.default.fileExists(atPath: url.path),
                  Self.artworkExtensionIsSupported(url.pathExtension),
                  let measured = try? WatchFileDigest.measure(url),
                  measured.bytes == asset.bytes,
                  measured.sha256.lowercased() == asset.artworkID.lowercased(),
                  url.deletingPathExtension().lastPathComponent.lowercased() == asset.artworkID.lowercased()
            else {
                asset.validationState = .corrupt
                try? FileManager.default.removeItem(at: url)
                continue
            }
        }
        let known = Set(assets.map(\.relativeFilename))
        for url in Self.audioFiles(at: artworkDirectory) where !known.contains(url.lastPathComponent) {
            guard Self.artworkExtensionIsSupported(url.pathExtension),
                  let measured = try? WatchFileDigest.measure(url),
                  url.deletingPathExtension().lastPathComponent.lowercased() == measured.sha256.lowercased()
            else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            context.insert(WatchArtworkAssetModel(artworkID: measured.sha256.lowercased(),
                                                  relativeFilename: url.lastPathComponent,
                                                  bytes: measured.bytes, validationState: .ready))
        }
        refreshArtworkThumbnails(context: context)
        try context.save()
    }

    private static func artworkExtensionIsSupported(_ ext: String) -> Bool {
        ["jpg", "jpeg", "png", "heic"].contains(ext.lowercased())
    }

    /// Adopt a recovered file only when it still matches its own measurement *and* whatever the
    /// track's metadata claims. Anything less would let a rebuilt store call an unrelated file ready.
    public func adoptOrphan(_ orphan: WatchOrphanSnapshot, forTrackID trackID: String) throws {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchTrackModel>(predicate: #Predicate { $0.trackID == trackID })
        descriptor.fetchLimit = 1
        guard let track = try context.fetch(descriptor).first else { throw WatchLibraryError.unknownTrack(trackID) }
        let url = audioDirectory.appendingPathComponent(orphan.relativeFilename)
        let measured = try WatchFileDigest.measure(url)
        guard measured.bytes == orphan.bytes, measured.sha256 == orphan.sha256,
              track.expectedBytes.map({ $0 == measured.bytes }) ?? true,
              track.expectedSHA256.map({ $0 == measured.sha256 }) ?? true else {
            throw WatchLibraryError.invalidOrphan(trackID)
        }
        try markAsset(trackID: trackID, relativeFilename: orphan.relativeFilename,
                      installedBytes: measured.bytes, sha256: measured.sha256, state: .ready)
    }

    public func restorePlaybackState() throws -> WatchPlaybackSnapshot? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchPlaybackStateModel>(predicate: #Predicate { $0.stateID == "local" })
        descriptor.fetchLimit = 1
        guard let state = try context.fetch(descriptor).first else { return nil }
        let ready = Set(try context.fetch(FetchDescriptor<WatchAssetModel>()).filter { $0.validationState == .ready }.map(\.trackID))
        let oldCurrentID = state.queueTrackIDs.indices.contains(state.currentIndex) ? state.queueTrackIDs[state.currentIndex] : nil
        state.queueTrackIDs = state.queueTrackIDs.filter { ready.contains($0) }
        state.currentIndex = oldCurrentID.flatMap { state.queueTrackIDs.firstIndex(of: $0) }
            ?? min(state.currentIndex, max(0, state.queueTrackIDs.count - 1))
        if state.queueTrackIDs.isEmpty { state.currentIndex = 0; state.elapsedSeconds = 0 }
        try context.save()
        return WatchPlaybackSnapshot(queueTrackIDs: state.queueTrackIDs, currentIndex: state.currentIndex,
                                     elapsedSeconds: state.elapsedSeconds, shuffleEnabled: state.shuffleEnabled,
                                     repeatMode: state.repeatMode)
    }

    // MARK: - Fixtures

    public func seedDeterministicFixture() throws {
        try upsertTrack(.init(trackID: "fixture-track", title: String(localized: "Ocean"), artist: "Built-in", albumTitle: "Built-in Sounds"))
        try upsertPlaylist(.init(playlistID: "fixture-playlist", title: String(localized: "Built-in Playlist"), trackIDs: ["fixture-track"]),
                           desiredOnWatch: true)
    }

    // MARK: - Store metadata

    public func metadata(_ key: String) throws -> String? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchStoreMetadata>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.value
    }

    public func setMetadata(_ key: String, to value: String) throws {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<WatchStoreMetadata>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first { existing.value = value }
        else { context.insert(WatchStoreMetadata(key: key, value: value)) }
        try context.save()
    }

    /// The cheap launch-time scan: names and sizes only, no hashing. Used to prove that a store
    /// rebuild kept the user's audio.
    public func recoverableFiles() -> [WatchRecoverableFileSnapshot] {
        Self.recoverableFiles(at: audioDirectory)
    }

    static func recoverableFiles(at directory: URL) -> [WatchRecoverableFileSnapshot] {
        audioFiles(at: directory)
            .map { WatchRecoverableFileSnapshot(relativeFilename: $0.lastPathComponent, bytes: fileSize($0)) }
            .sorted { $0.relativeFilename < $1.relativeFilename }
    }

    private static func snapshot(_ model: WatchTrackModel, installedArtwork: [String: String] = [:]) -> WatchTrackSnapshot {
        let ready = model.asset?.validationState == .ready
        return WatchTrackSnapshot(id: model.trackID, title: model.title, artist: model.artist,
                                  albumTitle: model.albumTitle, genre: model.genre, durationSeconds: model.durationSeconds,
                                  trackNumber: model.trackNumber, discNumber: model.discNumber,
                                  artworkID: model.artworkID, coverArtworkID: model.coverArtworkID,
                                  customArtworkID: model.customArtworkID,
                                  codec: model.codec,
                                  phoneRevision: model.phoneRevision, localFilename: ready ? model.asset?.relativeFilename : nil,
                                  artworkFilename: WatchArtworkResolver.resolve(customArtworkID: model.customArtworkID,
                                      coverArtworkID: model.coverArtworkID,
                                      installed: { installedArtwork[$0.lowercased()] != nil }).artworkID.flatMap { installedArtwork[$0.lowercased()] },
                                  isReady: ready)
    }
    private static func audioFiles(at directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]))?.filter { !$0.hasDirectoryPath } ?? []
    }
    private static func fileSize(_ url: URL) -> Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
}
