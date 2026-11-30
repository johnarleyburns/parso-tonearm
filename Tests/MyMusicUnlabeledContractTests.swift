import Foundation
import Testing

/// Owner request: a My Music scope named "Unlabeled" directly after Genres,
/// listing tracks that still need an artist/album so they can be fixed from
/// the same long-press Edit Track Info menu every other track row uses.
@Suite struct MyMusicUnlabeledContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testUnlabeledScopeFollowsGenres() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let genres = try #require(myMusic.range(of: "case genres = \"Genres\""))
        let unlabeled = try #require(myMusic.range(of: "case unlabeled = \"Unlabeled\""))
        #expect(genres.lowerBound < unlabeled.lowerBound,
            "Unlabeled must be declared after Genres so the scope chip appears there")
        #expect(myMusic.contains("case .unlabeled:"))
        #expect(myMusic.contains("UnlabeledTrackPolicy.rows(from: appState.allTracks)"))
    }

    @Test func testUnlabeledRowsUseTheSharedEditableTrackCollection() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let unlabeledRange = try #require(myMusic.range(of: "case .unlabeled:"))
        let bodyEnd = try #require(myMusic.range(of: "case .artists, .albums, .songs, .genres:",
                                                 range: unlabeledRange.upperBound..<myMusic.endIndex))
        let body = myMusic[unlabeledRange.upperBound..<bodyEnd.lowerBound]
        #expect(body.contains("MyMusicTrackCollection("),
            "Unlabeled must reuse the track collection that already attaches Edit Track Info")
        #expect(body.contains("mymusic.content.unlabeled"))

        let collection = try source("Sources/Features/MyMusic/MyMusicTrackCollection.swift")
        #expect(collection.contains(".trackContextMenu("),
            "every row in the Unlabeled list must keep the long-press edit menu")
    }

    @Test func testTrackRowsRemainLongPressEditableAcrossMyMusic() throws {
        for path in [
            "Sources/Features/MyMusic/MyMusicTrackCollection.swift",
            "Sources/Features/Library/LibraryView.swift",
            "Sources/Features/Playlists/PlaylistsView.swift",
        ] {
            let text = try source(path)
            #expect(text.contains(".trackContextMenu("), "\(path) lost its long-press track menu")
        }
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("appState?.metadataEditTrackRow = row"),
            "Edit Track Info must remain in the shared long-press menu")
    }
}
