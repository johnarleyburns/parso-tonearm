import Foundation
import Testing

/// IndieAppCircle tester feedback (2026-12-21):
/// - Settings was only reachable from Listen's root, so finding it from My
///   Music, Find, Libraries or a source meant going back to the beginning.
/// - Find's discovery pills had no label and the field still said "Search all
///   your music…", so tapping Jamendo looked like adding a search term instead
///   of opening that library.
@Suite struct SettingsAccessAndFindBrowsingContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testSettingsIsOneAppWideSheetReachableFromEveryRootTab() throws {
        let state = try source("Sources/App/AppState.swift")
        #expect(state.contains("@Published var showSettings = false"),
                "Settings presentation must be app state so every tab shares one sheet")

        let presentations = try source("Sources/Features/AppPresentations.swift")
        #expect(presentations.contains(".sheet(isPresented: $appState.showSettings)"))
        #expect(presentations.contains("SettingsView()"))

        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct SettingsToolbarButton: View"))
        #expect(components.contains("appState.showSettings = true"))
        #expect(components.contains("Image(systemName: \"gearshape.fill\")"))
        #expect(components.contains(".accessibilityLabel(\"Settings\")"))
        #expect(components.contains(".accessibilityIdentifier(identifier)"))

        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("@State private var showSettings"),
                "ListenView must not own a second Settings sheet")
        #expect(!listen.contains(".sheet(isPresented: $showSettings)"))
        #expect(listen.contains("SettingsToolbarButton(identifier: \"listen.settings\")"))

        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("SettingsToolbarButton(identifier: \"mymusic.settings\")"))

        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("SettingsToolbarButton(identifier: \"find.settings\")"))
    }

    @Test func testPushedLibraryScreensKeepSettingsInReach() throws {
        let sources = try source("Sources/Features/Sources/SourcesView.swift")
        #expect(sources.contains("showsSettings: true"))

        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(detail.contains("SettingsToolbarButton(identifier: \"source.settings\")"))

        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("var showsSettings = false"))
        #expect(components.contains("SettingsToolbarButton(identifier: \"screen.settings\")"))
    }

    @Test func testFindLabelsDiscoveryPillsAsBrowsableCollections() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("Text(\"Browse collections\")"),
                "the discovery rail needs a label that says these pills open collections")
        #expect(find.contains("Text(\"Browsing \\(activeDiscoveryName)\")"),
                "the active discovery collection must say what is being browsed")
        #expect(find.contains("\"find.browsingScope\""))
        #expect(find.contains("private var activeDiscoveryName: String?"))
        #expect(find.contains("placeholder: searchPlaceholder"))
        #expect(find.contains("return \"Search \\(activeDiscoveryName)\""),
                "the search field must name the active collection's catalog")

        let controls = try source("Sources/Features/MyMusic/MyMusicSearchControls.swift")
        #expect(controls.contains("var placeholder: LocalizedStringKey = \"Search all your music…\""))
        #expect(controls.contains("SearchField(text: $appState.searchText, placeholder: placeholder,"))
    }

    @Test func testNewFindCopyShipsInEveryLocale() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: Any])
        let locales = ["en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans"]
        for key in ["Browse collections", "Browsing %@", "Search %@", "Apple Podcasts"] {
            let entry = try #require(strings[key] as? [String: Any], "missing catalog key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any])
            #expect(Set(localizations.keys) == Set(locales), "\(key) must ship in all seven locales")
            for locale in locales {
                let localization = try #require(localizations[locale] as? [String: Any])
                let unit = try #require(localization["stringUnit"] as? [String: Any])
                let value = try #require(unit["value"] as? String)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
