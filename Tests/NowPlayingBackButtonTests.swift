import Foundation
import Testing

/// Owner report: Now Playing put "Back" in the top-right overflow menu, where
/// it was easy to miss. Every dismissable screen should expose the same "<"
/// affordance in the upper-left. Now Playing keeps it in its stable top bar
/// rather than navigation-bar toolbar content: UIKit re-collected that toolbar
/// on every playback publish and reset the open actions menu.
@Suite struct NowPlayingBackButtonTests {
    @Test func testBackLivesInTheStableTopLeadingBar() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/NowPlaying/NowPlayingView.swift"),
            encoding: .utf8)
        #expect(source.contains(".safeAreaInset(edge: .top"))
        #expect(source.contains("NowPlayingTopBar"))
        #expect(source.contains("BackChevronButton(identifier: \"np.back\")"))
        // Exactly one back affordance: the system bar stays hidden.
        #expect(source.contains(".toolbar(.hidden, for: .navigationBar)"))
        // The old overflow-menu Back item must not remain as a duplicate.
        #expect(!source.contains("Label(\"Back\", systemImage: \"chevron.down\")"))
    }
}
