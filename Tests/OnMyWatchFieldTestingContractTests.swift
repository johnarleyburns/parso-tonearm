import Foundation
import Testing

/// My Music > On My Watch field-testing cleanup. Source-level because the view
/// lives in the app-only `Sources/Features` target.
@Suite struct OnMyWatchFieldTestingContractTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testOfflineSyncGuidanceAppearsAboveTheList() throws {
        let music = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let hint = "You can download any track to your watch and listen offline, it is recommended you turn OFF bluetooth and connect both watch and phone to the same wifi for best syncing of tracks from the phone to the watch"
        #expect(music.contains(hint))
        let hintRange = try #require(music.range(of: hint))
        let firstRowRange = try #require(music.range(of: "ForEach(appState.watchManagement.watchTracks"))
        #expect(hintRange.lowerBound < firstRowRange.lowerBound,
                "the guidance belongs above every On My Watch row")
    }

    @Test func testDeleteIsASwipeActionWithConfirmation() throws {
        let music = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(music.contains(".swipeActions(edge: .trailing, allowsFullSwipe: false)"))
        #expect(music.contains("mymusic.watch.play."),
                "each downloaded watch item has a play button")
        #expect(music.contains("Keep the Platterhead app open on your watch to speed up transfers."))
        #expect(music.contains("Button(role: .destructive) { removal = row }"))
        #expect(music.contains("Remove from Apple Watch?"),
                "the existing confirmation dialog remains the destructive gate")
        #expect(!music.contains("Button(role: .destructive) { removal = row } label: {\n                            Image(systemName: \"trash\")"),
                "the old inline delete button is gone")
    }

    @Test func testInstalledRowsShowArtistAlbumInsteadOfTheOldCaption() throws {
        let music = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(!music.contains("Text(\"Installed on Apple Watch\")"))
        #expect(music.contains("row.artistAndAlbumText"))
        #expect(!music.contains("Image(systemName: row.isInstalled ? \"checkmark.circle.fill\" : \"applewatch\")"),
                "the installed checkmark is gone")
        #expect(music.contains("appState.phoneDownloadState(for: artworkRow) == .downloaded"),
                "the row shows phone artwork when the track is installed on the phone")
    }

    @Test func testWatchRowCarriesLibraryMetadata() throws {
        let presenter = try source("Sources/WatchSync/PhoneWatchManagementPresenter.swift")
        #expect(presenter.contains("public var artworkRow: TrackRow?"))
        #expect(presenter.contains("public var artistAndAlbumText: String?"))
        let runtime = try source("Sources/App/Watch/PhoneWatchRuntime.swift")
        #expect(runtime.contains("var trackRows: [String: TrackRow] = [:]"))
        #expect(runtime.contains("trackRows: trackRows"))
    }
}
