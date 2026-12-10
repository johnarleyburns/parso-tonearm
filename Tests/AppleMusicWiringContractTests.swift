import Foundation
import Testing

/// Source/resource contracts for the Apple Music MVP. The SwiftUI surface and
/// MusicKit controller are app-target files, so `swift test` can only pin the
/// wiring, compliance copy, and persistence boundaries here.
@Suite struct AppleMusicWiringContractTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        let object = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(object as? [String: Any])
    }

    private func catalog(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(json["strings"] as? [String: Any])
    }

    private static let locales = ["en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans"]

    @Test func testFindExposesAppleMusicPillAndRoutesToTheInAppSurface() throws {
        let find = try source("Sources/Features/Find/FindView.swift")

        #expect(find.contains("title: \"Apple Music\""))
        #expect(find.contains("identifier: \"find.scope.appleMusic\""))
        #expect(find.contains("AppleMusicFindView()"))
        #expect(find.contains("appleMusicActive"))
        #expect(find.contains("proxy.scrollTo(\"find.scope.appleMusic\", anchor: .trailing)"))
    }

    @Test func testAppleMusicSurfaceUsesTheIOS27MusicPickerAndApplicationPlayer() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")
        let controller = try source("Sources/App/AppleMusicController.swift")

        #expect(view.contains("import MusicKit"))
        #expect(view.contains(".musicPicker("))
        #expect(view.contains("isPresented: $isPickerPresented"))
        #expect(view.contains("selection: $pickerSelection"))
        #expect(view.contains("@ObservedObject private var controller = AppleMusicController.shared"))
        #expect(controller.contains("ApplicationMusicPlayer.shared"))
        #expect(controller.contains("MusicAuthorization"))
        #expect(controller.contains("MusicSubscription"))
    }

    @Test func testAppleMusicNeverHandsOffToTheAppleMusicApp() throws {
        let files = [
            "Sources/Features/Find/AppleMusicFindView.swift",
            "Sources/App/AppleMusicController.swift",
        ]

        for path in files {
            let contents = try source(path)
            for forbidden in [
                "Open in Apple Music",
                "music.apple.com",
                "itunes.apple.com",
                "UIApplication.shared.open",
                "openURL(",
            ] {
                #expect(!contents.contains(forbidden),
                        "\(path) must keep Apple Music playback inside the app; found \(forbidden)")
            }
        }
    }

    @Test func testAppleMusicExplainsEveryRestriction() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")

        for phrase in [
            "BPM, key, and energy analysis",
            "Apple Watch transfers and downloads",
            "Platterhead EQ, crossfade, and ReplayGain",
            "Not saved to your Platterhead library",
            "One player at a time",
            "In-app only",
            "Apple Music subscription and connection",
            "Apple Music is a trademark of Apple Inc., registered in the U.S. and other countries.",
            "Music and artwork come from Apple Music. Playback is provided by MusicKit.",
        ] {
            #expect(view.contains(phrase), "missing restriction/attribution copy: \(phrase)")
        }
    }

    @Test func testAppleMusicAndTonearmPauseEachOther() throws {
        let controller = try source("Sources/App/AppleMusicController.swift")
        let bridge = try source("Sources/App/SystemPlaybackBridge.swift")

        #expect(controller.contains("AudioPlayer.shared.pausePlayback()"))
        #expect(controller.contains("AudioPlayer.shared.$playbackStartGeneration"))
        #expect(!controller.contains("AudioPlayer.shared.$isPlaying"),
                "a stale AVPlayer KVO `.playing` mirror must not pause MusicKit")
        #expect(controller.contains("setExternalPlaybackActive(true)"))
        #expect(controller.contains("setExternalPlaybackActive(false)"))
        #expect(controller.contains("private let player = ApplicationMusicPlayer.shared"))
        #expect(controller.contains("try await player.play()"))
        #expect(controller.contains("player.pause()"))
        #expect(bridge.contains("func setExternalPlaybackActive("))
        #expect(bridge.contains("removeTarget("))
    }

    @Test func testRemotePlayDoesNotAutoStartARestoredPausedSnapshot() throws {
        let player = try source("Sources/Audio/AudioPlayer.swift")
        let persistence = try source("Sources/Audio/AudioPlayer+Persistence.swift")
        let policy = try source("Sources/Domain/PlaybackAutostartPolicy.swift")

        #expect(player.contains("withRestoredQueue(resumingPlayback: true)"))
        #expect(persistence.contains("RemotePlayCommandPolicy.shouldResume(after: outcome)"))
        #expect(persistence.contains("restoredQueueWasPlaying"))
        #expect(policy.contains("wasPlayingWhenInterruptionBegan"))
        #expect(policy.contains("systemShouldResume"))
    }

    @Test func testAudioSessionIsNotActivatedAtLaunch() throws {
        let player = try source("Sources/Audio/AudioPlayer.swift")
        let bridge = try source("Sources/App/SystemPlaybackBridge.swift")

        let configure = try slice(bridge, from: "func configureSession()", to: "func activateSessionForPlayback()")
        #expect(configure.contains("setCategory"))
        #expect(!configure.contains("setActive(true)"),
                "launch configuration must not make the app the active audio app")

        let external = try slice(
            bridge,
            from: "func setExternalPlaybackActive(",
            to: "func startObservers(")
        #expect(!external.contains("clearNowPlaying"),
                "handoff must not wipe MusicKit's own Now Playing payload")
        #expect(bridge.contains("guard !isExternalPlaybackActive else { return }"))

        #expect(player.contains("activateSessionForPlayback()"))
        #expect(player.contains("prepareAudioSessionForPlayback()"))
    }

    @Test func testRootHostsAnAppleMusicAccessoryAndNowPlayingSheet() throws {
        let root = try source("Sources/Features/RootView.swift")
        let accessory = try source("Sources/Features/Chrome/PlayerAccessory.swift")
        let chrome = try source("Sources/Domain/FindSearchChromeState.swift")
        let controller = try source("Sources/App/AppleMusicController.swift")
        let presentations = try source("Sources/Features/AppPresentations.swift")

        #expect(root.contains("hasAppleMusicSession: appleMusic.hasActiveSession"))
        #expect(controller.contains("hasActiveSession: Bool { hasPickedMusic && ownsExternalPlayback }"))
        #expect(controller.contains("@Published private(set) var ownsExternalPlayback"))
        #expect(root.contains("AppleMusicMiniPlayerAccessory()"))
        #expect(root.contains("switch chrome.accessory"))
        #expect(root.contains("appState.showAppleMusicNowPlaying"))
        #expect(chrome.contains("case appleMusic"))
        #expect(chrome.contains("if hasAppleMusicSession { return .appleMusic }"))

        #expect(accessory.contains("struct AppleMusicMiniPlayerAccessory"))
        #expect(accessory.contains("AppleMusicController.shared"))
        #expect(accessory.contains("Text(\"Apple Music\")"))
        #expect(accessory.contains("mini.appleMusic"))
        #expect(accessory.contains("mini.appleMusic.playPause"))
        #expect(!accessory.lowercased().contains("apple music logo"))

        #expect(presentations.contains("AppleMusicNowPlayingView()"))
        #expect(presentations.contains("showAppleMusicNowPlaying"))
    }

    @Test func testAppleMusicNowPlayingOffersTransportLimitationsAndExplicitStop() throws {
        let view = try source("Sources/Features/NowPlaying/AppleMusicNowPlayingView.swift")

        #expect(view.contains("AppleMusicArtworkView"))
        #expect(view.contains("controller.displayTitle"))
        #expect(view.contains("controller.displaySubtitle"))
        #expect(view.contains("controller.displayAlbumTitle"))
        #expect(view.contains("controller.skipPrevious()"))
        #expect(view.contains("controller.togglePlayPause()"))
        #expect(view.contains("controller.skipNext()"))
        #expect(view.contains("AppleMusicRestrictionsSection()"))
        #expect(view.contains("AppleMusicCredit()"))
        #expect(view.contains("controller.stopPlayback()"))
        #expect(view.contains("controller.clearQueue()"))
        #expect(view.contains("applemusic.nowPlaying"))
        #expect(!view.contains(".onDisappear"),
                "closing or leaving the surface must not stop Apple Music")
    }

    @Test func testAppleMusicFindDisappearanceNeverStopsPlayback() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")
        let controller = try source("Sources/App/AppleMusicController.swift")

        #expect(!view.contains(".onDisappear"),
                "changing Find pills/tabs drops this view; it must not stop MusicKit")
        #expect(!view.contains("stopPlayback()"))
        #expect(!controller.contains("scenePhase"),
                "Tonearm lifecycle code must not pause the MusicKit session")
        #expect(!controller.contains("didEnterBackground"))
    }

    @Test func testScreenshotAppleMusicModeRendersADeterministicSurface() throws {
        let automation = try source("Sources/App/ScreenshotAutomation.swift")
        let app = try source("Sources/App/TonearmApp.swift")
        let find = try source("Sources/Features/Find/FindView.swift")
        let demo = try source("Sources/Features/Find/AppleMusicScreenshotView.swift")

        #expect(automation.contains("-PlatterheadScreenshotAppleMusic"))
        #expect(app.contains("ScreenshotAutomation.appleMusicRequested"))
        #expect(find.contains("ScreenshotAutomation.appleMusicRequested"))
        #expect(find.contains("appleMusicActive = true"))
        #expect(find.contains("AppleMusicScreenshotView()"))
        #expect(demo.contains("find.appleMusic"))
        #expect(demo.contains("Choose Music"))
        #expect(demo.contains("Picked Music"))
        #expect(demo.contains("AppleMusicRestrictionsSection()"))
        #expect(demo.contains("AppleMusicCredit()"))
        #expect(demo.contains("screenshot-art-"))
        #expect(demo.contains("Bundle.main.url"))
        #expect(!demo.contains("MusicAuthorization"))
        #expect(!demo.contains("ApplicationMusicPlayer"))
        #expect(!demo.lowercased().contains("\"demo\""))
        #expect(!demo.lowercased().contains("\"preview\""))
        #expect(!demo.lowercased().contains("\"placeholder\""))
    }

    private func slice(_ source: String, from start: String, to end: String) throws -> String {
        let startRange = try #require(source.range(of: start))
        let endRange = try #require(source.range(of: end, range: startRange.upperBound..<source.endIndex))
        return String(source[startRange.lowerBound..<endRange.lowerBound])
    }

    @Test func testAppleMusicStaysOutOfTheTonearmLibraryAndPersistenceLayer() throws {
        let controller = try source("Sources/App/AppleMusicController.swift")

        for forbidden in [
            "LibraryStore.shared", "TrackRow(", "AppState.", "Playlist(", "persist(",
        ] {
            #expect(!controller.contains(forbidden),
                    "Apple Music is a separate in-app session; found \(forbidden)")
        }
    }

    @Test func testAppleMusicUsageDescriptionShipsInEveryLanguage() throws {
        let info = try plist("Sources/App/Info.plist")
        let description = try #require(info["NSAppleMusicUsageDescription"] as? String)
        #expect(!description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        let project = try source("project.yml")
        #expect(project.contains("NSAppleMusicUsageDescription"))
        #expect(project.contains(description),
                "project.yml is the source of truth for the generated Info.plist")

        let localized = try catalog("Resources/InfoPlist.xcstrings")
        let entry = try #require(localized["NSAppleMusicUsageDescription"] as? [String: Any])
        let localizations = try #require(entry["localizations"] as? [String: Any])
        for locale in Self.locales {
            let localization = try #require(localizations[locale] as? [String: Any],
                                            "NSAppleMusicUsageDescription missing \(locale)")
            let unit = try #require(localization["stringUnit"] as? [String: Any])
            let value = try #require(unit["value"] as? String)
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @Test func testAppleMusicInterfaceCopyIsTranslatedInEveryLanguage() throws {
        let strings = try catalog("Resources/Localizable.xcstrings")
        let keys = [
            "Apple Music",
            "Apple Music access is off",
            "Apple Music is controlled inside Platterhead. It isn't part of Platterhead's CarPlay, Watch, widget, or Siri controls, which keep using your Platterhead queue.",
            "Apple Music doesn't give apps the audio file, so Platterhead can't analyze these tracks or include them in BPM and sound searches.",
            "Apple Music is restricted on this device",
            "Apple Music plays through MusicKit's player, so Platterhead's audio effects, transitions, and level matching don't apply.",
            "Apple Music subscription and connection",
            "Apple Music subscription ready.",
            "Apple Music couldn't change the queue.",
            "Apple Music couldn't skip to that song.",
            "Apple Music couldn't start playback.",
            "Apple Watch transfers and downloads",
            "BPM, key, and energy analysis",
            "Catalog playback needs an active Apple Music subscription. Music already in your library can still play.",
            "Checking your Apple Music subscription…",
            "Choose Music",
            "Clear",
            "Couldn't check your Apple Music subscription.",
            "iCloud Music Library is off. Only music already on this device may be available.",
            "In-app only",
            "Interrupted",
            "Music and artwork come from Apple Music. Playback is provided by MusicKit.",
            "MusicKit owns Apple Music playback. Tracks can't be transferred to your watch or saved for offline listening in Platterhead.",
            "No Apple Music songs picked yet",
            "Not saved to your Platterhead library",
            "Now Playing",
            "One player at a time",
            "Open Settings",
            "Pick music and play it inside Platterhead with MusicKit.",
            "Pick one or more songs. Picks stay in this session and are never added to your Platterhead library.",
            "Picked Music",
            "Picks stay in this session. They aren't added to My Music, playlists, favorites, listening history, or the Platterhead queue.",
            "Paused",
            "Platterhead will ask for access to Apple Music. Playback stays inside Platterhead.",
            "Playing",
            "Plays this song inside Platterhead",
            "Preparing Apple Music…",
            "Previous song",
            "Next song",
            "Search above finds your Platterhead library; use the music picker for Apple Music.",
            "Seeking",
            "Starting Apple Music pauses your Platterhead queue. Starting Platterhead pauses Apple Music.",
            "Stop",
            "Stopped",
            "This clears the picks in this session. It does not change your Apple Music library.",
            "Platterhead EQ, crossfade, and ReplayGain",
            "Why Apple Music works differently",
        ]

        for key in keys {
            let entry = try #require(strings[key] as? [String: Any], "missing catalog key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any],
                                             "missing localizations for \(key)")
            for locale in Self.locales {
                let localization = try #require(localizations[locale] as? [String: Any],
                                                "\(key) missing \(locale)")
                let unit = try #require(localization["stringUnit"] as? [String: Any])
                let value = try #require(unit["value"] as? String)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(key) is empty for \(locale)")
            }
        }
    }
}
