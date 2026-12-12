import Foundation
import Testing

/// Field-testing cleanup of Settings, pinned by source inspection because
/// `Sources/Features` is excluded from the host-compilable package target
/// (the repo's established convention for view-body contracts).
@Suite struct SettingsFieldTestingContractTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func functionBody(_ name: String, in source: String) throws -> String {
        let start = try #require(source.range(of: "var \(name): some View {"),
                                 "missing \(name)")
        let end = try #require(source.range(of: "\n    }", range: start.upperBound..<source.endIndex),
                               "unterminated \(name)")
        return String(source[start.upperBound..<end.lowerBound])
    }

    // MARK: - Single-layer rows

    @Test func testRootRowsDoNotRepeatTheSectionCard() throws {
        let library = try source("Sources/Features/Settings/SettingsView+LibrarySections.swift")
        let storage = try source("Sources/Features/Settings/SettingsView+Sections.swift")
        for (name, text) in [("cacheSummaryCard", storage), ("playbackSection", library),
                             ("watchCard", library), ("jamendoCard", library)] {
            let body = try functionBody(name, in: text)
            #expect(!body.contains(".glassSurface"),
                    "\(name) is already inside settingsSection's card — no second card")
        }

        let account = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        let aboutSectionBody = try functionBody("aboutSection", in: account)
        #expect(!aboutSectionBody.contains(".glassSurface"),
                "aboutSection is already inside settingsSection's card")

        for name in ["clearCard", "customArtworkCard"] {
            let body = try functionBody(name, in: account)
            #expect(!body.contains(".glassSurface"),
                    "\(name) moved under a top-level Settings section — no nested card")
        }
        let repairStart = try #require(account.range(of: "struct CloudDownloadRepairCard: View"))
        let repairBody = account[repairStart.lowerBound...]
        #expect(!repairBody.contains(".glassSurface"),
                "the cloud repair row moved under a top-level Settings section — no nested card")
    }

    @Test func testPlaybackHasOneLayerAndNoDuplicateTitle() throws {
        let library = try source("Sources/Features/Settings/SettingsView+LibrarySections.swift")
        let formStart = try #require(library.range(of: "struct PlaybackSettingsView: View"))
        let form = library[formStart.lowerBound...]
        #expect(!form.contains("Section(\"Playback\")"),
                "the pushed view's navigation title already says Playback")
        let behaviorBody = try functionBody("behaviorCard", in: library)
        let keepPlayingBody = try functionBody("keepPlayingCard", in: library)
        #expect(!behaviorBody.contains(".glassSurface"))
        #expect(!keepPlayingBody.contains(".glassSurface"))
        let siri = try source("Sources/Features/Settings/SiriSettingsCard.swift")
        #expect(!siri.contains(".glassSurface"),
                "Siri is a row inside Playback's single Form section")
    }

    // MARK: - Back chevrons instead of Done

    @Test func testRequestedSettingsScreensUseBackChevrons() throws {
        for path in [
            "Sources/Features/Settings/SettingsView.swift",
            "Sources/Features/Settings/SettingsView+Sections.swift",
            "Sources/Features/Settings/WatchSettingsView.swift",
            "Sources/Features/Discovery/IndexStatusView.swift",
        ] {
            let text = try source(path)
            #expect(!text.contains("Button(\"Done\")"), "\(path) must not show Done")
            #expect(text.contains("BackChevronButton"),
                    "\(path) must use the shared back chevron")
        }
    }

    // MARK: - About / privacy / license / language

    @Test func testAboutUsesPrivacyPolicyAndLicenseSectionsWithoutDoubleIndentation() throws {
        let account = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        let form = try functionBody("aboutForm", in: account)
        #expect(form.contains("Section(\"Privacy Policy\")"))
        #expect(form.contains("Section(\"License\")"))
        #expect(!form.contains("Section(\"Privacy\")"))
        #expect(!form.contains("Section(\"About\")"))
        #expect(!form.contains("Section(\"Language\")"),
                "Language is its own section on the Settings root now")
        #expect(!account.contains("settings.privacyPolicyURL"),
                "Privacy Policy lives in the section above; the duplicate external link is gone")
        let aboutCardBody = try functionBody("aboutCard", in: account)
        let privacyCardBody = try functionBody("privacyCard", in: account)
        #expect(!aboutCardBody.contains(".glassSurface"))
        #expect(!privacyCardBody.contains(".glassSurface"))
    }

    @Test func testLanguageIsATopLevelSettingsSection() throws {
        let settings = try source("Sources/Features/Settings/SettingsView.swift")
        #expect(settings.contains("settingsSection(\"Language\""))
        #expect(settings.contains("languagesRow"))
        let account = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        let aboutCardBody = try functionBody("aboutCard", in: account)
        #expect(!aboutCardBody.contains("languagesRow"),
                "Language must no longer live inside the About screen's License card")
    }

    // MARK: - Advanced / Preparation / Storage / Tools

    @Test func testAdvancedIsReplacedByTopLevelJamendoKeyAndStorage() throws {
        let settings = try source("Sources/Features/Settings/SettingsView.swift")
        #expect(!settings.contains("settingsSection(\"Advanced\""))
        #expect(!settings.contains("advancedSection"))
        #expect(settings.contains("settingsSection(\"Jamendo Key\""))
        #expect(settings.contains("settingsSection(\"Storage\""))

        let sections = try source("Sources/Features/Settings/SettingsView+Sections.swift")
        #expect(!sections.contains("advancedForm"))
        #expect(!sections.contains("advancedSection"))
        #expect(!sections.contains("Section(\"Preparation\")"))

        let library = try source("Sources/Features/Settings/SettingsView+LibrarySections.swift")
        #expect(!library.contains("toolsCard"))
        #expect(!library.contains("settings.tools"))
        #expect(library.contains("title: \"Jamendo Key\""))
    }

    @Test func testUnusedToolsFeatureCodeIsRemoved() throws {
        let removed = [
            "Sources/Features/Settings/ToolsView.swift",
            "Sources/Domain/SmartPlaylist.swift",
            "Sources/Domain/SmartPlaylistField.swift",
            "Sources/Domain/SmartPlaylistQuery.swift",
            "Sources/Domain/SmartPlaylistRule.swift",
            "Sources/Domain/SmartPlaylistRuleGroup.swift",
            "Sources/Domain/TagEdit.swift",
            "Tests/SmartPlaylistTests.swift",
            "Tests/TagEditTests.swift",
            "Tests/TagEditWriteBackTests.swift",
        ]
        for path in removed {
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path),
                    "\(path) belongs to the removed Tools feature")
        }
        let settings = try source("Sources/Features/Settings/SettingsView.swift")
        #expect(!settings.contains("case tools"))
        #expect(!settings.contains("ToolsView()"))
        let extras = try source("Sources/App/AppState+LibraryExtras.swift")
        for symbol in ["SmartPlaylist", "TagEdit", "duplicateGroups", "eliminateDuplicates"] {
            #expect(!extras.contains(symbol), "\(symbol) was only reachable from Tools")
        }
    }

    // MARK: - Supporter badge knob

    @Test func testSupportSectionOwnsTheShowSupporterHeartToggle() throws {
        let support = try source("Sources/Features/Settings/SupportDevelopmentCard.swift")
        #expect(support.contains("@AppStorage(\"showSupporterHeartOnListen\")"),
                "the knob is persisted and defaults on")
        #expect(support.contains("Show supporter heart on Listen"))
        #expect(support.contains(".labelsHidden()"))
        #expect(support.contains("settings.support.showHeart"))
        #expect(support.contains("if store.isSupporter"),
                "the knob is offered once the listener has supported")
    }

    private func accountSource() throws -> String {
        try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
    }
}
