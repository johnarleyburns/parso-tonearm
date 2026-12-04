import Foundation
import Testing

/// Owner report: Now Playing put "Back" in the top-right overflow menu, where
/// it was easy to miss. Every dismissable screen should expose the same "<"
/// affordance in the upper-left; Now Playing is a pushed destination, so it
/// uses a top-bar leading item rather than a modal sheet close button.
@Suite struct NowPlayingBackButtonTests {
    @Test func testBackLivesInTopLeadingToolbar() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/NowPlaying/NowPlayingView.swift"),
            encoding: .utf8)
        #expect(source.contains("ToolbarItem(placement: .topBarLeading)"))
        #expect(source.contains("BackChevronButton(identifier: \"np.back\")"))
        // Exactly one back affordance: the system button stays hidden.
        #expect(source.contains(".navigationBarBackButtonHidden(true)"))
        // The old overflow-menu Back item must not remain as a duplicate.
        #expect(!source.contains("Label(\"Back\", systemImage: \"chevron.down\")"))
    }
}
