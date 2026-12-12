import Foundation
import Testing

/// Contracts for the 2026-12 UI consistency pass. The owner asked for one
/// typographic scale, one filter pill, one row rhythm, one set of action
/// buttons, and hit targets that never fall below the HIG minimum. These are
/// source-level contracts so they run in the same hermetic `swift test` suite
/// as the rest of the repository; the rendered production-regression harness
/// covers the pixels.
@Suite struct UIConsistencyContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func files(in directory: String, matching suffix: String = ".swift") throws -> [String] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let base = root.appendingPathComponent(directory)
        guard let enumerator = FileManager.default.enumerator(at: base,
                                                              includingPropertiesForKeys: nil) else {
            return []
        }
        return enumerator.compactMap { $0 as? URL }
            .filter { $0.path.hasSuffix(suffix) }
            .map { $0.path }
    }

    // MARK: - Typography

    @Test func testTypographyExposesExactlyThreeTextSizes() throws {
        let typography = try source("Sources/DesignSystem/Typography.swift")
        #expect(typography.contains("static let title = Font.title2.weight(.bold)"))
        #expect(typography.contains("static let body = Font.body"))
        #expect(typography.contains("static let footnote = Font.footnote"))
        #expect(typography.contains("static let callout = body"))
        #expect(typography.contains("static let calloutStrong = bodyStrong"))
        #expect(typography.contains("static let caption = footnote"))
        #expect(typography.contains("static let captionStrong = footnote.weight(.semibold)"))
        #expect(typography.contains("static let micro = footnote"))
        #expect(typography.contains("static let mono = footnote.monospacedDigit()"))
        #expect(!typography.contains("Font.callout"))
        #expect(!typography.contains("Font.caption"))
        #expect(!typography.contains("Font.caption2"))
    }

    @Test func testUIUsesDesignSystemTextStylesNotRawSystemSizes() throws {
        let blocked = [
            ".font(.caption2", ".font(.caption)", ".font(.footnote)",
            ".font(.callout)", ".font(.subheadline)", ".font(.headline)",
            ".font(.title3)", ".font(.title2)", ".font(.title)", ".font(.largeTitle)"
        ]
        for directory in ["Sources/Features", "Sources/DesignSystem", "WatchApp/Views"] {
            for path in try files(in: directory) {
                let text = try String(contentsOfFile: path, encoding: .utf8)
                for pattern in blocked {
                    #expect(!text.contains(pattern),
                            "\(path) uses \(pattern); use Typography/WatchTypography tokens instead")
                }
            }
        }
    }

    // MARK: - Metrics

    @Test func testSpacingArtworkAndRadiiAreCentralized() throws {
        let metrics = try source("Sources/DesignSystem/Metrics.swift")
        for token in [
            "spacingXXS", "spacingXS", "spacingS", "spacingM", "spacingL", "spacingXL",
            "cornerTiny", "cornerSmall", "cornerMedium", "glassCornerRadius",
            "artworkTiny", "artworkSmall", "artworkMedium", "artworkLarge",
            "minimumHitTarget", "rowHeight", "rowVerticalPadding",
            "chipHeight", "chipPadding", "fieldHeight",
            "primaryButtonHeight", "secondaryButtonHeight"
        ] {
            #expect(metrics.contains("static let \(token)"), "missing Metrics.\(token)")
        }
        #expect(metrics.contains("static let chipHeight: CGFloat = 32"))
        #expect(metrics.contains("static let minimumHitTarget: CGFloat = 44"))
    }

    // MARK: - Filter pills

    @Test func testEveryFilterPillUsesTheSharedLabel() throws {
        let filter = try source("Sources/DesignSystem/FilterPill.swift")
        #expect(filter.contains("struct FilterPillLabel: ViewModifier"))
        #expect(filter.contains("accessibilityAddTraits(selected ? .isSelected : [])"))
        #expect(filter.contains("minHeight: Metrics.minimumHitTarget"))

        let callSites = [
            "Sources/Features/Find/FindView.swift",
            "Sources/Features/MyMusic/MyMusicSearchControls.swift",
            "Sources/Features/MyMusic/MyMusicView.swift",
            "Sources/Features/Settings/SettingsView+Sections.swift",
            "Sources/Features/Ingest/AddServerSheet.swift"
        ]
        for path in callSites {
            let text = try source(path)
            #expect(text.contains("FilterPillLabel(selected:"),
                    "\(path) must use the shared FilterPillLabel")
            #expect(!text.contains("selected ? Palette.accent : Palette.ink.opacity(0.07)"),
                    "\(path) still hand-rolls the selected pill background")
        }
    }

    // MARK: - Rows

    @Test func testLibraryQueueAndSearchRowsShareOneRowRhythm() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct MediaRowText: View"))
        #expect(components.contains("struct TrackRowThumbnail: View"))
        #expect(components.contains("font(Typography.body)"))
        #expect(components.contains("font(Typography.footnote)"))

        let rows = [
            "Sources/Features/Components.swift",                       // TrackRowView
            "Sources/Features/NowPlaying/UpNextView.swift",             // QueueRow
            "Sources/Features/Library/LibraryView.swift",               // LibraryBrowseEntryRow
            "Sources/Features/MyMusic/UnifiedSearchResultsView.swift",  // search results
            "Sources/Features/Find/CreativeCommonsFindView.swift",
            "Sources/Features/Find/ArchiveCollectionsFindView.swift",
            "Sources/Features/Find/CuratedCollectionsFindView.swift",
            "Sources/Features/Sources/JamendoBrowseView.swift"
        ]
        for path in rows {
            let text = try source(path)
            #expect(text.contains("MediaRowText("),
                    "\(path) must use the shared MediaRowText stack")
            #expect(text.contains("Metrics.artworkSmall"),
                    "\(path) must use the shared artwork size")
            #expect(text.contains("Metrics.minimumHitTarget"),
                    "\(path) must use the shared row hit target")
        }
    }

    @Test func testQueueReorderTargetsMeetTheMinimumHitTarget() throws {
        let queue = try source("Sources/Features/NowPlaying/UpNextView.swift")
        #expect(!queue.contains("height: 22"))
        #expect(queue.contains("frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)"))
    }

    // MARK: - Action buttons

    @Test func testPrimaryAndSecondaryActionsUseSharedStyles() throws {
        let buttons = try source("Sources/DesignSystem/ActionButtons.swift")
        #expect(buttons.contains("struct PrimaryActionButtonStyle: ButtonStyle"))
        #expect(buttons.contains("struct SecondaryActionButtonStyle: ButtonStyle"))
        #expect(buttons.contains("Metrics.primaryButtonHeight"))
        #expect(buttons.contains("Metrics.secondaryButtonHeight"))
        #expect(buttons.contains("Palette.accentOnFill"))
        let callSites = [
            "Sources/Features/Onboarding/OnboardingView.swift",
            "Sources/Features/Ingest/AddSourceSheet.swift",
            "Sources/Features/Ingest/AddFolderSheet.swift",
            "Sources/Features/Ingest/AddServerSheet.swift",
            "Sources/Features/Ingest/GenrePickerView.swift",
            "Sources/Features/Playlists/CreatePlaylistSheet.swift",
            "Sources/Features/Playlists/AddTracksToPlaylistSheet.swift",
            "Sources/Features/Settings/SupportDevelopmentCard.swift"
        ]
        for path in callSites {
            let text = try source(path)
            #expect(text.contains("PrimaryActionButtonStyle") || text.contains(".buttonStyle(.primaryAction"),
                    "\(path) must use the shared primary action style")
        }
        let onboarding = try source("Sources/Features/Onboarding/OnboardingView.swift")
        #expect(!onboarding.contains("PrimaryLabelStyle"))
    }

    // MARK: - Text shrinking and fixed text heights

    @Test func testNoUITextShrinksToFit() throws {
        for directory in ["Sources/Features", "Sources/DesignSystem", "WatchApp/Views"] {
            for path in try files(in: directory) {
                let text = try String(contentsOfFile: path, encoding: .utf8)
                #expect(!text.contains("minimumScaleFactor"),
                        "\(path) shrinks text instead of wrapping; remove minimumScaleFactor")
            }
        }
    }

    @Test func testButtonsUseMinimumHeightsNotFixedTextHeights() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("minHeight: Metrics.fieldHeight"))
        #expect(!components.contains("frame(height: 40)"))

        let settingsRow = try source("Sources/Features/Settings/SettingsRow.swift")
        #expect(!settingsRow.contains("frame(height: 22)"))

        let eq = try source("Sources/Features/Settings/EQView.swift")
        #expect(!eq.contains("frame(height: 14)"))
        #expect(!eq.contains(".frame(height: 42)"))

        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(!listen.contains("yourListeningTextHeight"))
        #expect(listen.contains("frame(minHeight: yourListeningTextMinHeight"))

        let sourceFiles = try files(in: "Sources/Features") + files(in: "WatchApp/Views")
        for path in sourceFiles {
            let text = try String(contentsOfFile: path, encoding: .utf8)
            #expect(!text.contains("PrimaryLabelStyle"),
                    "\(path) predates the shared primary action style")
        }
    }

    // MARK: - Sheets and navigation chrome

    @Test func testSheetsUseTheSharedHeader() throws {
        let components = try source("Sources/Features/Components.swift")
        #expect(components.contains("struct SheetHeader<Icon: View>: View"))
        #expect(components.contains("accessibilityAddTraits(.isHeader)"))
        for path in [
            "Sources/Features/Ingest/AddSourceSheet.swift",
            "Sources/Features/Ingest/AddFolderSheet.swift",
            "Sources/Features/Ingest/AddServerSheet.swift",
            "Sources/Features/Playlists/CreatePlaylistSheet.swift",
            "Sources/Features/Playlists/AddTracksToPlaylistSheet.swift"
        ] {
            let text = try source(path)
            #expect(text.contains("SheetHeader("), "\(path) must use the shared sheet header")
        }
    }

    // MARK: - Contrast

    @Test func testSemanticPaletteMeetsWCAGTextContrastInBothAppearances() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let tokens = ["background", "surface", "surfaceRaised", "ink", "inkSecondary",
                      "inkTertiary", "hairline", "accent", "accentOnFill", "success", "danger"]
        var colors: [String: (light: (Double, Double, Double), dark: (Double, Double, Double))] = [:]
        for token in tokens {
            let url = root.appendingPathComponent(
                "Resources/Assets.xcassets/Palette/\(token).colorset/Contents.json")
            let data = try Data(contentsOf: url)
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let entries = try #require(object["colors"] as? [[String: Any]])
            var light: (Double, Double, Double)?
            var dark: (Double, Double, Double)?
            for entry in entries {
                let color = try #require(entry["color"] as? [String: Any])
                let components = try #require(color["components"] as? [String: String])
                let rgb = (
                    Double(components["red"] ?? "") ?? 0,
                    Double(components["green"] ?? "") ?? 0,
                    Double(components["blue"] ?? "") ?? 0
                )
                let appearances = entry["appearances"] as? [[String: String]]
                if appearances?.contains(where: { $0["value"] == "dark" }) == true {
                    dark = rgb
                } else {
                    light = rgb
                }
            }
            colors[token] = (light: try #require(light), dark: try #require(dark))
        }

        let pairs = [
            ("ink", "background"), ("ink", "surface"),
            ("inkSecondary", "background"), ("inkSecondary", "surface"),
            ("inkTertiary", "background"), ("inkTertiary", "surface"),
            ("inkTertiary", "surfaceRaised"),
            ("accent", "background"), ("accent", "surface"),
            ("accentOnFill", "accent"),
            ("success", "background"), ("danger", "background")
        ]
        for (foreground, background) in pairs {
            let light = try #require(colors[foreground]?.light)
            let lightBackground = try #require(colors[background]?.light)
            #expect(contrast(light, lightBackground) >= 4.5,
                    "\(foreground) on \(background) fails light-mode 4.5:1 contrast")
            let dark = try #require(colors[foreground]?.dark)
            let darkBackground = try #require(colors[background]?.dark)
            #expect(contrast(dark, darkBackground) >= 4.5,
                    "\(foreground) on \(background) fails dark-mode 4.5:1 contrast")
        }
    }

    private func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let la = luminance(a)
        let lb = luminance(b)
        let lighter = max(la, lb)
        let darker = min(la, lb)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private func luminance(_ color: (Double, Double, Double)) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.0) + 0.7152 * channel(color.1) + 0.0722 * channel(color.2)
    }

    // MARK: - Apple Watch

    @Test func testWatchUsesTheSameThreeSizeScaleAndMinimumHeights() throws {
        let design = try source("WatchApp/Views/WatchDesign.swift")
        #expect(design.contains("static let title = Font.title2.weight(.semibold)"))
        #expect(design.contains("static let body = Font.body"))
        #expect(design.contains("static let footnote = Font.footnote"))
        #expect(design.contains("static let callout = body"))
        #expect(design.contains("static let caption = footnote"))
        #expect(design.contains("static let micro = footnote"))
        #expect(design.contains("minimumHitTarget: CGFloat = 44"))

        let pill = try source("WatchApp/Views/Kit/WatchActionPill.swift")
        #expect(!pill.contains("minimumScaleFactor"))
        #expect(pill.contains("minHeight:"))
        #expect(pill.contains("WatchTypography.body"))
    }

    // MARK: - Linting

    @Test func testDesignRatchetCoversTheNewConsistencyRules() throws {
        let ratchet = try source("scripts/design-ratchet.txt")
        #expect(ratchet.contains("text_shrink=0"))
        #expect(ratchet.contains("raw_text_styles=0"))
        let guards = try source("scripts/check-ci-guards.sh")
        #expect(guards.contains("text_shrink"))
        #expect(guards.contains("raw_text_styles"))
    }
}
