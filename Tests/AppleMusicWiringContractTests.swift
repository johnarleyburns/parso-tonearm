import Foundation
import Testing

/// Source/resource contracts for the unified Apple Music integration. The
/// SwiftUI surface and MusicKit controller are app-target files, so `swift
/// test` pins the wiring, compliance boundaries, and persistence model here.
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

    @Test func testFindExposesAppleMusicPillAndRoutesToTheInlineBrowser() throws {
        let find = try source("Sources/Features/Find/FindView.swift")

        #expect(find.contains("title: \"Apple Music\""))
        #expect(find.contains("identifier: \"find.scope.appleMusic\""))
        #expect(find.contains("AppleMusicFindView()"))
        #expect(find.contains("appleMusicActive"))
        #expect(find.contains("proxy.scrollTo(\"find.scope.appleMusic\", anchor: .trailing)"))
    }

    @Test func testAppleMusicBrowserOpensTheSharedDetailSheetThroughTheUnifiedPlayer() throws {
        let view = try source("Sources/Features/Find/AppleMusicFindView.swift")
        let controller = try source("Sources/App/AppleMusicController.swift")
        let appState = try source("Sources/App/AppState+AppleMusic.swift")
        let detail = try source("Sources/Features/Listen/TrackDetailCard.swift")

        #expect(!view.contains(".musicPicker("),
                "the system picker sheet was replaced by the inline browser")
        #expect(view.contains("applemusic.browse.songs"))
        #expect(view.contains("applemusic.browse.albums"))
        #expect(view.contains("applemusic.browse.artists"))
        #expect(view.contains("Your Apple Music Library"))
        #expect(view.contains("applemusic.info"),
                "the library heading carries the right-justified info button")
        #expect(view.contains("trackDetailSheet(for: $detail)"),
                "every Apple Music row opens the shared Listen-style sheet")
        #expect(view.contains("controller.playNow"),
                "Play Now in the sheet still uses the unified Apple Music path")
        #expect(view.contains("controller.playNext"),
                "Play Next in the sheet is a first-class queue action")
        #expect(view.contains("controller.addToQueue"),
                "Add to Queue in the sheet still enters the one Platterhead queue")
        #expect(!view.contains("plus.circle"),
                "Find has no + controls; every tap opens the detail sheet")
        #expect(!view.contains("addToQueueButton"))
        #expect(!view.contains("AddToPlaylistDialog"))
        #expect(!view.contains("applemusic.playlist"))
        #expect(detail.contains("\"Play Now\""))
        #expect(detail.contains("\"Play Next\""))
        #expect(detail.contains("\"Add to Queue\""))
        #expect(detail.contains("\"Dismiss\""))
        #expect(controller.contains("MusicLibraryRequest<Song>"))
        #expect(controller.contains("libraryRequest.filter(matching: \\.id, equalTo: id)"),
                "library membership is checked exactly by ID, not by a 500-item slice")
        #expect(controller.contains("MusicCatalogSearchRequest"))
        #expect(controller.contains("MusicCatalogResourceRequest<Song>"))
        #expect(controller.contains("ApplicationMusicPlayer.shared"))
        #expect(controller.contains("extension AppleMusicController: AppleMusicPlaybackEngine"))
        #expect(controller.contains("func playNext(_ songs: [Song])"))
        #expect(appState.contains("store.upsertAppleMusicTrack"))
        #expect(appState.contains("AudioPlayer.shared.play(tracks: rows, startAt: 0"),
                "Play Now starts the unified queue")
        #expect(appState.contains("AudioPlayer.shared.insertNext(row)"),
                "Play Next enters the one Platterhead queue")
        #expect(appState.contains("AudioPlayer.shared.appendToQueue(row)"),
                "Add to Queue enters the one Platterhead queue")
    }

    @Test func testAppleMusicIsNotAParallelSessionAndQueuesPersistThroughNormalRows() throws {
        let controller = try source("Sources/App/AppleMusicController.swift")
        let player = try source("Sources/Audio/AudioPlayer.swift")
        let engine = try source("Sources/Audio/AudioPlayer+AppleMusic.swift")
        let entities = try source("Sources/Domain/Entities.swift")
        let store = try source("Sources/Data/LibraryStore+AppleMusic.swift")

        for forbidden in [
            "hasPickedMusic", "ownsExternalPlayback", "hasActiveSession",
            "queueModel", "AudioPlayer.shared.play(", "AudioPlayer.shared.appendToQueue(",
        ] {
            #expect(!controller.contains(forbidden),
                    "the MusicKit controller must not own a second queue; found \(forbidden)")
        }

        #expect(player.contains("public weak var appleMusicEngine"))
        #expect(player.contains("public var currentIsAppleMusic"))
        #expect(player.contains("public var playbackNotice"))
        #expect(engine.contains("startAppleMusicLoad"))
        #expect(engine.contains("appleMusicPlaybackEnded"))
        #expect(engine.contains("failAppleMusicPlayback"))
        #expect(entities.contains("case appleMusic"))
        #expect(store.contains("upsertAppleMusicTrack"))
        #expect(store.contains("applemusic://song/") == false,
                "the locator lives in the pure reference model, not a second URL format")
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

    @Test func testAppleMusicEndIsInferredAndKeepPlayingContinuesTheQueue() throws {
        let controller = try source("Sources/App/AppleMusicController.swift")
        let policy = try source("Sources/Domain/AppleMusicEndOfTrackPolicy.swift")
        let keepPlaying = try source("Sources/Audio/AudioPlayer+KeepPlaying.swift")
        let loading = try source("Sources/Audio/AudioPlayer+Loading.swift")

        #expect(controller.contains("AppleMusicEndOfTrackPolicy.decision(for:"),
                "the app-target controller must use the tested end-of-track policy")
        #expect(controller.contains("hasReportedEnd"),
                "one song ending must never advance the queue twice")
        #expect(controller.contains("self.lastKnownTime = max(self.lastKnownTime, time)"),
                "the final progress tick counts even if a transient pause precedes the stop")
        #expect(policy.contains("case .paused:"),
                "MusicKit can report a natural end as .paused")
        #expect(!keepPlaying.contains("guard !queue.contains(where: \\.isAppleMusic)"),
                "Keep Playing must extend MusicKit queues too, never dead air")
        #expect(keepPlaying.contains("Keep Playing continues every queue"))

        let loadStart = try #require(loading.range(of: "if asset.kind == .appleMusic {"))
        let localStart = try #require(loading.range(
            of: "// Every local load takes the engine back from MusicKit",
            range: loadStart.upperBound..<loading.endIndex))
        let appleMusicLoad = loading[loadStart.lowerBound..<localStart.lowerBound]
        #expect(appleMusicLoad.contains("maybeExtendKeepPlayingQueue()"),
                "an Apple Music load arms the continuation before the song ends")
    }

    @Test func testAppleMusicRestrictionsCoverTheUnifiedBoundaries() throws {
        let view = try source("Sources/Features/Find/AppleMusicInfoSheet.swift")

        for phrase in [
            "BPM, key, and energy analysis",
            "Apple Watch transfers and downloads",
            "Platterhead EQ, crossfade, and ReplayGain",
            "Queue and playlists, not My Music",
            "One queue, two engines",
            "Apple Music subscription and connection",
            "Apple Music is a trademark of Apple Inc., registered in the U.S. and other countries.",
            "Music and artwork come from Apple Music. Playback is provided by MusicKit.",
        ] {
            #expect(view.contains(phrase), "missing restriction/attribution copy: \(phrase)")
        }
    }

    @Test func testAddToPlaylistSheetUsesStandardSheetChromeAndASearchableList() throws {
        let dialog = try source("Sources/Features/Playlists/AddToPlaylistDialog.swift")

        #expect(dialog.contains("NavigationStack"))
        #expect(dialog.contains(".searchable("),
                "playlist lists need search once the library grows")
        #expect(dialog.contains(".presentationDetents([.medium, .large])"))
        #expect(dialog.contains(".presentationDragIndicator(.visible)"))
        #expect(!dialog.contains(".presentationBackground(.ultraThinMaterial)"),
                "sheets adopt Liquid Glass themselves; content must not replace it")
        #expect(!dialog.contains("Picker(\"Playlist\""),
                "a menu picker hides the list and forces a second Add step")
        #expect(!dialog.contains("Capsule().fill"))
        #expect(dialog.contains("ContentUnavailableView"))
        #expect(dialog.contains("New Playlist"))
    }

    @Test func testAppleMusicUnavailableTrackIsAnExplicitAlert() throws {
        let player = try source("Sources/Audio/AudioPlayer+AppleMusic.swift")
        let model = try source("Sources/Domain/AppleMusicPlayback.swift")
        let presentations = try source("Sources/Features/AppPresentations.swift")

        #expect(player.contains("playbackNotice = notice"))
        #expect(player.contains("networkSkipMessage = notice.message"))
        #expect(player.contains("failless") == false)
        #expect(model.contains("no longer available in Apple Music"))
        #expect(model.contains("active Apple Music subscription"))
        #expect(presentations.contains("alert(item: $player.playbackNotice)"))
        #expect(presentations.contains("player.next()"))
    }

    @Test func testRootUsesTheStandardMiniPlayerAndNowPlayingSheet() throws {
        let root = try source("Sources/Features/RootView.swift")
        let accessory = try source("Sources/Features/Chrome/PlayerAccessory.swift")
        let chrome = try source("Sources/Domain/FindSearchChromeState.swift")
        let presentations = try source("Sources/Features/AppPresentations.swift")

        #expect(!root.contains("AppleMusicMiniPlayerAccessory"))
        #expect(!root.contains("showAppleMusicNowPlaying"))
        #expect(root.contains("MiniPlayerAccessory(transitionNamespace: nowPlayingTransition)"))
        #expect(!accessory.contains("AppleMusicMiniPlayerAccessory"))
        #expect(!presentations.contains("AppleMusicNowPlayingView"))
        #expect(chrome.contains("case tonearm"))
        #expect(!chrome.contains("case appleMusic"))
        #expect(chrome.contains("return .tonearm"))
    }

    @Test func testNowPlayingHidesUnsupportedAppleMusicControls() throws {
        let view = try source("Sources/Features/NowPlaying/NowPlayingView.swift")

        #expect(view.contains("private var isAppleMusic: Bool"))
        #expect(view.contains("if !isAmbient, !isAppleMusic"))
        #expect(view.contains("Apple Music · MusicKit"))
    }

    @Test func testAppleMusicRowsStayOutOfWatchAndCarPlayCollections() throws {
        let watch = try source("Sources/WatchSync/PhoneWatchRequestHandler.swift")
        let adapter = try source("Sources/App/Watch/PhoneWatchPlaybackAdapter.swift")
        let carPlay = try source("Sources/App/CarPlay/CarPlayRootBuilder.swift")

        #expect(watch.contains("filter { $0.row.asset?.kind != .appleMusic }"))
        #expect(watch.contains("items.filter { $0.row.asset?.kind != .appleMusic }.count"),
                "the Watch playlist count must match the filtered membership")
        #expect(adapter.contains("WatchPlaybackQueueProjection.project("),
                "the Watch now-playing snapshot must project Apple Music out of the unified queue")
        #expect(carPlay.contains("filter { $0.asset?.kind != .appleMusic }"))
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

    @Test func testCoreAppleMusicCopyIsTranslatedInEveryLanguage() throws {
        let strings = try catalog("Resources/Localizable.xcstrings")
        let keys = [
            "About Apple Music",
            "Apple Music",
            "Apple Music access is off",
            "Apple Music is restricted on this device",
            "Apple Music subscription and connection",
            "Apple Music subscription ready.",
            "BPM, key, and energy analysis",
            "Catalog playback needs an active Apple Music subscription. Purchased music and downloads can still play.",
            "Checking your Apple Music subscription…",
            "Couldn't check your Apple Music subscription.",
            "iCloud Music Library is off. Only music already on this device may be available.",
            "Music and artwork come from Apple Music. Playback is provided by MusicKit.",
            "Open Settings",
            "Platterhead will ask for access to Apple Music. Playback stays inside Platterhead.",
            "Platterhead EQ, crossfade, and ReplayGain",
            "Search playlists",
            "Why Apple Music works differently",
            "Your Apple Music Library",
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

    private func slice(_ source: String, from start: String, to end: String) throws -> String {
        let startRange = try #require(source.range(of: start))
        let endRange = try #require(source.range(of: end, range: startRange.upperBound..<source.endIndex))
        return String(source[startRange.lowerBound..<endRange.lowerBound])
    }
}
