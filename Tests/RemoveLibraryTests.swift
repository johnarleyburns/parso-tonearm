import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// Removing a library used to delete its songs, and with them every play, favorite and playlist
/// place, from a long-press menu with no question asked.
@Suite struct RemoveLibraryTests {
    private func library(_ kind: SourceKind = .box, account: String? = "me@example.com",
                         title: String = "Box") -> Source {
        Source(id: nil, kind: kind, iaIdentifier: account, originalURL: nil, title: title, addedAt: Date(),
               lastResolvedAt: nil, followUpdates: false, licenseText: nil, memberCapHit: false)
    }

    /// A cloud library with two songs: played, favorited and in a playlist beside another library's song.
    private func fixture(account: String? = "me@example.com") async throws
        -> (store: LibraryStore, source: Source, songs: [Int64], other: Int64, playlist: Int64) {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(library(account: account))
        let songs = await add(["a.mp3", "b.mp3"], to: source, store: store)
        let otherSource = try await store.insertSource(library(.dropbox, title: "Dropbox"))
        let other = await add(["c.mp3"], to: otherSource, store: store)[0]
        try await store.recordPlay(trackId: songs[0], listenedSeconds: 90)
        try await store.recordPlay(trackId: other, listenedSeconds: 30)
        try await store.setFavorite(trackId: songs[1], true)
        let playlist = try await store.dbQueue.write { db -> Int64 in
            try db.execute(sql: "INSERT INTO playlist (title, kind) VALUES ('Mine', 'manual')")
            return db.lastInsertedRowID
        }
        for id in [songs[0], other, songs[1]] { try await store.addToPlaylist(playlistId: playlist, trackId: id) }
        return (store, source, songs, other, playlist)
    }

    private func add(_ names: [String], to source: Source, store: LibraryStore) async -> [Int64] {
        await RemotePlaylistIngest.persist(
            nodes: names.map { RemoteNode(id: "file:\($0)", title: $0, path: "file/\($0)", kind: .audio) },
            resolve: { ResolvedAsset(url: URL(string: "https://cloud.test/\($0.id)")!) },
            source: source, store: store).trackIDs
    }

    private func count(_ store: LibraryStore, _ table: String) async throws -> Int {
        try await store.dbQueue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
    }

    @Test func testRemovingALibraryDeletesNothing() async throws {
        let f = try await fixture()
        var before: [String: Int] = [:]
        let tables = ["source", "track", "asset", "play_history", "favorite", "playlist", "playlist_item"]
        for table in tables { before[table] = try await count(f.store, table) }
        try await f.store.removeSource(id: f.source.id!)
        for table in tables { #expect(try await count(f.store, table) == before[table], "\(table)") }
    }

    @Test func testARemovedLibraryIsGoneFromEverywhere() async throws {
        let f = try await fixture()
        try await f.store.removeSource(id: f.source.id!)
        #expect(try await f.store.allSources().map(\.title) == ["Dropbox"])
        #expect(try await f.store.allTrackRows().map(\.id) == [f.other])
        #expect(try await f.store.search("a.mp3").isEmpty)
        #expect(try await f.store.recentlyPlayedRows().map(\.id) == [f.other])
        #expect(try await f.store.favoriteRows().isEmpty)
        #expect(try await f.store.playlistItems(playlistId: f.playlist).map(\.id) == [f.other])
        #expect(try await f.store.playlistTrackIDs()[f.playlist] == [f.other])
        #expect(try await f.store.trackRow(id: f.songs[0]) == nil, "not from a restored queue or a mix either")
        #expect(try await f.store.remoteNodeIDsInLibrary(sourceKind: .box, nodeIDs: ["file:a.mp3"]).isEmpty,
                "Find offers it again instead of saying it's already added")
    }

    @Test func testAddingTheSameAccountBringsEverythingBack() async throws {
        let f = try await fixture()
        try await f.store.removeSource(id: f.source.id!)
        let again = try await f.store.insertSource(library(account: "ME@example.com", title: "My Box"))
        #expect(again.id == f.source.id)
        #expect(again.title == "My Box")
        #expect(try await f.store.allTrackRows().count == 3)
        #expect(Set(try await f.store.recentlyPlayedRows().map(\.id)) == [f.songs[0], f.other])
        #expect(try await f.store.favoriteRows().map(\.id) == [f.songs[1]])
        #expect(try await f.store.playlistItems(playlistId: f.playlist).map(\.id) == [f.songs[0], f.other, f.songs[1]])
        #expect(await add(["a.mp3"], to: again, store: f.store) == [f.songs[0]], "not a second copy")
    }

    @Test func testADifferentAccountStaysSeparate() async throws {
        let f = try await fixture()
        try await f.store.removeSource(id: f.source.id!)
        let other = try await f.store.insertSource(library(account: "someone@example.com"))
        #expect(other.id != f.source.id)
        #expect(try await f.store.allTrackRows().map(\.id) == [f.other])
    }

    /// Some sign-ins don't tell us the account's name; the drive's own file IDs still match.
    @Test func testSongsFromAnUnnamedAccountAreMatchedByFile() async throws {
        let f = try await fixture(account: nil)
        try await f.store.removeSource(id: f.source.id!)
        let again = try await f.store.insertSource(library(account: nil))
        #expect(again.id != f.source.id)
        #expect(await add(["a.mp3"], to: again, store: f.store) == [f.songs[0]])
        #expect(Set(try await f.store.recentlyPlayedRows().map(\.id)) == [f.songs[0], f.other])
        #expect(try await f.store.trackRow(id: f.songs[0])?.source?.id == again.id)
        #expect(await add(["a.mp3"], to: again, store: f.store) == [f.songs[0]], "and only once")
    }

    @Test func testAddingALocalFileAgainBringsItsHistoryBack() async throws {
        let store = try LibraryStore(inMemory: true)
        let old = try await store.insertSource(library(.local, account: nil, title: "Local Files"))
        let track = try await store.insertTrack(Track(
            id: nil, albumId: nil, sourceId: old.id!, title: "Mine", trackNo: 1, discNo: nil, durationSec: 100,
            codec: nil, sampleRate: nil, bitDepthOrBitrate: nil, sortKey: "0001", genre: nil))
        try await store.insertAsset(Asset(
            id: nil, trackId: track.id!, kind: .localRef, bookmark: nil, relPath: nil, remoteURL: "file:///old.mp3",
            altRemoteURL: nil, sizeBytes: 1_000, contentSampleHash: "hash", unsupportedReason: nil))
        try await store.recordPlay(trackId: track.id!, listenedSeconds: 60)
        try await store.removeSource(id: old.id!)

        #expect(try await store.firstSource(title: "Local Files", kind: .local) == nil)
        #expect(try await store.findExistingTrackId(sizeBytes: 1_000, durationSec: 100) == nil,
                "a hidden song must not make the import skip the file")
        let new = try await store.insertSource(library(.local, account: nil, title: "Local Files"))
        #expect(new.id != old.id, "adding one file must not bring back all the others")
        func reclaim() async throws -> Int64? {
            try await store.reclaimRemovedLocalTrack(
                sizeBytes: 1_000, durationSec: 100, contentSampleHash: "hash", sourceId: new.id!, albumId: nil,
                bookmark: Data([1]), remoteURL: "file:///new.mp3")
        }
        #expect(try await reclaim() == track.id)
        #expect(try await reclaim() == nil)
        let row = try #require(try await store.recentlyPlayedRows().first)
        #expect(row.source?.id == new.id)
        #expect(row.asset?.remoteURL == "file:///new.mp3")
    }

    /// Playlist edits count positions in the visible list.
    @Test func testEditingAPlaylistKeepsHiddenPlaces() async throws {
        let f = try await fixture()
        let more = await add(["d.mp3"], to: try #require(try await f.store.allSources().first { $0.kind == .dropbox }),
                             store: f.store)[0]
        try await f.store.addToPlaylist(playlistId: f.playlist, trackId: more)
        try await f.store.removeSource(id: f.source.id!)
        try await f.store.reorderPlaylist(id: f.playlist, from: 1, to: 0)
        #expect(try await f.store.playlistItems(playlistId: f.playlist).map(\.id) == [more, f.other])
        _ = try await f.store.insertSource(library())
        #expect(Set(try await f.store.playlistItems(playlistId: f.playlist).map(\.id))
            == [f.songs[0], f.songs[1], f.other, more])
    }

    @Test func testAFailedSignInNeverDeletesReturnedSongs() async throws {
        let f = try await fixture()
        try await f.store.removeSource(id: f.source.id!)
        let again = try await f.store.insertSource(library())
        try await f.store.discardNewSource(id: again.id!)
        #expect(try await count(f.store, "track") == 3)
        #expect(try await f.store.allSources().map(\.title) == ["Dropbox"])
        let empty = try await f.store.insertSource(library(.pCloud))
        try await f.store.discardNewSource(id: empty.id!)
        #expect(try await count(f.store, "source") == 2)
    }

    @Test func testUpdatingKeepsEveryRow() throws {
        let queue = try DatabaseQueue()
        try Schema.migrator(upTo: "v61").migrate(queue)
        try queue.write { db in
            try db.execute(sql: "INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit) VALUES ('box', 'Box', ?, 0, 0)", arguments: [Date()])
            try db.execute(sql: "INSERT INTO track (sourceId, title, sortKey) VALUES (1, 'T', 't')")
            try db.execute(sql: "INSERT INTO play_history (trackId, playedAt) VALUES (1, ?)", arguments: [Date()])
        }
        try Schema.migrator().migrate(queue)
        let (visible, plays) = try queue.read { db -> (Int?, Int?) in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM source WHERE removedAt IS NULL"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM play_history"))
        }
        #expect(visible == 1)
        #expect(plays == 1)
    }

    @Test func testEveryRemoveButtonAsksFirst() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        for path in ["Sources/Features/Sources/SourcesView.swift", "Sources/Features/Sources/SourceDetailView.swift"] {
            let text = try source(path)
            #expect(text.contains(".modifier(RemoveLibraryConfirmation("), "\(path)")
            #expect(!text.contains("deleteSource("), "\(path)")
            #expect(!text.contains("removeLibrary(source)"), "\(path) removes without asking")
        }
        let files = FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)
        for case let url as URL in try #require(files) where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains("store.deleteSource("), "\(url.lastPathComponent) deletes a library's rows")
        }
    }
}
