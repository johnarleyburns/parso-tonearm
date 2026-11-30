import Foundation
import Testing

/// Real report: the supporter badge rendered as the first element of the Listen tab's scrolling
/// body (under the large "Listen" title) instead of the integrated top-right glass toolbar
/// `../parso-voxglass` uses (a `ToolbarItemGroup` next to Settings, no manual glass modifier —
/// native iOS 26+ toolbar glass renders it). These tests pin the corrected shape via source
/// inspection (no simulator), matching this repo's established convention — see
/// `Tests/RootTabNavigationContractTests.swift`.
@Suite struct ListenViewSupporterBadgeTests {
    private func listenViewSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Listen/ListenView.swift"),
            encoding: .utf8)
    }

    /// Pins the gate on the badge: it must render only when the listener has
    /// supported AND has not turned the badge off in Settings > Support.
    @Test func testBadgeIsGatedBehindIsSupporterAndTheShowHeartSetting() throws {
        let source = try listenViewSource()
        #expect(source.contains("@ObservedObject private var support = SupportDevelopmentStore.shared"),
            "ListenView must observe SupportDevelopmentStore.shared to react live to a purchase completing")
        #expect(source.contains("@AppStorage(\"showSupporterHeartOnListen\") private var showSupporterHeartOnListen = true"),
            "the Settings > Support knob is on by default after a purchase")

        let guardRange = try #require(
            source.range(of: "if support.isSupporter && showSupporterHeartOnListen {"))
        let badgeCallRange = try #require(source.range(of: "supporterBadge"))
        #expect(guardRange.lowerBound < badgeCallRange.lowerBound,
            "the supporter + setting guard must come before the first supporterBadge reference")
    }

    /// Pins the accessibility identifier the (hand-run, out-of-scope-here)
    /// UI regression suite would key off of.
    @Test func testBadgeHasStableAccessibilityIdentifier() throws {
        let source = try listenViewSource()
        let count = source.components(separatedBy: "\"listen.supporterBadge\"").count - 1
        #expect(count == 1, "listen.supporterBadge identifier must be present exactly once")
    }

    /// Owner request: the Supporter badge belongs on the far left, standalone,
    /// separate from Settings on the top right — not grouped beside it.
    @Test func testBadgeLivesInTheLeadingToolbarAndSettingsStaysTrailing() throws {
        let source = try listenViewSource()
        let toolbarRange = try #require(source.range(of: ".toolbar {"))
        let leadingRange = try #require(source.range(of: "ToolbarItem(placement: .topBarLeading)"))
        let guardRange = try #require(
            source.range(of: "if support.isSupporter && showSupporterHeartOnListen {"))
        let badgeRange = try #require(source.range(of: "supporterBadge"))
        let primaryRange = try #require(source.range(of: "ToolbarItem(placement: .primaryAction)"))

        #expect(toolbarRange.lowerBound < guardRange.lowerBound,
            "the supporter badge must be declared inside a .toolbar { } block")
        #expect(guardRange.lowerBound < leadingRange.lowerBound,
            "the isSupporter guard must wrap the leading ToolbarItem")
        #expect(leadingRange.lowerBound < badgeRange.lowerBound,
            "the badge must be the content of the leading ToolbarItem")
        #expect(badgeRange.lowerBound < primaryRange.lowerBound,
            "Settings has its own trailing ToolbarItem, separate from the leading badge")
        #expect(!source.contains("ToolbarItemGroup(placement: .primaryAction)"),
            "the badge must not share Settings' grouped toolbar item")
        #expect(source.contains("settingsButton"),
            "Settings must remain its own trailing toolbar button")

        #expect(!source.contains("} else {\n                    Spacer().frame(height: 16)"),
            "the old body-inline badge/else-spacer branch must be gone")
    }

    /// Real report: the home page showed only a heart; the word "Supporter" was missing. A
    /// `Label` in a navigation-bar toolbar collapses to its icon, so the badge must spell the
    /// text out explicitly (the same HStack shape voxglass uses).
    @Test func testBadgeRendersTheWordSupporterBesideTheHeart() throws {
        let source = try listenViewSource()
        let declRange = try #require(source.range(of: "private var supporterBadge: some View {"))
        let closeRange = try #require(source.range(of: "\n    }", range: declRange.upperBound..<source.endIndex))
        let body = source[declRange.upperBound..<closeRange.lowerBound]
        #expect(body.contains("Image(systemName: \"heart.fill\")"))
        #expect(body.contains("Text(\"Supporter\")"),
            "the toolbar renders a Label icon-only; the word must be an explicit Text")
        #expect(!body.contains("Label(\"Supporter\""),
            "Label collapses to heart-only in a nav-bar toolbar")
    }

    /// Owner report: the toolbar glass clipped the right edge of "Supporter".
    /// The badge needs its own horizontal breathing room inside the system glass.
    @Test func testBadgeAddsHorizontalRoomForTheFullWord() throws {
        let source = try listenViewSource()
        let declRange = try #require(source.range(of: "private var supporterBadge: some View {"))
        let closeRange = try #require(source.range(of: "\n    }", range: declRange.upperBound..<source.endIndex))
        let body = source[declRange.upperBound..<closeRange.lowerBound]
        #expect(body.contains(".padding(.horizontal, 8)"),
            "the glass needs padding so the full word Supporter is covered")
    }

    /// No manual glass surface on the badge — native iOS 26+ toolbar glass renders it, matching
    /// voxglass's badge (which has no explicit glass modifier either).
    @Test func testBadgeHasNoManualGlassSurface() throws {
        let source = try listenViewSource()
        let declRange = try #require(source.range(of: "private var supporterBadge: some View {"))
        let closeRange = try #require(source.range(of: "\n    }", range: declRange.upperBound..<source.endIndex))
        let body = source[declRange.upperBound..<closeRange.lowerBound]
        #expect(!body.contains(".glassSurface"),
            "native toolbar glass replaces the manual glassSurface modifier")
    }
}
