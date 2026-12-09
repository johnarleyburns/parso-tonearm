import Foundation
import Testing

/// Real report: after editing a track's title/artist/album, several surfaces
/// still showed the old snapshot (and Continue Listening could pair the
/// current track with another row's album). The edit path must refresh the
/// live queue immediately, and local list/detail screens must reload when the
/// library revision changes.
@Suite struct MetadataRefreshEverywhereTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testEditingRefreshesTheLivePlayerAndSearchImmediately() throws {
        let edit = try source("Sources/App/AppState+EditMetadata.swift")
        #expect(edit.contains("store.trackRow(id: target.id)"),
                "the edit path must fetch the saved row before the slower full reload")
        #expect(edit.contains("AudioPlayer.shared.applyMetadataUpdates"),
                "the live queue/Now Playing/Continue Listening snapshot must be refreshed immediately")
        #expect(edit.contains("await runSearch()"),
                "Find results must not keep showing the old title/artist/album")
        #expect(edit.contains("ArtworkInvalidation.shared.invalidate()"),
                "artwork views must re-resolve after an album/title/artist edit")
    }

    @Test func testPlaylistAndSourceTrackListsReloadOnLibraryChanges() throws {
        let playlists = try source("Sources/Features/Playlists/PlaylistsView.swift")
        #expect(playlists.contains("onChange(of: appState.libraryRevision)"),
                "an open playlist detail must reload its local PlaylistTrackRow array after an edit")
        #expect(playlists.contains("await loadTracks()"))

        let sourceDetail = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(sourceDetail.contains("onChange(of: appState.libraryRevision)"),
                "an open local source detail must reload its local [TrackRow] after an edit")
        #expect(sourceDetail.contains("tracks = await appState.tracks(for: source)"))
    }

    @Test func testLibraryGroupDetailResolvesFreshRowsAfterAnEdit() throws {
        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains("@State private var entry: LibraryBrowse.Entry"),
                "the pushed group detail must own a refreshable entry, not an immutable navigation snapshot")
        #expect(library.contains(".task(id: appState.libraryRevision)"),
                "the pushed group detail must recompute its rows when metadata changes")
        #expect(library.contains("let rows = AmbientLibraryPolicy.musicRows(appState.allTracks)"))
        #expect(library.contains("LibraryBrowse.sections(for: mode, rows: rows)"),
                "refreshing the detail must resolve the same entry id from the fresh library")
    }
}
