import Foundation
import Testing

/// Field-testing pass for the Libraries/Google Drive surface. These are source/resource contracts
/// because the SwiftUI views themselves are outside the host-compilable TonearmCore target.
@Suite struct LibrariesFieldTestingContractTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        let object = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(object as? [String: Any])
    }

    private func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(json["strings"] as? [String: Any])
    }

    @Test func testSourceDetailNoLongerObservesPlaybackTicks() throws {
        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")

        #expect(!detail.contains("@EnvironmentObject var player: AudioPlayer"),
                "AudioPlayer.currentTime publishes twice a second while music plays; observing it rebuilt the library menu")
        #expect(detail.contains("AudioPlayer.shared.play("),
                "actions must read the stable shared player without subscribing to playback ticks")
    }

    @Test func testSourceOverflowMenuIsAStandaloneNonObservingView() throws {
        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")
        let start = try #require(detail.range(of: "private struct SourceOverflowMenu: View {"))
        let menu = detail[start.lowerBound...]

        #expect(!menu.contains("@EnvironmentObject"),
                "the open menu must not subscribe to app/player churn and redraw itself")
        #expect(!menu.contains("@ObservedObject"))
        #expect(menu.contains("AppState.shared"),
                "actions read the stable shared app state without observing it")
        #expect(detail.contains("SourceOverflowMenu("),
                "the detail screen must actually use the extracted menu")
    }

    @Test func testRemoteLibraryMenuOffersDisconnectInsteadOfRemove() throws {
        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")
        let providers = try source("Sources/Features/Sources/SourcesView.swift")

        #expect(detail.contains("Button(\"Disconnect Library\", role: .destructive)"),
                "remote libraries need an explicit Disconnect Library action")
        #expect(detail.contains("Button(\"Remove Library\", role: .destructive)"),
                "local folders keep their Remove Library wording")
        #expect(providers.contains("Button(\"Disconnect Library\", role: .destructive)"),
                "the connected-provider instance menu should use the same remote-library wording")
    }

    @Test func testGoogleDriveSourceDetailRefreshesAfterPickerMerge() throws {
        let remote = try source("Sources/Features/Sources/SourceDetailView+Remote.swift")
        let sheet = try source("Sources/Features/Ingest/AddServerSheet.swift")

        #expect(remote.contains("latestSourceFromLibrary()"),
                "reopening/refreshing a Google Drive library must use the newly merged picker IDs")
        #expect(sheet.contains("let source = try await appState.addGoogleDrivePicker"),
                "the connect flow must retain the source returned by the Picker add/merge")
        #expect(sheet.contains("notifyConnected(source: source"),
                "an existing Google Drive source still needs to open after inserting more files")
    }

    @Test func testLibrariesViewSortsBothSectionsAndIncludesJamendoInOrder() throws {
        let view = try source("Sources/Features/Sources/SourcesView.swift")

        #expect(view.contains("LibraryCatalogOrder.sortedSources"),
                "On This Device must use the shared alphabetical source ordering")
        #expect(view.contains("LibraryCatalogOrder.titlePrecedes"),
                "Remote (including Jamendo) must be ordered by the same title comparison")
        #expect(view.contains("remoteSectionEntries"),
                "Jamendo must participate in the Remote section's alphabetical order")
    }

    @Test func testStreamingCopyHasNoForcedNewlineAfterCache() throws {
        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")

        #expect(!detail.contains("the cache\\nand work offline"),
                "the line break after 'the cache' made the caption misformat; let it wrap naturally")
        #expect(detail.contains("Streams from your server · played tracks stay in the cache and work offline until space is needed"))
        #expect(detail.contains("Streams from archive.org · played tracks stay in the cache and work offline until space is needed"))

        let strings = try catalog()
        for key in [
            "Streams from your server · played tracks stay in the cache and work offline until space is needed",
            "Streams from archive.org · played tracks stay in the cache and work offline until space is needed",
        ] {
            #expect(strings[key] != nil, "missing updated localization key \(key)")
        }
        #expect(!strings.keys.contains { $0.contains("the cache\\nand work offline") },
                "the old forced-newline keys must be gone from the catalog")
    }

    @Test func testOAuthConsentUsesPlatterheadAsTheBundleName() throws {
        let info = try plist("Sources/App/Info.plist")

        // ASWebAuthenticationSession's "Wants to Use accounts.google.com" alert reads
        // CFBundleName, not CFBundleDisplayName, so both must say Platterhead.
        #expect(info["CFBundleName"] as? String == "Platterhead")
        #expect(info["CFBundleDisplayName"] as? String == "Platterhead")

        let project = try source("project.yml")
        #expect(project.contains("CFBundleName: Platterhead"),
                "regenerating the project must not put Tonearm back into the OAuth consent alert")
    }

    @Test func testDisconnectLibraryCopyIsTranslatedInEveryShippedLanguage() throws {
        let strings = try catalog()
        let entry = try #require(strings["Disconnect Library"] as? [String: Any])
        let localizations = try #require(entry["localizations"] as? [String: Any])

        for locale in ["en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans"] {
            let localization = try #require(localizations[locale] as? [String: Any],
                                            "Disconnect Library missing \(locale)")
            let unit = try #require(localization["stringUnit"] as? [String: Any])
            let value = try #require(unit["value"] as? String)
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
