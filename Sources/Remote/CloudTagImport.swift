import Foundation

/// Cloud drives list files, not songs, so a song added from one starts with only its file name.
/// This reads the missing artist, album and title from the file's own tags.
public enum CloudTagImport {
    public struct Result: Equatable, Sendable {
        public var updated = 0
        /// Read, but the file names no artist.
        public var withoutTags = 0
        public var failed = 0

        public init(updated: Int = 0, withoutTags: Int = 0, failed: Int = 0) {
            self.updated = updated
            self.withoutTags = withoutTags
            self.failed = failed
        }
    }

    private static let simultaneousReads = 4

    public static func covers(_ kind: SourceKind) -> Bool {
        CloudDriveAPI.Provider(sourceKind: kind) != nil || kind == .webDAV
    }

    /// Only songs without an artist are read, so adding a folder again fills in older songs and
    /// never overwrites a correction. Cancel the surrounding task to stop; nothing is removed.
    @discardableResult
    public static func fillMissingTags(
        trackIDs: [Int64],
        source: Source,
        store: LibraryStore,
        resolve: @escaping @Sendable (RemoteNode) async throws -> ResolvedAsset,
        readTags: @escaping @Sendable (ResolvedAsset) async throws -> AudioTags? = RemoteTagFetcher.tags,
        progress: @Sendable (_ done: Int, _ total: Int) async -> Void = { _, _ in }
    ) async -> Result {
        var result = Result()
        guard covers(source.kind), let sourceID = source.id else { return result }
        let wanted = Set(trackIDs)
        let rows = ((try? await store.tracks(forSource: sourceID)) ?? []).filter {
            wanted.contains($0.id) && $0.artist == nil && $0.asset?.remoteNodePath != nil
        }
        await progress(0, rows.count)
        await withTaskGroup(of: (TrackRow, Swift.Result<AudioTags?, any Error>).self) { group in
            var waiting = rows.makeIterator()
            func startNext() {
                guard !Task.isCancelled, let row = waiting.next(), let asset = row.asset else { return }
                let node = RemoteNode(id: asset.remoteNodeID ?? "", title: row.track.title,
                                      path: asset.remoteNodePath ?? "", kind: .audio,
                                      sizeBytes: asset.sizeBytes, contentType: asset.remoteContentType)
                group.addTask {
                    do { return (row, .success(try await readTags(resolve(node)))) }
                    catch { return (row, .failure(error)) }
                }
            }
            for _ in 0..<simultaneousReads { startNext() }
            var done = 0
            while let (row, outcome) = await group.next() {
                guard !Task.isCancelled else { continue }
                switch outcome {
                case .failure: result.failed += 1
                case .success(let tags):
                    if let tags, let artist = tags.artist {
                        await save(tags, artist: artist, row: row, source: source, store: store)
                        result.updated += 1
                    } else {
                        result.withoutTags += 1
                    }
                }
                done += 1
                await progress(done, rows.count)
                startNext()
            }
        }
        return result
    }

    private static func save(_ tags: AudioTags, artist: String, row: TrackRow,
                             source: Source, store: LibraryStore) async {
        // Replace only what the import made up: the file name as title, the drive's name as album.
        let ending = (row.track.title as NSString).pathExtension.lowercased()
        let titleIsFileName = RemotePathPolicy.audioExtensions.contains(ending)
        let albumIsDrive = row.album?.title == source.title
        try? await store.updateTrackMetadata(
            trackId: row.id,
            title: titleIsFileName ? tags.title ?? row.track.title : row.track.title,
            artistName: artist,
            albumTitle: albumIsDrive ? tags.album : nil)
    }
}
