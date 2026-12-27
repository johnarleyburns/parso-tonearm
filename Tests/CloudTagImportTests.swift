import Foundation
import Testing

@testable import TonearmCore

@Suite struct CloudTagImportTests {
    private let tags = AudioTags(title: "Milkshake", artist: "Kelis", album: "Tasty")

    private func added(_ names: [String], kind: SourceKind = .box) async throws -> (LibraryStore, Source, [Int64]) {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(
            id: nil, kind: kind, iaIdentifier: nil, originalURL: "box", title: "Box", addedAt: Date(),
            lastResolvedAt: nil, followUpdates: false, licenseText: nil, memberCapHit: false))
        let nodes = names.map { RemoteNode(id: "file:\($0)", title: $0, path: "file/\($0)", kind: .audio) }
        let result = await RemotePlaylistIngest.persist(
            nodes: nodes, resolve: { ResolvedAsset(url: URL(string: "https://box.test/\($0.id)")!) },
            source: source, store: store)
        return (store, source, result.trackIDs)
    }

    private func fill(_ store: LibraryStore, _ source: Source, _ ids: [Int64],
                      read: @escaping @Sendable (ResolvedAsset) async throws -> AudioTags?) async -> CloudTagImport.Result {
        await CloudTagImport.fillMissingTags(
            trackIDs: ids, source: source, store: store,
            resolve: { ResolvedAsset(url: URL(string: "https://box.test/\($0.id)")!) }, readTags: read)
    }

    @Test func testAnAddedCloudSongIsFoundByItsArtistAndAlbum() async throws {
        let (store, source, ids) = try await added(["01 track.mp3"])
        #expect(try await store.search("Kelis").isEmpty, "the reported problem")
        let tags = tags
        let result = await fill(store, source, ids) { _ in tags }
        #expect(result == .init(updated: 1, withoutTags: 0, failed: 0))
        #expect(try await store.search("Kelis").map(\.id) == ids)
        #expect(try await store.search("Tasty").map(\.id) == ids)
        let row = try #require(try await store.tracks(forSource: source.id ?? -1).first)
        #expect(row.track.title == "Milkshake")
        #expect(row.asset?.remoteNodeID == "file:01 track.mp3", "the file's identity never changes")
    }

    @Test func testCorrectionsMadeByHandAreKept() async throws {
        let (store, source, ids) = try await added(["a.mp3", "b.mp3"])
        try await store.updateTrackMetadata(trackId: ids[0], title: "My Title", artistName: "My Artist")
        try await store.updateTrackMetadata(trackId: ids[1], title: "My Title", artistName: nil, albumTitle: "My Album")
        let tags = tags
        let result = await fill(store, source, ids) { _ in tags }
        #expect(result.updated == 1, "a song that already has an artist isn't read again")
        let rows = try await store.tracks(forSource: source.id ?? -1)
        let first = try #require(rows.first { $0.id == ids[0] }), second = try #require(rows.first { $0.id == ids[1] })
        #expect(first.track.title == "My Title")
        #expect(first.artist?.name == "My Artist")
        #expect(second.track.title == "My Title")
        #expect(second.album?.title == "My Album")
        #expect(second.artist?.name == "Kelis")
    }

    @Test func testSongsWithoutTagsAndUnreachableFilesStayAsTheyWere() async throws {
        let (store, source, ids) = try await added(["a.mp3", "b.mp3"])
        let result = await fill(store, source, ids) { asset in
            if asset.url.absoluteString.hasSuffix("a.mp3") { throw URLError(.timedOut) }
            return nil
        }
        #expect(result == .init(updated: 0, withoutTags: 1, failed: 1))
        #expect(Set(try await store.tracks(forSource: source.id ?? -1).map(\.track.title)) == ["a.mp3", "b.mp3"])
    }

    @Test func testStoppingKeepsEverySong() async throws {
        let (store, source, ids) = try await added((0..<40).map { "\($0).mp3" })
        let tags = tags
        let task = Task { await fill(store, source, ids) { _ in
            try await Task.sleep(for: .seconds(30))
            return tags
        } }
        task.cancel()
        #expect(await task.value.updated == 0)
        #expect(try await store.tracks(forSource: source.id ?? -1).count == 40)
    }

    @Test func testLibrariesThatSendTheirOwnMetadataAreLeftAlone() {
        for kind in [SourceKind.box, .dropbox, .oneDrive, .googleDrive, .pCloud, .yandexDisk, .webDAV] {
            #expect(CloudTagImport.covers(kind))
        }
        for kind in [SourceKind.jamendoGenre, .subsonic, .plex, .jellyfin, .emby, .local] {
            #expect(!CloudTagImport.covers(kind))
        }
    }

    @Test func testEveryWayOfAddingACloudSongReadsItsTags() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Sources/Features/Sources/AddFolderToLibrarySheet.swift",
                     "Sources/Features/Sources/AddRemoteTracksSheet.swift",
                     "Sources/App/AppState+Downloads.swift"] {
            let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            #expect(text.contains("CloudTagImport.fillMissingTags("), "\(path)")
        }
        let sheet = try String(contentsOf: root.appendingPathComponent(
            "Sources/Features/Sources/AddFolderToLibrarySheet.swift"), encoding: .utf8)
        #expect(sheet.contains("addFolder.stopTags"), "long work must be stoppable where it is shown")
    }
}
