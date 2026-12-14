import Foundation
import Testing

/// Owner UI pass on Now Playing and Listen:
/// - Listening Stats used to show both a "Done" button and the shared "<";
///   only the chevron should dismiss the sheet.
/// - The queue was a raised, outlined card with a leading icon/number gutter.
///   It should read like Listen's Most Played list: plain rows, artwork first,
///   one-line provenance, and hairline separators.
/// - Now Playing is a pushed screen, so its fake sheet grabber is gone and the
///   top-left "<" is the only dismissal affordance.
/// - The Listen song list is now called "Most Played".
/// - The shortened queue copy ships in all seven app languages.
@Suite struct QueueAndListenChromeContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func block(_ text: String, from startMarker: String, to endMarker: String) throws -> Substring {
        let start = try #require(text.range(of: startMarker))
        let end = try #require(text.range(of: endMarker, range: start.upperBound..<text.endIndex))
        return text[start.lowerBound..<end.lowerBound]
    }

    @Test func testListeningStatsUsesOnlyTheSharedChevronToDismiss() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("ListeningStatsDetailView(stats: appState.listeningStats).sheetDismissChrome()"),
                "the sheet keeps the shared upper-left chevron")

        let stats = try source("Sources/Features/Listen/ListeningStatsDetailView.swift")
        #expect(!stats.contains("Button(\"Done\")"),
                "Done duplicated the shared chevron in the same upper-left corner")
        #expect(stats.contains("ShareLink(item: stats.yearInReview.shareText)"),
                "the unrelated share action stays")
    }

    @Test func testQueueRowsLeadWithArtworkAndUseOneLineProvenance() throws {
        let queue = try source("Sources/Features/NowPlaying/UpNextView.swift")
        let row = try block(queue,
                            from: "private struct QueueRow: View {",
                            to: "private struct WhyThisTrackModifier")

        #expect(!row.contains("speaker.wave.2.fill"),
                "the current-track speaker glyph pushed the artwork and text to the right")
        #expect(!row.contains("ZStack"),
                "the fixed leading gutter is gone, so artwork and text start at the page margin")
        #expect(!row.contains("width: 20"))

        let thumbnail = try #require(row.range(of: "TrackRowThumbnail("))
        let media = try #require(row.range(of: "MediaRowText("))
        #expect(thumbnail.lowerBound < media.lowerBound, "artwork is the first row element")

        #expect(row.contains("detailLineLimit: 1"),
                "provenance must stay on a single line instead of wrapping to two")
        #expect(!row.contains("detailLineLimit: 2"))
        #expect(!row.contains(".padding(.horizontal, Metrics.spacingM)"),
                "there is no extra inner card inset around the row")
        #expect(!row.contains(".background(isCurrent"),
                "queue rows are plain list rows, not tinted cards")
        #expect(!row.contains(".overlay(RoundedRectangle"),
                "queue rows lose their outlined card treatment")
    }

    @Test func testQueueDropsTheOutlinedCardAndUsesListenListChrome() throws {
        let queue = try source("Sources/Features/NowPlaying/UpNextView.swift")
        #expect(!queue.contains(".background(Palette.surfaceRaised"),
                "the giant raised card around the queue is removed")
        #expect(!queue.contains(".strokeBorder(Palette.hairline)"),
                "the giant outline rectangle around the queue is removed")
        #expect(queue.contains("Divider().overlay(Palette.hairline)"),
                "queue rows use the same faint separators as Listen's Most Played list")
        #expect(queue.contains(".padding(.vertical, Metrics.rowVerticalPadding)"),
                "queue rows use the shared list row rhythm")
        #expect(queue.contains(".frame(minHeight: Metrics.minimumHitTarget"),
                "queue rows keep the minimum hit target")
        #expect(queue.contains("Text(\"Queue\")"))
    }

    @Test func testNowPlayingUsesTheChevronNotAFakeSheetGrabber() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(!nowPlaying.contains("SheetGrabber()"),
                "Now Playing is a pushed screen; the fake sheet handle is removed")
        #expect(nowPlaying.contains("BackChevronButton(identifier: \"np.back\")"),
                "the top-left chevron is the only dismissal affordance")
        #expect(!nowPlaying.contains("swipe-down Now Playing sheet"))
    }

    @Test func testListenTopSongsIsCalledMostPlayed() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("SectionHeaderWithAccessory(title: \"Most Played\")"))
        #expect(!listen.contains("Most Listened to Songs"))
    }

    @Test func testShortQueueCopyIsTranslatedForEveryLocale() throws {
        let keys = ["Most Played", "Match · %@ BPM · %@", "Shuffled · no match"]
        let locales = ["en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans"]
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: Any])

        for key in keys {
            let entry = try #require(strings[key] as? [String: Any],
                                     "missing catalog key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any],
                                             "missing localizations for \(key)")
            #expect(Set(localizations.keys) == Set(locales),
                    "\(key) must ship in all seven app languages")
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

        #expect(strings["Most Listened to Songs"] == nil,
                "the retired title must not linger in the catalog")
        #expect(strings["Nearest match · %@ BPM · %@"] == nil,
                "the retired long queue label must not linger in the catalog")
    }
}
