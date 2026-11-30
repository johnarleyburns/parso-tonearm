import Foundation
import Testing

/// Owner request: the supporter badge stays in the top-left toolbar (not in the scrolling
/// content), while Libraries and Settings share the trailing glass toolbar group.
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

    /// Owner request: Supporter is the top-left toolbar item; Libraries and
    /// Settings share the trailing glass toolbar group.
    @Test func testBadgeLivesInLeadingToolbarAndToolbarGroupsLibrariesWithSettings() throws {
        let source = try listenViewSource()
        let toolbarRange = try #require(source.range(of: ".toolbar {"))
        let guardRange = try #require(
            source.range(of: "if support.isSupporter && showSupporterHeartOnListen {"))
        let leadingRange = try #require(source.range(of: "ToolbarItem(placement: .topBarLeading)"))
        let badgeRange = try #require(source.range(of: "supporterBadge"))
        #expect(toolbarRange.lowerBound < guardRange.lowerBound)
        #expect(guardRange.lowerBound < leadingRange.lowerBound)
        #expect(leadingRange.lowerBound < badgeRange.lowerBound)
        #expect(!source.contains("supporterRow"),
                "Supporter must not be moved into the scrolling content")

        let groupRange = try #require(source.range(of: "ToolbarItemGroup(placement: .primaryAction)"))
        let afterGroup = source[groupRange.upperBound...]
        let librariesRange = try #require(afterGroup.range(of: "librariesButton"))
        let settingsRange = try #require(afterGroup.range(of: "settingsButton"))
        #expect(librariesRange.lowerBound < settingsRange.lowerBound,
                "Libraries and Settings are grouped in that order")
        #expect(source.contains("listen.libraries"))
    }

    /// The badge spells the word out explicitly rather than relying on a
    /// `Label`, so VoiceOver and the visual capsule always include it.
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

    /// The content-row capsule needs breathing room so the full word Supporter
    /// is covered by the glass.
    @Test func testBadgeAddsHorizontalRoomForTheFullWord() throws {
        let source = try listenViewSource()
        let declRange = try #require(source.range(of: "private var supporterBadge: some View {"))
        let closeRange = try #require(source.range(of: "\n    }", range: declRange.upperBound..<source.endIndex))
        let body = source[declRange.upperBound..<closeRange.lowerBound]
        #expect(body.contains(".padding(.horizontal, 10)"),
            "the toolbar glass needs padding so the full word Supporter is covered")
        #expect(!body.contains(".glassSurface"),
            "native toolbar glass replaces a manual content capsule")
    }
}
