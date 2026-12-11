import Foundation
import Testing

/// Real report: menus and context menus flashed while music was playing. `AudioPlayer.currentTime`
/// publishes every 0.5 seconds, and `AppState`'s watch-transfer tick publishes every few seconds, so
/// any menu hosted by a view that observes those objects was rebuilt while open. These source
/// contracts pin the same non-observing shape already used by `TrackContextMenu`/`FindModeMenu`:
/// extracted menus/modifiers read `AudioPlayer.shared`/`AppState.shared` and never subscribe.
@Suite struct MenuStabilityTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func block(_ text: String, from startMarker: String, to endMarker: String) throws -> Substring {
        let start = try #require(text.range(of: startMarker))
        let end = try #require(text.range(of: endMarker, range: start.upperBound..<text.endIndex))
        return text[start.lowerBound..<end.lowerBound]
    }

    private func expectNonObserving(_ menu: Substring) {
        #expect(!menu.contains("@EnvironmentObject"),
                "an open menu must not subscribe to app/player churn and redraw itself")
        #expect(!menu.contains("@ObservedObject"),
                "an open menu must not subscribe to app/player churn and redraw itself")
    }

    @Test func testNowPlayingMenusAreExtractedAndNonObserving() throws {
        let text = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        let actions = try block(text, from: "private struct NowPlayingActionsMenu: View",
                                to: "private struct NowPlayingArtworkContextMenu: ViewModifier")
        expectNonObserving(actions)
        #expect(actions.contains("AudioPlayer.shared"))
        #expect(actions.contains("AppState.shared"))
        #expect(actions.contains("15 minutes"))
        #expect(text.contains("NowPlayingActionsMenu("))
        #expect(text.contains(".equatable()"),
                "the toolbar menu should be equatable so playback ticks cannot rebuild it")

        let artworkStart = try #require(text.range(of: "private struct NowPlayingArtworkContextMenu: ViewModifier"))
        expectNonObserving(text[artworkStart.lowerBound...])
        #expect(text.contains("NowPlayingArtworkContextMenu("))
    }

    @Test func testUpNextQueueMenusDoNotObservePlaybackTicks() throws {
        let text = try source("Sources/Features/NowPlaying/UpNextView.swift")
        let row = try block(text, from: "private struct QueueRow: View {",
                            to: "private struct WhyThisTrackModifier")
        #expect(!row.contains("@EnvironmentObject var player: AudioPlayer"),
                "QueueRow only performs actions; observing the player rebuilt an open row menu")
        #expect(row.contains("AudioPlayer.shared"))

        let menu = try block(text, from: "private struct QueueRowContextMenu: ViewModifier",
                             to: "private struct QueueRow: View {")
        expectNonObserving(menu)
        #expect(menu.contains("AudioPlayer.shared"))
        #expect(text.contains(".modifier(QueueRowContextMenu("))
    }

    @Test func testLibraryAlbumMenuIsExtractedAndDetailDoesNotObservePlayback() throws {
        let text = try source("Sources/Features/Library/LibraryView.swift")
        // Internal, not private: unified search's navigation destination
        // constructs this from Find and My Music.
        let detail = try block(text, from: "struct LibraryGroupDetailView: View {",
                               to: "struct SectionHeader: View {")
        #expect(!detail.contains("@EnvironmentObject var player: AudioPlayer"),
                "the album detail only performs playback actions; observing currentTime rebuilt its menu")
        #expect(detail.contains("AudioPlayer.shared.play"))
        #expect(detail.contains("LibraryAlbumActionsMenu("))

        let menu = try block(text, from: "private struct LibraryAlbumActionsMenu: View",
                             to: "struct LibraryGroupDetailView: View {")
        expectNonObserving(menu)
    }

    @Test func testPlaylistDetailAndPlaylistRowsUseNonObservingMenus() throws {
        let text = try source("Sources/Features/Playlists/PlaylistsView.swift")
        let detail = try block(text, from: "struct PlaylistDetailView: View {",
                               to: "private struct PlaylistOverflowMenu: View")
        #expect(!detail.contains("@EnvironmentObject var player: AudioPlayer"),
                "the playlist detail only performs playback actions; observing currentTime rebuilt its menu")
        #expect(detail.contains("AudioPlayer.shared.play"))
        #expect(detail.contains("PlaylistOverflowMenu("))

        let detailMenu = try block(text, from: "private struct PlaylistOverflowMenu: View",
                                   to: "private struct PlaylistRowContextMenu: ViewModifier")
        expectNonObserving(detailMenu)

        let rowMenu = try block(text, from: "private struct PlaylistRowContextMenu: ViewModifier",
                                to: "private struct PlaylistNavigationRow: View")
        expectNonObserving(rowMenu)
        #expect(text.contains(".modifier(PlaylistRowContextMenu("))
    }

    @Test func testJamendoRowsUseANonObservingContextMenu() throws {
        let text = try source("Sources/Features/Sources/JamendoBrowseView.swift")
        let browse = try block(text, from: "struct JamendoBrowseView: View {",
                               to: "private struct JamendoTrackContextMenu: ViewModifier")
        #expect(!browse.contains("@EnvironmentObject var player: AudioPlayer"),
                "Jamendo browsing only opens the detail sheet; observing currentTime rebuilt its row menu")
        #expect(!browse.contains("AudioPlayer.shared.play"),
                "a Jamendo row opens the shared detail sheet, which performs the playback action")
        #expect(browse.contains("detail = FindTrackDetails.remote("))

        let menu = try block(text, from: "private struct JamendoTrackContextMenu: ViewModifier",
                             to: "private struct JamendoBrowseGenrePicker")
        expectNonObserving(menu)
        #expect(text.contains(".modifier(JamendoTrackContextMenu {"))
    }

    @Test func testLibrariesContextMenusAreNonObservingModifiers() throws {
        let text = try source("Sources/Features/Sources/SourcesView.swift")
        let start = try #require(text.range(of: "private struct SourceRowContextMenu: ViewModifier"))
        let menu = text[start.lowerBound...]
        expectNonObserving(menu)
        #expect(menu.contains("AppState.shared"))
        let uses = text.components(separatedBy: ".modifier(SourceRowContextMenu(").count - 1
        #expect(uses == 2, "both local-folder and remote-provider rows must use the stable menu")
    }

    @Test func testSourceOverflowMenuStaysStableAcrossAppStateTicks() throws {
        let text = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(text.contains("extension SourceOverflowMenu: @MainActor Equatable"),
                "the extracted menu must ignore parent view rebuilds when its own inputs are unchanged")
        #expect(text.contains("SourceOverflowMenu(") && text.contains(".equatable()"))
    }
}
