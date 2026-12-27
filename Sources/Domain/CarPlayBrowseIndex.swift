import Foundation

/// Splits long CarPlay lists into pieces a driver can reach. iOS 27 stopped drawing the A–Z rail for
/// section index titles, and CarPlay silently drops rows past its own limit.
public enum CarPlayBrowseIndex {
    /// The most buttons a CarPlay grid shows.
    static let maximumGroups = 8
    /// Below this a plain list is quicker than an extra tap.
    static let minimumRows = 30

    public struct Group: Equatable, Sendable {
        public var sections: [LibraryBrowse.Section]
        public var firstLetter: String { sections.first?.indexTitle ?? "#" }
        public var title: String {
            let last = sections.last?.indexTitle ?? firstLetter
            return firstLetter == last ? firstLetter : "\(firstLetter)–\(last)"
        }
    }

    public struct Row: Equatable, Sendable {
        public var entry: LibraryBrowse.Entry
        /// Position in the whole list, which is also the play queue for songs.
        public var queueIndex: Int
    }

    public struct Page: Equatable, Sendable {
        public struct Section: Equatable, Sendable {
            public var indexTitle: String
            public var rows: [Row]
        }

        public var sections: [Section]
        /// Rows after this page. The list says so and offers them, never drops them quietly.
        public var hidden: Int
    }

    /// Up to eight letter ranges of similar size, in order. Empty when a plain list is better.
    public static func groups(_ sections: [LibraryBrowse.Section]) -> [Group] {
        var remainingRows = sections.reduce(0) { $0 + $1.entries.count }
        guard sections.count > 1, remainingRows >= minimumRows else { return [] }
        var groups: [Group] = []
        var current: [LibraryBrowse.Section] = []
        var currentRows = 0
        for (index, section) in sections.enumerated() {
            current.append(section)
            currentRows += section.entries.count
            let groupsLeft = maximumGroups - groups.count
            let sectionsLeft = sections.count - index - 1
            let isFull = currentRows * groupsLeft >= remainingRows
            // Never merge letters when each remaining one can have its own button.
            guard groupsLeft > 1, isFull || sectionsLeft < groupsLeft else { continue }
            groups.append(Group(sections: current))
            remainingRows -= currentRows
            current = []
            currentRows = 0
        }
        if !current.isEmpty { groups.append(Group(sections: current)) }
        return groups
    }

    /// The rows of `sections` that fit after `skipping`, keeping one row free for "Show more" when
    /// something is left over. `all` is the complete list the sections were taken from.
    public static func page(_ sections: [LibraryBrowse.Section],
                            of all: [LibraryBrowse.Section],
                            limit: Int,
                            maximumSections: Int = .max,
                            skipping: Int = 0) -> Page {
        var offsets: [String: Int] = [:]
        var offset = 0
        for section in all {
            offsets[section.indexTitle] = offset
            offset += section.entries.count
        }
        let total = sections.reduce(0) { $0 + $1.entries.count }
        var room = window(count: total, limit: limit, skipping: skipping).count
        var toSkip = skipping
        var shown = 0
        var result: [Page.Section] = []
        for section in sections {
            guard room > 0, result.count < max(1, maximumSections) else { break }
            guard toSkip < section.entries.count else { toSkip -= section.entries.count; continue }
            let start = offsets[section.indexTitle] ?? 0
            let rows = section.entries.enumerated().dropFirst(toSkip).prefix(room).map {
                Row(entry: $0.element, queueIndex: start + $0.offset)
            }
            toSkip = 0
            room -= rows.count
            shown += rows.count
            result.append(Page.Section(indexTitle: section.indexTitle, rows: rows))
        }
        return Page(sections: result, hidden: max(0, total - skipping - shown))
    }

    /// The part of a plain list that fits, with one row kept free when more follows.
    public static func window(count: Int, limit: Int, skipping: Int = 0) -> Range<Int> {
        let start = min(max(0, skipping), count)
        let left = count - start
        let limit = max(2, limit)
        return start..<(start + (left <= limit ? left : limit - 1))
    }
}
