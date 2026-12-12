import Foundation
import Testing

/// Contracts for the 2026-12 App Store polish pass: compact list rows, the
/// wide iPad Now Playing layout, and real (non-ambient) screenshot media.
@Suite struct AppStorePolishContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testPhoneTrackRowsUseTheCompactDensity() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct MediaRowText: View"))
        #expect(components.contains(".font(Typography.body)"))
        #expect(components.contains(".font(Typography.footnote)"))
        #expect(components.contains(".padding(.vertical, Metrics.rowVerticalPadding)"))
        #expect(components.contains(".frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)"))

        let library = try source("Sources/Features/Library/LibraryView.swift")
        #expect(library.contains(".padding(.vertical, Metrics.rowVerticalPadding)"))
        #expect(library.contains(".frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)"))

        let creativeCommons = try source("Sources/Features/Find/CreativeCommonsFindView.swift")
        #expect(creativeCommons.contains("MediaRowText("))
        #expect(creativeCommons.contains(".padding(.vertical, Metrics.rowVerticalPadding)"))
    }

    @Test func testWatchListsUseCompactRows() throws {
        let home = try source("WatchApp/Views/WatchRootView.swift")
        #expect(home.contains("Text(title).font(WatchTypography.footnote)"))
        #expect(home.contains(".listRowInsets(EdgeInsets(top: 1"))
        #expect(home.contains(".padding(.vertical, 1)"))

        let collection = try source("WatchApp/Views/WatchCollectionViews.swift")
        #expect(collection.contains("Text(title).font(WatchTypography.footnote)"))
        #expect(collection.contains(".padding(.vertical, 1)"))

        let queue = try source("WatchApp/Views/WatchUpNextView.swift")
        #expect(queue.contains("Text(title).font(WatchTypography.footnote)"))
    }

    @Test func testIPadNowPlayingUsesAWideTwoColumnLayout() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(nowPlaying.contains("@Environment(\\.horizontalSizeClass)"))
        #expect(nowPlaying.contains("horizontalSizeClass == .regular"))
        #expect(nowPlaying.contains("regularWidthLayout"))
        #expect(nowPlaying.contains("frame(width: 560, height: 560)"),
                "the iPad cover should be a large square, not a phone-width column")
        #expect(nowPlaying.contains("compactWidthLayout"))
    }

    @Test func testWatchScreenshotsUseRealMusicNotAmbient() throws {
        let seeder = try source("WatchApp/WatchFixtureSeeder.swift")
        #expect(seeder.contains("real-music-watch-fixture"))
        #expect(seeder.contains("St. Louis Blues"))
        #expect(!seeder.contains("ambient-ocean"))

        let script = try source("scripts/generate-app-store-screenshots.sh")
        #expect(script.contains("real-music-watch-fixture"))
        #expect(script.contains("PlatterheadScreenshotNowPlayingReady"))
        let appState = try source("Sources/App/AppState+Screenshots.swift")
        #expect(appState.contains("seedRealScreenshotTrack"))
        #expect(appState.contains(".managedCopy"))
        #expect(script.contains("capture_ios_when_ready"))
        #expect(script.contains("-PlatterheadScreenshotLanguage"))
        #expect(appState.contains("seedLanguageScreenshotTrack"))
        #expect(appState.contains("api.tracks(language:"))
        #expect(appState.contains("ScreenshotAutomation.screenshotLanguage"))
        #expect(appState.contains("seedBundledScreenshotTrack"))
        #expect(appState.contains("screenshot-music-de-allerseelen"))
        #expect(appState.contains("National Jukebox"))
        #expect(appState.contains("screenshot-art-en-st-louis-blues"))
        #expect(script.contains("screenshot-art-en-st-louis-blues"),
                "the real English fallback cover must be staged for every language")
        #expect(appState.contains("albumImage?.isEmpty == false"),
                "screenshot seeds must prefer Jamendo rows that carry real album art")
        let englishArt = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/screenshot-art-en-st-louis-blues.jpg")
        #expect(FileManager.default.fileExists(atPath: englishArt.path),
                "the English Now Playing capture needs its real artwork fixture")
        #expect(script.contains("prepare_ios_music"))
        #expect(script.contains("screenshot-music-de-still-wie-die-nacht"))
        _ = try source("Tests/Fixtures/SCREENSHOT-MUSIC.md")

        let watchNow = try source("WatchApp/Views/WatchNowPlayingView.swift")
        #expect(watchNow.contains("displayOutputName"))
        #expect(watchNow.contains("String(localized: \"Speaker\")"))
        #expect(watchNow.contains("ViewThatFits(in: .horizontal)"),
                "the localized output pill must not truncate on a small watch")
        #expect(script.contains("prepare_watch_music"))
        #expect(script.contains("SCREENSHOT_TRACK_TITLE"))
        #expect(script.contains("prepare_watch_music \"$watch_app\" || true"),
                "an optional Jamendo fetch must never abort the watch capture")
        #expect(script.contains("return 0"),
                "helper early exits must not propagate a failure under set -e")
        let watchSeeder = try source("WatchApp/WatchFixtureSeeder.swift")
        #expect(watchSeeder.contains("screenshot-music"))
        #expect(watchSeeder.contains("SCREENSHOT_TRACK_TITLE"))
    }
}
