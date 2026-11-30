import Foundation
import Testing

/// Field-testing follow-up: keep the App Store submission surface honest and
/// reviewable. These are source/resource contracts because the app's SwiftUI
/// views are outside the host-compilable TonearmCore target.
@Suite struct AppStoreReadinessTests {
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

    // MARK: - Localization

    /// Copy added or touched by the field-testing pass must not fall back to
    /// English in six of the seven shipped languages.
    @Test func testFieldTestingCopyIsTranslatedInEveryShippedLanguage() throws {
        let keys = [
            "Add Music to Apple Watch",
            "Add to Watch",
            "Appearance",
            "Appearance, Privacy Policy, license and version",
            "Apple Watch & Sync",
            "Cached audio size and eviction",
            "Cancel its pending transfer and remove it from every selected watch collection. Your iPhone copy is kept.",
            "CarPlay voice search",
            "CarPlay voice search uses Apple's Speech framework entirely on this device. The microphone audio and transcript never leave your iPhone, and Platterhead never stores them.",
            "Check Downloaded Cloud Tracks",
            "Clear",
            "Clear Jump Back In?",
            "Download to watch?",
            "Downloads, connection and sync",
            "Downloads, repairs and custom artwork",
            "Follows your iPhone or choose a language for Platterhead",
            "Jamendo Key",
            "License",
            "Listening, crossfade and Siri",
            "Music comes from this iPhone. Download tracks or playlists from My Music or Now Playing.",
            "No accounts of ours · no ads · no analytics · talks only to archive.org (URL only for public; Keychain for private lists), Apple artwork search, and libraries you explicitly connect",
            "On My Watch",
            "Privacy Policy",
            "Read the full policy",
            "Removal requested; waiting for the watch report.",
            "Remove from Apple Watch?",
            "Scheduled for Apple Watch",
            "Show supporter heart on Listen",
            "Show the heart and Supporter badge on the Listen tab",
            "Sync",
            "Sync now",
            "Sync updates your watch's music list and status. Audio files transfer separately; submitted files count as downloaded only after installation.",
            "Thanks for supporting Platterhead",
            "The App Store couldn't load the contribution. Tap to try again.",
            "The App Store couldn't verify the purchase. Nothing was unlocked.",
            "The contribution did not complete. Please try again.",
            "The contribution isn't available from the App Store right now.",
            "This also resets Listening Stats — play counts, streaks, Top 10s, and Year in Review. This cannot be undone.",
            "Version",
            "Yes, download",
            "You can download any track to your watch and listen offline, it is recommended you turn OFF bluetooth and connect both watch and phone to the same wifi for best syncing of tracks from the phone to the watch",
            "You have the Supporter badge",
            "Your contribution is pending approval.",
            "A one-time, optional %@ — every feature is already free",
        ]
        let locales = ["en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans"]
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: Any])
        for key in keys {
            let entry = try #require(strings[key] as? [String: Any], "missing catalog key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any],
                                             "missing localizations for \(key)")
            for locale in locales {
                let localization = try #require(localizations[locale] as? [String: Any],
                                                "\(key) missing \(locale)")
                let unit = try #require(localization["stringUnit"] as? [String: Any],
                                        "\(key) has no stringUnit for \(locale)")
                let value = try #require(unit["value"] as? String,
                                         "\(key) has no value for \(locale)")
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(key) is empty for \(locale)")
            }
        }
    }

    // MARK: - Accessibility

    @Test func testSwipeOnlyDeleteRetainsAVoiceOverAction() throws {
        let music = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(music.contains(".accessibilityAction(named: Text(\"Remove from Apple Watch\"))"),
                "VoiceOver needs a non-swipe way to delete a watch track")
        #expect(!music.contains("Text(detail).font(Typography.caption)\n                                    .foregroundStyle(Palette.inkTertiary)\n                                    .lineLimit(1)"))
    }

    @Test func testSettingsRowsHideDecorativeGlyphsFromVoiceOver() throws {
        let row = try source("Sources/Features/Settings/SettingsRow.swift")
        let hiddenCount = row.components(separatedBy: ".accessibilityHidden(true)").count - 1
        #expect(hiddenCount >= 2,
                "the leading icon and trailing chevron are decorative; the row text is the label")
        let language = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        #expect(language.contains("Image(systemName: \"arrow.up.right\")"))
        #expect(language.contains(".accessibilityHidden(true)"),
                "the external-link glyph is decorative too")
    }

    @Test func testSourceOverflowMenuHasAVoiceOverName() throws {
        let detail = try source("Sources/Features/Sources/SourceDetailView.swift")
        #expect(detail.contains(".accessibilityLabel(\"More\")"),
                "the ellipsis-only library menu needs a spoken name")
    }

    @Test func testCustomTransitionsRespectReduceMotion() throws {
        let motion = try source("Sources/DesignSystem/Motion.swift")
        #expect(motion.contains("UIAccessibility.isReduceMotionEnabled"),
                "Motion.perform must not animate for people who turn Reduce Motion on")
    }

    /// WCAG AA for normal-size text is 4.5:1. The brass accent was 4.42:1 on
    /// the raised light card, so the light asset was darkened just enough to
    /// pass without changing the brand hue.
    @Test func testSemanticTextColorsMeetWCAGAA() throws {
        let pairs = [
            ("ink", "surfaceRaised"),
            ("inkSecondary", "surfaceRaised"),
            ("inkTertiary", "surfaceRaised"),
            ("inkTertiary", "surface"),
            ("accent", "surfaceRaised"),
            ("accent", "surface"),
            ("accentOnFill", "accent"),
            ("danger", "surfaceRaised"),
            ("success", "surfaceRaised"),
        ]
        for (foreground, background) in pairs {
            let fg = try colorAsset(foreground)
            let bg = try colorAsset(background)
            for dark in [false, true] {
                let foregroundColor = try #require(fg[dark])
                let backgroundColor = try #require(bg[dark])
                let ratio = contrast(foregroundColor, backgroundColor)
                #expect(ratio >= 4.5,
                        "\(foreground) on \(background) in \(dark ? "dark" : "light") is \(ratio):1")
            }
        }
    }

    private struct RGB {
        var red: Double
        var green: Double
        var blue: Double

        var relativeLuminance: Double {
            func linear(_ component: Double) -> Double {
                component <= 0.04045
                    ? component / 12.92
                    : pow((component + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
    }

    private func contrast(_ foreground: RGB, _ background: RGB) -> Double {
        let a = foreground.relativeLuminance
        let b = background.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private func colorAsset(_ name: String) throws -> [Bool: RGB] {
        let url = root.appendingPathComponent(
            "Resources/Assets.xcassets/Palette/\(name).colorset/Contents.json")
        let data = try Data(contentsOf: url)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let colors = try #require(json["colors"] as? [[String: Any]])
        var result: [Bool: RGB] = [:]
        for entry in colors {
            let appearances = entry["appearances"] as? [[String: Any]] ?? []
            let dark = appearances.contains { $0["value"] as? String == "dark" }
            let components = try #require((entry["color"] as? [String: Any])?["components"] as? [String: Any])
            let rgb = RGB(
                red: try #require(Double(components["red"] as? String ?? "")),
                green: try #require(Double(components["green"] as? String ?? "")),
                blue: try #require(Double(components["blue"] as? String ?? "")))
            if result[dark] == nil { result[dark] = rgb }
        }
        #expect(result[false] != nil && result[true] != nil, "\(name) needs light and dark values")
        return result
    }

    // MARK: - Privacy

    @Test func testCarPlayVoiceSearchPrefersOnDeviceRecognitionAndIsDisclosed() throws {
        let voice = try source("Sources/App/CarPlay/CarPlayVoiceSearchController.swift")
        #expect(voice.contains("guard recognizer.supportsOnDeviceRecognition else"),
                "do not offer voice search without a local model")
        #expect(voice.contains("request.requiresOnDeviceRecognition = true"),
                "never fall back to Apple's server speech recognition")
        let privacy = try source("Sources/Features/Settings/SettingsView.swift")
        #expect(privacy.contains("CarPlay voice search"))
        #expect(privacy.localizedCaseInsensitiveContains("entirely on this device"))
    }

    @Test func testEveryPrivacyManifestIsHonestAndComplete() throws {
        let requiredAppCategories: Set<String> = [
            "NSPrivacyAccessedAPICategoryUserDefaults",
            "NSPrivacyAccessedAPICategoryFileTimestamp",
            "NSPrivacyAccessedAPICategoryDiskSpace",
            "NSPrivacyAccessedAPICategorySystemBootTime",
        ]
        let manifests = [
            "Resources/PrivacyInfo.xcprivacy",
            "ShareExtension/PrivacyInfo.xcprivacy",
            "SiriIntentsExtension/PrivacyInfo.xcprivacy",
            "WatchApp/PrivacyInfo.xcprivacy",
            "WatchWidgets/PrivacyInfo.xcprivacy",
            "WidgetsExtension/PrivacyInfo.xcprivacy",
        ]
        for path in manifests {
            let manifest = try plist(path)
            #expect(manifest["NSPrivacyTracking"] as? Bool == false, "\(path) must not track")
            #expect((manifest["NSPrivacyTrackingDomains"] as? [Any])?.isEmpty == true,
                    "\(path) declares tracking domains")
            #expect((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true,
                    "\(path) claims collected data; the app collects none")
        }
        let app = try plist("Resources/PrivacyInfo.xcprivacy")
        let accessed = try #require(app["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let categories = Set(accessed.compactMap { $0["NSPrivacyAccessedAPIType"] as? String })
        #expect(categories == requiredAppCategories,
                "the app manifest must declare every required-reason API category it actually uses")

        let project = try source("project.yml")
        #expect(project.contains("path: Resources"),
                "the app privacy manifest ships inside the app's Resources source")
        for path in manifests.dropFirst() {
            #expect(project.contains(path), "\(path) must be copied into its extension bundle")
        }
    }

    @Test func testUsageStringsAndExportComplianceArePresent() throws {
        let info = try plist("Sources/App/Info.plist")
        for key in [
            "NSLocalNetworkUsageDescription",
            "NSMicrophoneUsageDescription",
            "NSSiriUsageDescription",
            "NSSpeechRecognitionUsageDescription",
        ] {
            let value = try #require(info[key] as? String, "missing \(key)")
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        #expect(info["ITSAppUsesNonExemptEncryption"] as? Bool == false)
        #expect(info["UIBackgroundModes"] as? [String] == ["audio", "processing"])

        let localizedInfo = try plistStringDictionary("Resources/InfoPlist.xcstrings")
        for key in [
            "NSLocalNetworkUsageDescription",
            "NSMicrophoneUsageDescription",
            "NSSiriUsageDescription",
            "NSSpeechRecognitionUsageDescription",
        ] {
            let entry = try #require(localizedInfo[key] as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            #expect(Set(localizations.keys) == ["de", "en", "es", "fr", "ja", "pt-BR", "zh-Hans"],
                    "\(key) must ship in all seven languages")
        }
    }

    // MARK: - StoreKit

    @Test func testSupporterProductMatchesTheStoreKitConfiguration() throws {
        let store = try source("Sources/Support/SupportDevelopmentStore.swift")
        #expect(store.contains("guru.parso.tonearm.support.dev"))
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Tonearm.storekit"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let products = try #require(json["products"] as? [[String: Any]])
        let product = try #require(products.first {
            $0["productID"] as? String == "guru.parso.tonearm.support.dev"
        }, "the StoreKit config must contain the product the app requests")
        #expect(product["type"] as? String == "Consumable",
                "the one-time tip is a consumable IAP; there is nothing to restore")
        let description = try #require((product["localizations"] as? [[String: Any]])?.first?["description"] as? String)
        #expect(description.contains("does not unlock any feature"))
        let project = try source("project.yml")
        #expect(project.contains("storeKitConfiguration: Resources/Tonearm.storekit"),
                "the Tonearm scheme must use the checked-in StoreKit configuration")
    }

    // MARK: - Submission notes

    @Test func testReviewNotesCoverTheNoAccountNoDataPath() throws {
        let notes = try source("docs/app-store-review.md")
        for phrase in ["Data Not Collected", "No account", "Review Notes", "CarPlay", "consumable"] {
            #expect(notes.localizedCaseInsensitiveContains(phrase), "review notes missing \(phrase)")
        }
    }

    private func plistStringDictionary(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(json["strings"] as? [String: Any])
    }
}
