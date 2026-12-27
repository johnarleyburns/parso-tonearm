import Foundation
import Testing

@testable import TonearmCore

/// iOS 27 no longer draws the A–Z rail for `sectionIndexTitle`, so a long list was arrows only.
@Suite struct CarPlayBrowseIndexTests {
    private func section(_ title: String, _ count: Int) -> LibraryBrowse.Section {
        LibraryBrowse.Section(indexTitle: title, entries: (0..<count).map {
            LibraryBrowse.Entry(id: "\(title)\($0)", kind: .song, title: "\(title)\($0)",
                                subtitle: nil, rows: [], indexTitle: title)
        })
    }

    private var alphabet: [LibraryBrowse.Section] {
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { section(String($0), 10) }
    }

    @Test func testAnyLetterIsReachableFromEightButtons() {
        let groups = CarPlayBrowseIndex.groups(alphabet)
        #expect(groups.count == 8)
        #expect(groups.flatMap(\.sections).map(\.indexTitle) == alphabet.map(\.indexTitle),
                "every letter appears once, in order")
        #expect(groups.first?.title.hasPrefix("A–") == true)
        #expect(groups.last?.title.hasSuffix("–Z") == true)
    }

    @Test func testGroupsFollowTheMusicNotTheAlphabet() {
        let groups = CarPlayBrowseIndex.groups([section("A", 5), section("S", 400), section("T", 5), section("Z", 30)])
        #expect(groups.contains { $0.title == "S" || $0.title == "A–S" })
        #expect(groups.allSatisfy { !$0.sections.isEmpty })
    }

    @Test func testShortListsStayPlain() {
        #expect(CarPlayBrowseIndex.groups([section("A", 8), section("B", 8), section("C", 4)]).isEmpty)
        #expect(CarPlayBrowseIndex.groups([section("A", 500)]).isEmpty, "one letter can't be split by letter")
    }

    /// Real bug: the row counter skipped songs hidden past 300 per letter, so every later tap
    /// started a different song.
    @Test func testARowAlwaysStartsItsOwnSong() {
        let all = [section("A", 350), section("B", 3)]
        let page = CarPlayBrowseIndex.page(all, of: all, limit: 100_000)
        let queue = all.flatMap(\.entries)
        for row in page.sections.flatMap(\.rows) { #expect(queue[row.queueIndex].id == row.entry.id) }

        let onlyB = CarPlayBrowseIndex.page([all[1]], of: all, limit: 500)
        #expect(onlyB.sections[0].rows.map(\.queueIndex) == [350, 351, 352])
    }

    /// CarPlay drops rows past its limit without a word.
    @Test func testAListOverTheLimitSaysHowManyAreMissing() {
        let all = [section("A", 300), section("B", 300)]
        let page = CarPlayBrowseIndex.page(all, of: all, limit: 500)
        #expect(page.sections.map(\.rows.count).reduce(0, +) == 499, "one row is kept for the note")
        #expect(page.hidden == 101)
        #expect(CarPlayBrowseIndex.page(all, of: all, limit: 600).hidden == 0)
    }

    @Test func testShowMoreReachesEverySongOnce() {
        let all = [section("A", 300), section("B", 300), section("C", 650)]
        var seen: [Int] = [], skipping = 0
        repeat {
            let page = CarPlayBrowseIndex.page(all, of: all, limit: 500, maximumSections: 2, skipping: skipping)
            seen += page.sections.flatMap(\.rows).map(\.queueIndex)
            skipping = page.hidden == 0 ? 1250 : 1250 - page.hidden
        } while skipping < 1250
        #expect(seen == Array(0..<1250))

        #expect(CarPlayBrowseIndex.window(count: 700, limit: 300) == 0..<299)
        #expect(CarPlayBrowseIndex.window(count: 700, limit: 300, skipping: 598) == 598..<700)
    }

    @Test func testCarPlayListsUseIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let builder = try String(contentsOf: root.appendingPathComponent(
            "Sources/App/CarPlay/CarPlayRootBuilder.swift"), encoding: .utf8)
        #expect(builder.contains("CarPlayBrowseIndex.groups("))
        #expect(builder.contains("CarPlayBrowseIndex.page("))
        #expect(builder.contains("CPGridTemplate("))
        #expect(!builder.contains("songIndex += 1"))
        #expect(!builder.contains("CPNowPlayingTemplate.shared, animated: true, completion: nil"),
                "a push past CarPlay's depth limit must not throw")
    }
}
