import Foundation
import Testing

/// Jump Back In and Favorites now share a real My Music track list, lazily
/// rendered and keeping the context-menu options each scope needs.
@Suite struct MyMusicTrackCollectionContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testCollectionIsLazyAndUsesSharedTrackRows() throws {
        let collection = try source("Sources/Features/MyMusic/MyMusicTrackCollection.swift")
        #expect(collection.contains("LazyVStack"))
        #expect(collection.contains("TrackRowView(row: row, showArtwork: true"))
        #expect(collection.contains("showsDetailChevron: !tapsResumePlayback"),
                "My Music rows show the sheet disclosure unless the scope resumes playback")
        #expect(collection.contains(".trackContextMenu("))
        #expect(collection.contains("freshenedQueueStart(rows, startAt: index)"))
    }

    @Test func testJumpBackInKeepsRemoveAndFavoritesKeepsNeverRecommend() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("showRemoveFromJumpBackIn: true"))
        #expect(myMusic.contains("showNeverRecommend: true"))
    }
}
