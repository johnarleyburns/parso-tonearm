import Foundation
import Testing
@testable import TonearmCore

@Suite struct QueueAccessibilityTests {
    /// Queue rows no longer show a number: the old label leaked the physical
    /// queue offset ("28"), which is meaningless inside the sectioned queue.
    @Test func testRowLabelOmitsQueueRowNumber() {
        #expect(QueueAccessibility.rowLabel(title: "Song", artist: "Band") == "Song, Band")
        #expect(QueueAccessibility.rowLabel(title: "Song", artist: "") == "Song")
    }

    /// The visual row must lose the number too — the accessibility label
    /// alone does not prove the screen changed.
    @Test func testQueueRowDoesNotRenderPositionNumbers() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/NowPlaying/UpNextView.swift"),
            encoding: .utf8)
        #expect(!source.contains("Text(\"\\(position)\")"),
                "queue rows must not draw the physical queue offset")
        #expect(!source.contains("position: offset + 1"),
                "the row no longer needs a position at all")
        #expect(!source.contains("let position: Int"))
    }

    @Test func testRowStateAndHintDifferForCurrentTrack() {
        #expect(QueueAccessibility.rowValue(isCurrent: true) == "Now playing")
        #expect(QueueAccessibility.rowValue(isCurrent: false) == "")
        #expect(QueueAccessibility.rowHint(isCurrent: true) != QueueAccessibility.rowHint(isCurrent: false))
    }

    @Test func testControlLabelsAndTargetSize() {
        #expect(QueueAccessibility.reorderLabel(isReordering: true) == "Done Reordering")
        #expect(QueueAccessibility.reorderLabel(isReordering: false) == "Reorder Up Next")
        #expect(QueueAccessibility.keepPlayingValue(isOn: true) == "on")
        #expect(QueueAccessibility.keepPlayingValue(isOn: false) == "off")
        #expect(QueueAccessibility.minimumTargetSide >= 44)
    }
}
