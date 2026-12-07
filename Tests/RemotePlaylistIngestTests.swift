import Foundation
import Testing
@testable import TonearmCore

@Suite struct RemotePlaylistIngestTests {
    @Test func testPersistsInOrderDeduplicatesAndKeepsCredentialsTransient() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(
            id: nil, kind: .webDAV, iaIdentifier: nil, originalURL: nil, title: "Server",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false))
        let nodes = (1...3).map {
            RemoteNode(id: "\($0)", title: "Track \($0)", path: "/\($0).mp3", kind: .audio)
        }
        let resolve: @Sendable (RemoteNode) async throws -> ResolvedAsset = { node in
            ResolvedAsset(url: URL(string: "https://example.test\(node.path)")!,
                          headers: ["Authorization": "secret"], sizeBytes: 10)
        }
        let first = await RemotePlaylistIngest.persist(nodes: nodes, resolve: resolve,
                                                       source: source, store: store)
        #expect(first.trackIDs.count == 3)
        #expect(first.skipped == 0)
        let second = await RemotePlaylistIngest.persist(nodes: nodes, resolve: resolve,
                                                        source: source, store: store)
        #expect(second.trackIDs == first.trackIDs)
        let rows = try await store.tracks(forSource: source.id!)
        #expect(rows.count == 3)
        #expect(rows.allSatisfy { $0.asset?.transientRemoteHeaders.isEmpty == true })
        // Real bug fix: the provider-native node id/path MUST survive a save
        // (unlike the transient credentials above) — without it, nothing can
        // ever re-authenticate this asset again in the background. See
        // `Asset.remoteNodeID`'s doc / docs/plans/remote-sparse-indexing.md.
        for (index, row) in rows.enumerated() {
            #expect(row.asset?.remoteNodeID == "\(index + 1)")
            #expect(row.asset?.remoteNodePath == "/\(index + 1).mp3")
        }
    }

    /// Real report: a Google Drive/Dropbox track played fine once (straight from browsing, where
    /// `RemoteTrackRowFactory` sets `Asset.remoteContentType` on the in-memory row), then never
    /// played again once persisted to the library and replayed from its now-complete cache —
    /// `RemotePlaylistIngest.persist`'s own `Asset(...)` never carried `node.contentType` through
    /// at all, so every DB-backed row lost the one format hint AVFoundation has for an
    /// extensionless cloud-drive stream URL.
    @Test func testPersistCarriesTheProvidersContentTypeOntoTheSavedAsset() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(
            id: nil, kind: .googleDrive, iaIdentifier: nil, originalURL: nil, title: "Drive",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false))
        var node = RemoteNode(id: "file-1", title: "Song", path: "/file-1", kind: .audio)
        node.contentType = "audio/mp4"

        let result = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in
            ResolvedAsset(url: URL(string: "https://example.test/alt=media")!)
        }, source: source, store: store)
        #expect(result.trackIDs.count == 1)

        let rows = try await store.tracks(forSource: source.id!)
        #expect(rows.first?.asset?.remoteContentType == "audio/mp4")
    }

    /// Real report: re-browsing to and replaying the same Dropbox/Google Drive file created a
    /// genuine duplicate track, rather than finding the one already imported, and the duplicate
    /// then got favorited separately too ("it shows as not favorited" the second time, "clicking
    /// favorites again creates another duplicate entry"). Simulates the second `persist` call
    /// getting back a DIFFERENT resolved URL for the exact same provider node — the stable
    /// identity (`node.id`) must still be recognized as the same track, not a new one.
    @Test func testSameNodeIDWithADifferentResolvedURLIsNotDuplicated() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(
            id: nil, kind: .dropbox, iaIdentifier: nil, originalURL: nil, title: "Dropbox",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false))
        let node = RemoteNode(id: "stable-drive-id-42", title: "Song", path: "/song.mp3", kind: .audio)

        let first = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in
            ResolvedAsset(url: URL(string: "https://example.test/first-temp-link")!)
        }, source: source, store: store)
        #expect(first.trackIDs.count == 1)

        // Same node, a completely different resolved URL (e.g. a fresh, differently-signed temp
        // link) -- must still resolve to the SAME track, not a second one.
        let second = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in
            ResolvedAsset(url: URL(string: "https://example.test/second-temp-link")!)
        }, source: source, store: store)
        #expect(second.trackIDs == first.trackIDs, "the same provider node must never be duplicated")

        let rows = try await store.tracks(forSource: source.id!)
        #expect(rows.count == 1, "must still be exactly one track, not two")
        #expect(rows.first?.asset?.remoteURL == "https://example.test/second-temp-link",
                       "the stored locator should refresh to the latest resolve, not stay stuck on the first")
    }

    @Test func testResolveFailureSkipsOnlyThatNode() async throws {
        enum Failure: Error { case expected }
        let store = try LibraryStore(inMemory: true)
        let source = try await store.insertSource(Source(
            id: nil, kind: .webDAV, iaIdentifier: nil, originalURL: nil, title: "Server",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false))
        let nodes = [RemoteNode(id: "ok", title: "OK", path: "/ok", kind: .audio),
                     RemoteNode(id: "bad", title: "Bad", path: "/bad", kind: .audio)]
        let result = await RemotePlaylistIngest.persist(nodes: nodes, resolve: { node in
            if node.id == "bad" { throw Failure.expected }
            return ResolvedAsset(url: URL(string: "https://example.test/ok")!)
        }, source: source, store: store)
        #expect(result.trackIDs.count == 1)
        #expect(result.skipped == 1)
    }

    // MARK: - Jamendo durable catalog identity

    private func source(_ kind: SourceKind, in store: LibraryStore) async throws -> Source {
        try await store.insertSource(Source(
            id: nil, kind: kind, iaIdentifier: nil, originalURL: nil, title: "Src",
            addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
            licenseText: nil, memberCapHit: false))
    }

    private func jamendoSource(in store: LibraryStore) async throws -> Source {
        try await source(.jamendoGenre, in: store)
    }

    @Test func testJamendoIngestCreatesDurableCatalogLocatorFromProviderNodeID() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let node = RemoteNode(id: "99123", title: "Song", path: "track/99123", kind: .audio)
        let stream = URL(string: "https://stream.example.test/?trackid=99123&format=mp32")!
        _ = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in ResolvedAsset(url: stream) },
                                               source: source, store: store)
        let row = try await store.blendCatalogTrack(key: BlendCatalogTrack.jamendoKey(trackID: "99123"))
        #expect(row?.sourceKind == .jamendo)
        #expect(row?.providerTrackID == "99123")
        #expect(row?.cachedURL == stream.absoluteString)
        #expect(row?.state == .unindexed)
        #expect(row?.audioLocator() == .jamendo(trackID: "99123", cachedURL: stream, expiry: nil))
    }

    /// Jamendo nodes carry real artist metadata, but the generic remote
    /// track/album shape does not. Persist that credit so Listen's shelves and
    /// generated summary never collapse imported Jamendo tracks into
    /// "Unknown Artist".
    @Test func testJamendoIngestAttachesTheRealArtistCredit() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let node = RemoteNode(
            id: "99123", title: "Broken Heart", path: "track/99123", kind: .audio,
            metadata: RemoteTrackMetadata(
                title: "Broken Heart", artist: "Kirill Kharchenko",
                album: "Broken Heart"))
        let result = await RemotePlaylistIngest.persist(
            nodes: [node],
            resolve: { _ in ResolvedAsset(url: URL(string: "https://stream.example.test/99123")!) },
            source: source, store: store)
        let trackID = try #require(result.trackIDs.first)
        let row = try #require(try await store.trackRow(id: trackID))
        #expect(row.artist?.name == "Kirill Kharchenko")
        #expect(TrackArtistDisplayPolicy.artistName(for: row) == "Kirill Kharchenko")
    }

    @Test func testInvalidJamendoNodeIDsAreSkippedButNonJamendoIsNotValidated() async throws {
        let store = try LibraryStore(inMemory: true)
        let jamendo = try await jamendoSource(in: store)
        let url = URL(string: "https://stream.example.test/x")!
        let bad = ["", "  ", "abc", "12x"].map { RemoteNode(id: $0, title: "T", path: "p/\($0)", kind: .audio) }
        let result = await RemotePlaylistIngest.persist(nodes: bad, resolve: { _ in ResolvedAsset(url: url) },
                                                        source: jamendo, store: store)
        #expect(result.skipped == bad.count)
        #expect(result.trackIDs.isEmpty)

        let other = try await source(.iaItem, in: store)
        let node = RemoteNode(id: "abc", title: "T", path: "/abc.mp3", kind: .audio)
        let ok = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in ResolvedAsset(url: url) },
                                                    source: other, store: store)
        #expect(ok.skipped == 0)
        #expect(ok.trackIDs.count == 1)
    }

    @Test func testNonJamendoRemoteIngestDoesNotCreateJamendoCatalogRow() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await source(.iaItem, in: store)
        let node = RemoteNode(id: "99123", title: "Song", path: "/99123.mp3", kind: .audio)
        _ = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in
            ResolvedAsset(url: URL(string: "https://example.test/99123.mp3")!)
        }, source: source, store: store)
        let row = try await store.blendCatalogTrack(key: BlendCatalogTrack.jamendoKey(trackID: "99123"))
        #expect(row == nil)
    }

    @Test func testJamendoCatalogCompanionFailureDoesNotReportTheNodeAsPersisted() async throws {
        struct Boom: Error {}
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let node = RemoteNode(id: "99123", title: "Song", path: "track/99123", kind: .audio)
        let result = await RemotePlaylistIngest.persist(
            nodes: [node], resolve: { _ in ResolvedAsset(url: URL(string: "https://stream.example.test/?trackid=99123")!) },
            source: source, store: store, catalogUpsert: { _, _, _ in throw Boom() })
        #expect(result.skipped == 1)
        #expect(result.trackIDs.isEmpty)
        let tracks = try await store.tracks(forSource: source.id!)
        #expect(tracks.isEmpty)
        let row = try await store.blendCatalogTrack(key: BlendCatalogTrack.jamendoKey(trackID: "99123"))
        #expect(row == nil)
    }

    @Test func testJamendoReimportWithRefreshedURLKeepsOneTrackAndRefreshesOnlyCacheData() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let node = RemoteNode(id: "99123", title: "Song", path: "track/99123", kind: .audio)
        let old = URL(string: "https://old.example/?trackid=99123")!
        let fresh = URL(string: "https://new.example/?trackid=99123")!
        let first = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in ResolvedAsset(url: old) },
                                                       source: source, store: store)
        let trackID = try #require(first.trackIDs.first)
        let key = BlendCatalogTrack.jamendoKey(trackID: node.id)
        let second = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in ResolvedAsset(url: fresh) },
                                                        source: source, store: store)
        #expect(second.trackIDs == [trackID])
        #expect(second.skipped == 0)
        let rows = try await store.tracks(forSource: try #require(source.id))
        #expect(rows.count == 1)
        let freshRow = try await store.trackRow(id: trackID)
        #expect(freshRow?.asset?.remoteURL == fresh.absoluteString)
        let catalogRow = try await store.blendCatalogTrack(key: key)
        let catalog = try #require(catalogRow)
        #expect(catalog.cachedURL == fresh.absoluteString)
    }

    @Test func testSameURLDifferentJamendoNodeIDsRemainDistinctTracks() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let a = RemoteNode(id: "1", title: "A", path: "track/1", kind: .audio)
        let b = RemoteNode(id: "2", title: "B", path: "track/2", kind: .audio)
        let url = URL(string: "https://same.example/stream")!
        let result = await RemotePlaylistIngest.persist(nodes: [a, b], resolve: { _ in ResolvedAsset(url: url) },
                                                        source: source, store: store)
        #expect(result.trackIDs.count == 2)
        let rows = try await store.tracks(forSource: try #require(source.id))
        #expect(rows.count == 2)
    }

    @Test func testCatalogRefreshFailureDoesNotPartiallyRefreshAssetOrReportImportSuccess() async throws {
        struct Boom: Error {}
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let node = RemoteNode(id: "99123", title: "Song", path: "track/99123", kind: .audio)
        let old = URL(string: "https://old.example/?trackid=99123")!
        let first = await RemotePlaylistIngest.persist(nodes: [node], resolve: { _ in ResolvedAsset(url: old) },
                                                       source: source, store: store)
        let trackID = try #require(first.trackIDs.first)
        let second = await RemotePlaylistIngest.persist(
            nodes: [node], resolve: { _ in ResolvedAsset(url: URL(string: "https://new.example/?trackid=99123")!) },
            source: source, store: store, catalogUpsert: { _, _, _ in throw Boom() })
        #expect(second.skipped == 1)
        #expect(second.trackIDs.isEmpty)
        let oldRow = try await store.trackRow(id: trackID)
        #expect(oldRow?.asset?.remoteURL == old.absoluteString)
        let rows = try await store.tracks(forSource: try #require(source.id))
        #expect(rows.count == 1)
    }

    /// Jamendo's `album_image` is a plain, public CDN URL. Persisting it is
    /// what lets My Music, Now Playing, the mini player and the queue show the
    /// same cover Find already shows from the transient browse row.
    @Test func testJamendoIngestPersistsThePublicAlbumImageURL() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let art = URL(string: "https://cdn.example.test/albums/42.jpg")!
        let node = RemoteNode(
            id: "99123", title: "Song", path: "track/99123", kind: .audio,
            metadata: RemoteTrackMetadata(
                title: "Song", artist: "Artist", album: "Album",
                artwork: RemoteArtwork(id: "42", url: art)))
        let result = await RemotePlaylistIngest.persist(
            nodes: [node],
            resolve: { _ in ResolvedAsset(url: URL(string: "https://stream.example.test/99123")!) },
            source: source, store: store)
        let trackID = try #require(result.trackIDs.first)
        let row = try #require(try await store.trackRow(id: trackID))
        #expect(row.asset?.persistedArtworkURL == art.absoluteString)
    }

    @Test func testJamendoRefreshUpdatesThePersistedAlbumImageURL() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await jamendoSource(in: store)
        let firstArt = URL(string: "https://cdn.example.test/albums/old.jpg")!
        let freshArt = URL(string: "https://cdn.example.test/albums/new.jpg")!
        func node(_ artwork: RemoteArtwork) -> RemoteNode {
            RemoteNode(
                id: "99123", title: "Song", path: "track/99123", kind: .audio,
                metadata: RemoteTrackMetadata(title: "Song", artwork: artwork))
        }
        let first = await RemotePlaylistIngest.persist(
            nodes: [node(RemoteArtwork(id: "42", url: firstArt))],
            resolve: { _ in ResolvedAsset(url: URL(string: "https://stream.example.test/99123")!) },
            source: source, store: store)
        let trackID = try #require(first.trackIDs.first)
        _ = await RemotePlaylistIngest.persist(
            nodes: [node(RemoteArtwork(id: "42", url: freshArt))],
            resolve: { _ in ResolvedAsset(url: URL(string: "https://fresh.example.test/99123")!) },
            source: source, store: store)
        let row = try #require(try await store.trackRow(id: trackID))
        #expect(row.asset?.persistedArtworkURL == freshArt.absoluteString)
    }

    /// Other providers can return authenticated or expiring artwork URLs.
    /// Only Jamendo's public CDN URL is safe to write to the database.
    @Test func testNonJamendoIngestDoesNotPersistProviderArtworkURL() async throws {
        let store = try LibraryStore(inMemory: true)
        let source = try await source(.webDAV, in: store)
        let art = URL(string: "https://private.example.test/temporary-cover.jpg")!
        let node = RemoteNode(
            id: "track-1", title: "Song", path: "/song.mp3", kind: .audio,
            metadata: RemoteTrackMetadata(
                title: "Song", artwork: RemoteArtwork(id: "cover", url: art)))
        let result = await RemotePlaylistIngest.persist(
            nodes: [node],
            resolve: { _ in ResolvedAsset(url: URL(string: "https://example.test/song.mp3")!,
                                          headers: ["Authorization": "Bearer secret"]) },
            source: source, store: store)
        let trackID = try #require(result.trackIDs.first)
        let row = try #require(try await store.trackRow(id: trackID))
        #expect(row.asset?.persistedArtworkURL == nil)
    }
}
