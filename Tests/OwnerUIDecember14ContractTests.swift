import Foundation
import Testing

/// Owner pass for 2026-12-14: two small UI typography/pill fixes and the
/// documented Keep Playing one-by-one Sound Index chain. Each source contract
/// pins one requirement from
/// `docs/notes/owner-ui-keep-playing-chain-2026-12-14.md`.
@Suite struct OwnerUIDecember14ContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func block(_ text: String, from startMarker: String, to endMarker: String) throws -> Substring {
        let start = try #require(text.range(of: startMarker))
        let end = try #require(text.range(of: endMarker, range: start.upperBound..<text.endIndex))
        return text[start.lowerBound..<end.lowerBound]
    }

    /// Owner report: Find > Jamendo's "All genres" pill was visibly larger
    /// (callout font + glass 44pt capsule) than the Jamendo / Radio & Talk /
    /// Classical discovery pills. It must use the same shared FilterPillLabel
    /// chip as those pills.
    @Test func testJamendoAllGenresPillUsesTheSharedDiscoveryPillStyle() throws {
        let view = try source("Sources/Features/Find/CreativeCommonsFindView.swift")
        let selector = try block(
            view,
            from: "private var genreSelector: some View",
            to: "@ViewBuilder\n    private var content")
        #expect(selector.contains("FilterPillLabel(selected: false)"),
                "All genres must use the same FilterPillLabel as the discovery pill rail")
        #expect(!selector.contains(".glassSurface"),
                "All genres must not be a larger glass capsule than the other pills")
        #expect(!selector.contains("Typography.callout"),
                "All genres text must be captionStrong like the other pills, not body callout")
        #expect(selector.contains("line.3.horizontal.decrease.circle"),
                "the genre filter keeps its leading filter icon")
        #expect(selector.contains("find.jamendo.genre"))
        #expect(selector.contains("accessibilityValue"))
    }

    /// Owner report: Listen > Most Played's "This Week" was still rendered
    /// too large. A menu-style Picker ignores the caption font on iOS; the
    /// period control must style its visible label Text explicitly at the
    /// same Typography.caption size as Listening Stats' "Show more…".
    @Test func testMostPlayedPeriodMenuUsesTheShowMoreCaptionSize() throws {
        let menu = try source("Sources/Features/Listen/ListeningPeriodMenu.swift")
        #expect(menu.contains("Menu {"),
                "the period control must use a Menu with an explicit visible label")
        #expect(!menu.contains(".pickerStyle(.menu)"),
                "a menu-style Picker's selected label does not honor the caption font")
        let label = try block(menu, from: "} label: {", to: ".accessibilityLabel")
        #expect(label.contains("Text(title(for: selection))"),
                "the visible label shows the current period")
        #expect(label.contains(".font(Typography.caption)"),
                "the visible period label is caption-sized, matching Show more…")
        #expect(menu.contains("ForEach(ListeningPeriod.allCases)"))
        for title in ["This Week", "This Month", "This Year", "All Time"] {
            #expect(menu.contains(title), "missing period option \(title)")
        }

        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let showMore = try block(
            listen,
            from: "Button(\"Show more…\")",
            to: "accessibilityIdentifier(\"listen.stats.more\")")
        #expect(showMore.contains(".font(Typography.caption)"),
                "Show more remains the caption-size reference")
    }

    @Test func testReadmeDocumentsTheExactKeepPlayingChainAlgorithm() throws {
        let readme = try source("README.md")
        let start = try #require(readme.range(of: "## Keep Playing"))
        let tail = readme[start.upperBound...]
        let end = tail.range(of: "\n## ")?.lowerBound ?? tail.endIndex
        let section = String(tail[..<end])
        for needle in [
            "Sound Index", "±8%", "Camelot", "2A", "1A", "3A", "2B",
            "uniformly at random", "N + 1", "N + 2", "unindexed",
            "Shuffled · no match"
        ] {
            #expect(section.contains(needle),
                    "README Keep Playing section must document \(needle)")
        }
        #expect(!section.contains("nearest analysed track"),
                "the old relaxed-nearest algorithm must not be documented as current behavior")
    }
}
