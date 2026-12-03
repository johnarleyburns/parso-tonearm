import Foundation
import Testing

/// Owner request: dismissable sheets should all use a "<" in the upper-left
/// instead of only a top-right Done/Cancel or the drag gesture.
@Suite struct SheetDismissChromeTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testSharedSheetChromeExists() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct SheetDismissChrome"))
        #expect(components.contains("accessibilityIdentifier(\"sheet.dismiss\")"))
        #expect(components.contains("Image(systemName: \"chevron.left\")"))
    }

    @Test func testPrimarySheetsUseTheSharedBackChrome() throws {
        for path in [
            "Sources/Features/AppPresentations.swift",
            "Sources/Features/NowPlaying/NowPlayingView.swift",
            "Sources/Features/MyMusic/MyMusicView.swift",
            "Sources/Features/Listen/ListenView.swift",
            "Sources/Features/Sources/SourcesView.swift",
            "Sources/Features/Sources/SourceDetailView.swift",
            "Sources/Features/Playlists/PlaylistsView.swift",
            "Sources/Features/Settings/SettingsView.swift",
        ] {
            #expect(try source(path).contains(".sheetDismissChrome()"), "\(path) lacks sheet back chrome")
        }
    }
}
