import Foundation
import Testing

/// Owner report: Now Playing, Settings, Settings submenus, and Sound Index
/// showed two back chevrons, with different sizes/colors. There is now one
/// shared borderless chevron control; screens that own a NavigationStack hide the
/// system button and install it explicitly. HIG "Toolbars" asks for borderless
/// standalone symbols; only groups get a container.
@Suite struct BackButtonConsistencyTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testSharedBackButtonUsesTheDesignSystemSizeAndColor() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct BackChevronButton"))
        #expect(components.contains("foregroundStyle(Palette.accent)"))
        #expect(components.contains("frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)"))
        #expect(!components.contains("glassSurface(cornerRadius: 16.5)"),
                "a lone chevron must not get its own circle (HIG toolbar guidance)")
        #expect(components.contains("struct HeaderIconGroup"),
                "only multi-icon groups share a container")
    }

    @Test func testNowPlayingHasExactlyOneBackButton() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(nowPlaying.contains(".toolbar(.hidden, for: .navigationBar)"))
        let backs = nowPlaying.components(
            separatedBy: "BackChevronButton(identifier: \"np.back\")").count - 1
        #expect(backs == 1, "the stable top bar owns the only back affordance")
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
