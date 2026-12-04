import Foundation
import Testing

/// Owner report: Now Playing, Settings, Settings submenus, and Sound Index
/// showed two back chevrons, with different sizes/colors. There is now one
/// shared glass-chevron control; screens that own a NavigationStack hide the
/// system button and install it explicitly.
@Suite struct BackButtonConsistencyTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testSharedBackButtonUsesTheDesignSystemSizeAndColor() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct BackChevronButton"))
        #expect(components.contains("foregroundStyle(Palette.accent)"))
        #expect(components.contains("frame(width: 33, height: 33)"))
        #expect(components.contains("glassSurface(cornerRadius: 16.5)"))
    }

    @Test func testNowPlayingHasExactlyOneBackButton() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(nowPlaying.contains(".navigationBarBackButtonHidden(true)"))
        #expect(nowPlaying.contains("BackChevronButton(identifier: \"np.back\")"))
        #expect(!nowPlaying.contains("Label(\"Back\", systemImage: \"chevron.down\")"))
    }

    @Test func testSettingsDoesNotLayerSheetChromeOverItsOwnNavigationStack() throws {
        let settings = try source("Sources/Features/Settings/SettingsView.swift")
        #expect(!settings.contains(".sheetDismissChrome()"))
        #expect(settings.contains("BackChevronButton(identifier: \"settings.back\")"))
        let playback = try source("Sources/Features/Settings/SettingsView+LibrarySections.swift")
        let about = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        #expect(playback.contains(".backChevronToolbar()"))
        #expect(about.contains(".backChevronToolbar()"))
    }

    @Test func testSoundIndexUsesTheSharedBackButtonWithoutSheetChrome() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(!myMusic.contains("IndexStatusView(model: indexStatusModel).sheetDismissChrome()"))
        let index = try source("Sources/Features/Discovery/IndexStatusView.swift")
        #expect(index.contains("BackChevronButton { dismiss() }"))
    }
}
