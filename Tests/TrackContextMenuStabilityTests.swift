import Foundation
import Testing

/// Real report: long-pressing a track in My Music made the popup flash and
/// redisplay. Root cause is the same one already fixed for the Find toolbar
/// menu (§ #445): `TrackContextMenu` observed `AudioPlayer` and `AppState`
/// with `@EnvironmentObject`. `AudioPlayer.currentTime` publishes several
/// times a second while music plays, and `AppState`'s watch-transfer tick
/// publishes every few seconds for the app's whole lifetime, so the hosting
/// row rebuilt its context menu while it was open. The menu now reads the
/// stable singletons directly and no longer subscribes to that churn.
@Suite struct TrackContextMenuStabilityTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testContextMenuDoesNotObserveHighFrequencyObjects() throws {
        let components = try source("Sources/Features/Components.swift")
        let menuStart = try #require(components.range(of: "struct TrackContextMenu: ViewModifier {"))
        let menuEnd = try #require(components.range(
            of: "enum WatchTransferConfirmation",
            range: menuStart.upperBound..<components.endIndex))
        let menu = components[menuStart.lowerBound..<menuEnd.lowerBound]
        #expect(!menu.contains("@EnvironmentObject var"),
                "environment objects rebuilt the open menu on every playback/watch tick")
        #expect(!menu.contains("@ObservedObject var"))
        #expect(menu.contains("AppState.shared"),
                "actions read the stable shared app state without subscribing to it")
        #expect(menu.contains("AudioPlayer.shared"),
                "actions read the stable shared player without subscribing to it")
        #expect(components.contains("watch-transfer tick"),
                "the reason for the non-observing shape is documented at the fix")
    }

    @Test func testTrackRowsAndMyMusicListDoNotSubscribeToPlaybackTicks() throws {
        let components = try source("Sources/Features/Components.swift")
        let rowStart = try #require(components.range(of: "struct TrackRowView: View {"))
        let rowEnd = try #require(components.range(of: "enum TimeFmt", range: rowStart.upperBound..<components.endIndex))
        let row = components[rowStart.lowerBound..<rowEnd.lowerBound]
        #expect(!row.contains("@EnvironmentObject var player: AudioPlayer"),
                "TrackRowView never reads the player; observing it redrew every row on each tick")

        let collection = try source("Sources/Features/MyMusic/MyMusicTrackCollection.swift")
        #expect(!collection.contains("@EnvironmentObject private var player: AudioPlayer"))
        #expect(collection.contains("AudioPlayer.shared.play("))
    }
}
