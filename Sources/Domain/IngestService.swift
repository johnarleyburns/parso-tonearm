import Foundation
import AVFoundation

public enum IngestError: LocalizedError {
    case noAudioFiles
    case failedToInsertSource
    case failedToCreateBookmark
    case accessDenied

    public var errorDescription: String? {
        switch self {
        case .noAudioFiles: return String(localized: "No audio files found in this folder", bundle: .module)
        case .failedToInsertSource: return String(localized: "Failed to create source in library", bundle: .module)
        case .failedToCreateBookmark: return String(localized: "Failed to secure folder access", bundle: .module)
        case .accessDenied: return String(localized: "Cannot access folder — permission denied", bundle: .module)
        }
    }
}

/// FR-1 local ingestion: files and folders referenced in place via security-scoped
/// bookmarks. Metadata via AVFoundation with filename fallback.
public struct IngestService {
    public static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff", "caf", "opus"]

    public struct ScannedFile {
        public let url: URL
        public let relativeSection: String?
    }

    /// Real, current counts for an import pass — never collapse "skipped
    /// because it's already in your library" into a silently-smaller
    /// imported count with no explanation (CLAUDE.md "no silent/magic
    /// background work").
    public struct IngestSummary: Sendable, Equatable {
        public var imported: Int = 0
        public var skippedDuplicates: Int = 0
        static func + (lhs: IngestSummary, rhs: IngestSummary) -> IngestSummary {
            IngestSummary(imported: lhs.imported + rhs.imported,
                          skippedDuplicates: lhs.skippedDuplicates + rhs.skippedDuplicates)
        }
        mutating func record(_ outcome: IngestOutcome) {
            switch outcome {
            case .inserted: imported += 1
            case .skippedDuplicate: skippedDuplicates += 1
            case .failed: break
            }
        }
    }

    public init() {}

    // MARK: - Add individual files (FR-1.1)

    @discardableResult
    public func addFiles(_ urls: [URL], into store: LibraryStore) async -> IngestSummary {
        guard !urls.isEmpty else { return IngestSummary() }
        var summary = IngestSummary()
        do {
            // Reuse a single persistent "Local Files" source rather than creating
            // a new source per import.
            let source: Source
            if let existing = try await store.firstSource(title: "Local Files", kind: .local) {
                source = existing
            } else {
                let s = Source(id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
                               title: "Local Files", addedAt: Date(), lastResolvedAt: nil,
                               followUpdates: false, licenseText: nil, memberCapHit: false)
                source = try await store.insertSource(s)
            }
            guard let sid = source.id else { return summary }
            let album: Album
            if let existing = try await store.firstAlbum(sourceId: sid, title: "Local Files") {
                album = existing
            } else {
                let a = Album(id: nil, sourceId: sid, title: "Local Files", artist: nil, year: nil, artworkId: nil)
                album = try await store.insertAlbum(a)
            }
            let existingCount = (try? await store.tracks(forSource: sid).count) ?? 0
            for (i, url) in urls.enumerated() {
                let outcome = try await ingestOne(url, sourceId: sid, albumId: album.id, index: existingCount + i,
                                                  section: nil, store: store)
                summary.record(outcome)
            }
        } catch {
            TonearmLog.ingest.error("Adding files failed: \(error.localizedDescription, privacy: .public)")
        }
        return summary
    }

    // MARK: - Add folder as playlist (FR-1.2)

    /// Appends new files into an existing source + its (first) album, keeping the
    /// folder playlist in sync. Used by folder-watch rescans so freshly
    /// dropped files join the same source rather than the generic "Local Files".
    @discardableResult
    public func addFiles(_ urls: [URL], toSourceId sid: Int64, into store: LibraryStore) async -> IngestSummary {
        guard !urls.isEmpty else { return IngestSummary() }
        var summary = IngestSummary()
        do {
            let album = try await store.firstAlbumForSource(sid)
            let existingCount = (try? await store.tracks(forSource: sid).count) ?? 0
            let playlist = try? await store.folderPlaylist(matchingSourceId: sid)
            for (i, url) in urls.enumerated() {
                let outcome = try await ingestOne(url, sourceId: sid, albumId: album?.id,
                                                  index: existingCount + i, section: nil, store: store)
                summary.record(outcome)
                if let pid = playlist?.id, case .inserted(let trackId) = outcome {
                    try await store.addToPlaylist(playlistId: pid, trackId: trackId, sectionTitle: nil)
                }
            }
        } catch {
            TonearmLog.ingest.error("Adding files to source failed: \(error.localizedDescription, privacy: .public)")
        }
        return summary
    }
    @discardableResult
    public func addFolder(_ folderURL: URL, includeSubfolders: Bool, keepOrder: Bool,
                          watch: Bool, into store: LibraryStore) async throws -> IngestSummary {
        // Keep the folder's document access alive for the actual ingest, not
        // just for `scanFolder`'s enumeration: otherwise each file's size and
        // duration can be unreadable, silently disabling duplicate detection
        // for a folder that contains a file already added individually.
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer { if accessed { folderURL.stopAccessingSecurityScopedResource() } }
        let files = scanFolder(folderURL, includeSubfolders: includeSubfolders)
        guard !files.isEmpty else {
            TonearmLog.ingest.debug("No audio files found in \(folderURL.lastPathComponent, privacy: .public)")
            throw IngestError.noAudioFiles
        }
        let ordered = keepOrder ? files
            : files.sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }

        // Recognizes "already imported" purely by the folder's own Source identity (its resolved
        // path) — not by whether a playlist exists for it, since new-style folder imports never
        // create one (real report: "do not add any of the files shown to a playlist
        // automatically"). This also correctly matches a folder imported before this change
        // (which does have a playlist) — its existence is simply irrelevant here now.
        let folderKey = FolderImportIdentity.key(for: folderURL)
        if let existing = try await store.folderSource(path: folderKey),
           let sourceID = existing.id {
            let existingPaths = try await store.localFilePaths(forSource: sourceID)
            let newURLs = ordered.map(\.url).filter {
                !existingPaths.contains(FolderImportIdentity.key(for: $0))
            }
            return await addFiles(newURLs, toSourceId: sourceID, into: store)
        }

        let folderBookmark = BookmarkVault.makeBookmark(for: folderURL)
        var source = Source(id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
                            title: folderURL.lastPathComponent, addedAt: Date(),
                            lastResolvedAt: nil, followUpdates: false,
                            licenseText: nil, memberCapHit: false,
                            localIsFolder: true, folderPath: folderKey,
                            watch: watch, folderBookmark: folderBookmark)
        source = try await store.insertSource(source)
        guard let sid = source.id else { throw IngestError.failedToInsertSource }
        var album = Album(id: nil, sourceId: sid, title: folderURL.lastPathComponent,
                          artist: nil, year: nil, artworkId: nil)
        album = try await store.insertAlbum(album)

        TonearmLog.ingest.debug("Importing \(ordered.count) files from \(folderURL.lastPathComponent, privacy: .public)")
        var summary = IngestSummary()
        for (i, file) in ordered.enumerated() {
            // No playlist is created or populated here — imported files land only in this
            // folder's own Source/Album, same as `addFiles(_:into:)` already does for "Add Audio
            // Files." The user adds tracks to a playlist themselves later, if they choose to.
            let outcome = try await ingestOne(file.url, sourceId: sid, albumId: album.id,
                                              index: i, section: file.relativeSection, store: store)
            summary.record(outcome)
        }
        TonearmLog.ingest.debug("Folder import complete: \(summary.imported) imported, \(summary.skippedDuplicates) skipped")
        return summary
    }

    public func scanFolder(_ folderURL: URL, includeSubfolders: Bool) -> [ScannedFile] {
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer { if accessed { folderURL.stopAccessingSecurityScopedResource() } }
        if !accessed {
            TonearmLog.ingest.error("Cannot access folder: security scope denied")
        }
        let fm = FileManager.default
        var results: [ScannedFile] = []
        let options: FileManager.DirectoryEnumerationOptions = includeSubfolders ? [] : [.skipsSubdirectoryDescendants]
        guard let en = fm.enumerator(at: folderURL, includingPropertiesForKeys: [.isRegularFileKey],
                                     options: options.union(.skipsHiddenFiles)) else {
            TonearmLog.ingest.error("Cannot enumerate folder")
            return []
        }
        for case let url as URL in en {
            guard Self.audioExtensions.contains(url.pathExtension.lowercased()) else { continue }
            let parent = url.deletingLastPathComponent().lastPathComponent
            let section = parent == folderURL.lastPathComponent ? nil : parent
            results.append(ScannedFile(url: url, relativeSection: section))
        }
        TonearmLog.ingest.debug("Found \(results.count) audio files in \(folderURL.lastPathComponent, privacy: .public)")
        return results
    }

    // MARK: - Metadata extraction (FR-1.3)

    /// `.inserted`/`.skippedDuplicate` let callers report an accurate
    /// "Imported N, skipped M already in your library" summary (CLAUDE.md
    /// "no silent/magic background work" — a duplicate-skip must never just
    /// silently produce fewer tracks than the user expected with no
    /// explanation) instead of collapsing "duplicate" into the same `nil`
    /// a genuine failure already returns.
    enum IngestOutcome {
        case inserted(Int64)
        case skippedDuplicate
        case failed
    }

    private func ingestOne(_ url: URL, sourceId: Int64, albumId: Int64?, index: Int,
                           section: String?, store: LibraryStore) async throws -> IngestOutcome {
        // Hold document access for the WHOLE ingest. `extractMetadata` opens and
        // closes its own scope, so reading `fileSize` after it returned used to
        // fail for document-picker URLs — leaving `sizeBytes` nil and silently
        // bypassing the size+duration duplicate check below. That is the
        // "add a file, then add the folder containing it" duplicate path.
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let bookmark = BookmarkVault.makeBookmark(for: url)
        let meta = await extractMetadata(url)
        let ext = url.pathExtension.lowercased()
        let supported = AVURLAsset(url: url)
        let unsupported = Self.audioExtensions.contains(ext) ? nil : "unsupported format"
        _ = supported

        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }
            .map(Int64.init)

        // Real report: "import multiple folders locally and sometimes have
        // the same track in two different places and it shows up twice" —
        // a cheap size+duration match against every already-ingested track
        // first (no file read), then a size+sample-fingerprint match for
        // files whose duration metadata is missing or differs slightly.
        if let fileSize, let duration = meta.durationSec {
            let existingId = (try? await store.findExistingTrackId(
                sizeBytes: fileSize, durationSec: duration)) ?? nil
            if existingId != nil { return .skippedDuplicate }
        }
        let fingerprint = Self.contentFingerprint(for: url)
        let resolvedSize = fileSize ?? fingerprint.map(\.sizeBytes)
        if let resolvedSize, let hash = fingerprint?.sampleHash {
            let existingId = (try? await store.findExistingTrackId(
                sizeBytes: resolvedSize, contentSampleHash: hash)) ?? nil
            if existingId != nil { return .skippedDuplicate }
        }
        // The same file from a library the user removed: bring that song back, plays and all.
        if let resolvedSize, let returned = (try? await store.reclaimRemovedLocalTrack(
            sizeBytes: resolvedSize, durationSec: meta.durationSec, contentSampleHash: fingerprint?.sampleHash,
            sourceId: sourceId, albumId: albumId, bookmark: bookmark, remoteURL: url.absoluteString)) ?? nil {
            return .inserted(returned)
        }

        let artistName = meta.artist ?? meta.albumArtist
        let artistRow = try await artist(for: artistName, store: store)
        if let albumId {
            let albumArtist = meta.albumArtist ?? meta.artist
            let albumArtistRow = try await artist(for: albumArtist, store: store)
            try await store.fillAlbumMetadataIfEmpty(id: albumId,
                                                     artistId: albumArtistRow?.id ?? artistRow?.id,
                                                     albumArtist: albumArtist,
                                                     genre: meta.genre,
                                                     year: meta.year)
        }

        let trackNo = meta.trackNo ?? (index + 1)
        var track = Track(id: nil, albumId: albumId, sourceId: sourceId,
                          title: meta.title ?? url.deletingPathExtension().lastPathComponent,
                          trackNo: trackNo, discNo: meta.discNo,
                          durationSec: meta.durationSec, codec: ext.uppercased(),
                          sampleRate: meta.sampleRate, bitDepthOrBitrate: meta.bitDepthOrBitrate,
                          sortKey: String(format: "%04d", trackNo),
                          genre: meta.genre, composer: meta.composer, artistId: artistRow?.id,
                          rgTrackGain: meta.rgTrackGain, rgAlbumGain: meta.rgAlbumGain,
                          rgTrackPeak: meta.rgTrackPeak, rgAlbumPeak: meta.rgAlbumPeak)
        track = try await store.insertTrack(track)
        guard let tid = track.id else { return .failed }
        let asset = Asset(id: nil, trackId: tid, kind: .localRef, bookmark: bookmark,
                          relPath: nil, remoteURL: url.absoluteString, altRemoteURL: nil,
                          sizeBytes: resolvedSize,
                          contentSampleHash: fingerprint?.sampleHash,
                          unsupportedReason: unsupported)
        try await store.insertAsset(asset)
        return .inserted(tid)
    }

    /// First+last 128 KB SHA-256 sample; mapped so a large file is not read
    /// into memory. Used only for duplicate identity, never for playback.
    private static func contentFingerprint(for url: URL) -> DuplicateDetection.Fingerprint? {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return nil }
        return DuplicateDetection.fingerprint(bytes: data)
    }

    private func extractMetadata(_ url: URL) async -> TrackMetadata {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        var metadataItems: [AVMetadataItem] = []
        if let items = try? await asset.load(.metadata) {
            metadataItems.append(contentsOf: items)
        }
        if let items = try? await asset.load(.commonMetadata) {
            metadataItems.append(contentsOf: items)
        }
        let normalizedItems = await Self.normalizeMetadataItems(metadataItems)
        var meta = MetadataNormalizer.normalize(
            items: normalizedItems,
            fallbackFilename: url.lastPathComponent)
        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            if secs.isFinite && secs > 0 { meta.durationSec = secs }
        }
        if let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
           let audioTrack = audioTracks.first,
           let descriptions = try? await audioTrack.load(.formatDescriptions) {
            for description in descriptions {
                guard let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else {
                    continue
                }
                if meta.sampleRate == nil, asbd.mSampleRate.isFinite, asbd.mSampleRate > 0 {
                    meta.sampleRate = Int(asbd.mSampleRate.rounded())
                }
                if meta.bitDepthOrBitrate == nil, asbd.mBitsPerChannel > 0 {
                    meta.bitDepthOrBitrate = "\(asbd.mBitsPerChannel)-bit"
                }
            }
        }
        return meta
    }

    private func artist(for rawName: String?, store: LibraryStore) async throws -> Artist? {
        guard let rawName else { return nil }
        guard let name = ArtistNamePolicy.normalize(rawName) else { return nil }
        return try await store.findOrCreateArtist(name: name, sortName: ArtistNamePolicy.sortName(for: name))
    }

    private static func normalizeMetadataItems(_ items: [AVMetadataItem]) async -> [MetadataNormalizer.Item] {
        var result: [MetadataNormalizer.Item] = []
        for item in items {
            let stringValue = try? await item.load(.stringValue)
            let numberValue = try? await item.load(.numberValue)
            let dataValue = try? await item.load(.dataValue)
            let key = item.key.map { String(describing: $0) }
            result.append(
                MetadataNormalizer.Item(
                    key: key,
                    commonKey: item.commonKey?.rawValue,
                    identifier: item.identifier?.rawValue,
                    keySpace: item.keySpace?.rawValue,
                    stringValue: stringValue,
                    numberValue: numberValue?.doubleValue,
                    dataValue: dataValue))
        }
        return result
    }
}
