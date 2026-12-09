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
        #expect(controller.contains("AudioPlayer.shared.$isPlaying"))
        #expect(controller.contains("setExternalPlaybackActive(true)"))
        #expect(controller.contains("setExternalPlaybackActive(false)"))
        #expect(controller.contains("private let player = ApplicationMusicPlayer.shared"))
        #expect(controller.contains("try await player.play()"))
        #expect(controller.contains("player.pause()"))
        #expect(bridge.contains("func setExternalPlaybackActive("))
        #expect(bridge.contains("removeTarget("))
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
            "Apple Music is restricted on this device",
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
            "No Apple Music songs picked yet",
            "Not saved to your Platterhead library",
            "One player at a time",
            "Open Settings",
            "Pick music and play it inside Platterhead with MusicKit.",
            "Pick one or more songs. Picks stay in this session and are never added to your Platterhead library.",
            "Picked Music",
            "Paused",
            "Platterhead will ask for access to Apple Music. Playback stays inside Platterhead.",
            "Playing",
            "Plays this song inside Platterhead",
            "Preparing Apple Music…",
            "Previous song",
            "Next song",
            "Search above finds your Platterhead library; use the music picker for Apple Music.",
            "Seeking",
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
