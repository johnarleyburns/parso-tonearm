import Foundation

/// The window Listen's "Most Played" picker selects. `week`,
/// `month` and `year` are the local calendar windows ("this week", "this
/// month", "this year"); `allTime` has no lower bound.
public enum ListeningPeriod: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case week
    case month
    case year
    case allTime

    public var id: String { rawValue }

    /// First instant included in the window, or nil for all time.
    public func start(calendar: Calendar = .current, now: Date = Date()) -> Date? {
        switch self {
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: now)?.start
        case .month:
            return calendar.dateInterval(of: .month, for: now)?.start
        case .year:
            return calendar.dateInterval(of: .year, for: now)?.start
        case .allTime:
            return nil
        }
    }
}

public enum ListeningStats {
    public struct Summary: Equatable, Sendable {
        public var totalPlayCount: Int
        public var totalListeningTime: TimeInterval
        public var currentStreakDays: Int
        public var longestStreakDays: Int
        public var topTracks: [TrackRank]
        public var topArtists: [NameRank]
        public var topAlbums: [NameRank]
        public var dailyRollups: [PeriodRollup]
        public var monthlyRollups: [PeriodRollup]
        public var yearlyRollups: [PeriodRollup]
        public var yearInReview: YearInReview

        public static let empty = Summary(
            totalPlayCount: 0,
            totalListeningTime: 0,
            currentStreakDays: 0,
            longestStreakDays: 0,
            topTracks: [],
            topArtists: [],
            topAlbums: [],
            dailyRollups: [],
            monthlyRollups: [],
            yearlyRollups: [],
            yearInReview: YearInReview(year: 0, playCount: 0, listeningTime: 0,
                                       topArtist: nil, topTrack: nil, shareText: ""))
    }

    public struct TrackRank: Equatable, Identifiable, Sendable {
        public var row: TrackRow
        public var playCount: Int
        public var listeningTime: TimeInterval
        public var id: Int64 { row.id }
    }

    public struct NameRank: Equatable, Identifiable, Sendable {
        public var name: String
        public var playCount: Int
        public var listeningTime: TimeInterval
        /// A representative track, used only for artwork in the home shelves.
        public var artworkRow: TrackRow? = nil
        public var id: String { name }
    }

    public struct PeriodRollup: Equatable, Identifiable, Sendable {
        public var start: Date
        public var playCount: Int
        public var listeningTime: TimeInterval
        public var id: Date { start }
    }

    public struct YearInReview: Equatable, Sendable {
        public var year: Int
        public var playCount: Int
        public var listeningTime: TimeInterval
        public var topArtist: String?
        public var topTrack: String?
        public var shareText: String
    }

    /// The small rolling window used by Listen's generated "Your Listening"
    /// blurb. It deliberately excludes older history so the copy describes
    /// the past seven calendar days, not all-time totals.
    public struct WeeklySnapshot: Equatable, Sendable {
        public var start: Date
        public var playCount: Int
        public var listeningTime: TimeInterval
        public var activeDays: Int
        public var topTracks: [TrackRank]
        public var topArtists: [NameRank]

        public static let empty = WeeklySnapshot(
            start: .distantPast,
            playCount: 0,
            listeningTime: 0,
            activeDays: 0,
            topTracks: [],
            topArtists: [])
    }

    public static func summarize(
        events: [PlayEvent],
        tracks: [TrackRow],
        calendar: Calendar = .current,
        now: Date = Date(),
        rankLimit: Int = 5
    ) -> Summary {
        let rowsByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        var trackBuckets: [Int64: TrackBucket] = [:]
        var artistBuckets: [String: NameBucket] = [:]
        var albumBuckets: [String: NameBucket] = [:]
        var totalListeningTime: TimeInterval = 0

        for event in events {
            guard let row = rowsByID[event.trackId] else { continue }
            let listened = listenedSeconds(for: event, row: row)
            totalListeningTime += listened

            trackBuckets[event.trackId, default: TrackBucket(row: row)]
                .addPlay(listenedSeconds: listened)
            artistBuckets[artistName(for: row), default: NameBucket(name: artistName(for: row), artworkRow: row)]
                .addPlay(listenedSeconds: listened)
            albumBuckets[albumName(for: row), default: NameBucket(name: albumName(for: row), artworkRow: row)]
                .addPlay(listenedSeconds: listened)
        }

        let topTracks = rankedTracks(Array(trackBuckets.values), limit: rankLimit)
        let topArtists = rankedNames(Array(artistBuckets.values), limit: rankLimit)
        let topAlbums = rankedNames(Array(albumBuckets.values), limit: rankLimit)
        let dailyRollups = rollups(events: events, rowsByID: rowsByID, period: .day, calendar: calendar)
        let monthlyRollups = rollups(events: events, rowsByID: rowsByID, period: .month, calendar: calendar)
        let yearlyRollups = rollups(events: events, rowsByID: rowsByID, period: .year, calendar: calendar)
        let streaks = streaks(from: events.map(\.playedAt), calendar: calendar, now: now)
        let yearInReview = review(
            year: calendar.component(.year, from: now),
            events: events,
            rowsByID: rowsByID,
            calendar: calendar,
            rankLimit: rankLimit)

        return Summary(
            totalPlayCount: events.count,
            totalListeningTime: totalListeningTime,
            currentStreakDays: streaks.current,
            longestStreakDays: streaks.longest,
            topTracks: topTracks,
            topArtists: topArtists,
            topAlbums: topAlbums,
            dailyRollups: dailyRollups,
            monthlyRollups: monthlyRollups,
            yearlyRollups: yearlyRollups,
            yearInReview: yearInReview)
    }

    /// Rolling seven-calendar-day view for the Listen blurb. "Seven days"
    /// means today plus the six preceding local calendar days.
    public static func lastSevenDays(
        events: [PlayEvent],
        tracks: [TrackRow],
        calendar: Calendar = .current,
        now: Date = Date(),
        rankLimit: Int = 3
    ) -> WeeklySnapshot {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -6, to: today) else {
            return .empty
        }
        let rowsByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        let recent = events.filter { $0.playedAt >= start && $0.playedAt <= now }

        var trackBuckets: [Int64: TrackBucket] = [:]
        var artistBuckets: [String: NameBucket] = [:]
        var totalListeningTime: TimeInterval = 0
        var activeDays: Set<Date> = []
        for event in recent {
            guard let row = rowsByID[event.trackId] else { continue }
            let listened = listenedSeconds(for: event, row: row)
            totalListeningTime += listened
            activeDays.insert(calendar.startOfDay(for: event.playedAt))
            trackBuckets[event.trackId, default: TrackBucket(row: row)]
                .addPlay(listenedSeconds: listened)
            let artist = artistName(for: row)
            artistBuckets[artist, default: NameBucket(name: artist, artworkRow: row)]
                .addPlay(listenedSeconds: listened)
        }

        return WeeklySnapshot(
            start: start,
            playCount: recent.count,
            listeningTime: totalListeningTime,
            activeDays: activeDays.count,
            topTracks: rankedTracks(Array(trackBuckets.values), limit: rankLimit),
            topArtists: rankedNames(Array(artistBuckets.values), limit: rankLimit))
    }

    /// Ranks tracks by credited play count inside one Listen window. This is
    /// the same bucket/tie-break logic as the all-time summary, but with a
    /// lower bound so the Listen picker can ask for "this month" without
    /// re-deriving every other summary.
    public static func topTracks(
        events: [PlayEvent],
        tracks: [TrackRow],
        since: Date?,
        limit: Int = 10
    ) -> [TrackRank] {
        let rowsByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        var trackBuckets: [Int64: TrackBucket] = [:]
        for event in events {
            if let since, event.playedAt < since { continue }
            guard let row = rowsByID[event.trackId] else { continue }
            let listened = listenedSeconds(for: event, row: row)
            trackBuckets[event.trackId, default: TrackBucket(row: row)]
                .addPlay(listenedSeconds: listened)
        }
        return rankedTracks(Array(trackBuckets.values), limit: limit)
    }

    /// Period-scoped artist ranking, using the same credited-listening and
    /// tie-break rules as the all-time summary.
    public static func topArtists(
        events: [PlayEvent],
        tracks: [TrackRow],
        since: Date?,
        limit: Int = 10
    ) -> [NameRank] {
        topNames(events: events, tracks: tracks, since: since, limit: limit,
                 name: artistName(for:))
    }

    /// Period-scoped album ranking.
    public static func topAlbums(
        events: [PlayEvent],
        tracks: [TrackRow],
        since: Date?,
        limit: Int = 10
    ) -> [NameRank] {
        topNames(events: events, tracks: tracks, since: since, limit: limit,
                 name: albumName(for:))
    }

    private static func topNames(
        events: [PlayEvent],
        tracks: [TrackRow],
        since: Date?,
        limit: Int,
        name: (TrackRow) -> String
    ) -> [NameRank] {
        let rowsByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        var buckets: [String: NameBucket] = [:]
        for event in events {
            if let since, event.playedAt < since { continue }
            guard let row = rowsByID[event.trackId] else { continue }
            let value = name(row)
            let listened = listenedSeconds(for: event, row: row)
            buckets[value, default: NameBucket(name: value, artworkRow: row)]
                .addPlay(listenedSeconds: listened)
        }
        return rankedNames(Array(buckets.values), limit: limit)
    }

    private enum Period {
        case day
        case month
        case year
    }

    private struct TrackBucket {
        var row: TrackRow
        var playCount = 0
        var listeningTime: TimeInterval = 0

        mutating func addPlay(listenedSeconds: TimeInterval) {
            playCount += 1
            listeningTime += listenedSeconds
        }
    }

    private struct NameBucket {
        var name: String
        var artworkRow: TrackRow? = nil
        var playCount = 0
        var listeningTime: TimeInterval = 0

        mutating func addPlay(listenedSeconds: TimeInterval) {
            playCount += 1
            listeningTime += listenedSeconds
        }
    }

    private static func rankedTracks(_ buckets: [TrackBucket], limit: Int) -> [TrackRank] {
        buckets.sorted { left, right in
            if left.playCount != right.playCount { return left.playCount > right.playCount }
            if left.listeningTime != right.listeningTime { return left.listeningTime > right.listeningTime }
            let leftKey = trackSortKey(left.row)
            let rightKey = trackSortKey(right.row)
            if leftKey != rightKey { return leftKey < rightKey }
            return left.row.id < right.row.id
        }
        .prefix(max(0, limit))
        .map { TrackRank(row: $0.row, playCount: $0.playCount, listeningTime: $0.listeningTime) }
    }

    private static func rankedNames(_ buckets: [NameBucket], limit: Int) -> [NameRank] {
        buckets.sorted { left, right in
            if left.playCount != right.playCount { return left.playCount > right.playCount }
            if left.listeningTime != right.listeningTime { return left.listeningTime > right.listeningTime }
            return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
        }
        .prefix(max(0, limit))
        .map {
            NameRank(
                name: $0.name, playCount: $0.playCount, listeningTime: $0.listeningTime,
                artworkRow: $0.artworkRow)
        }
    }

    private static func rollups(
        events: [PlayEvent],
        rowsByID: [Int64: TrackRow],
        period: Period,
        calendar: Calendar
    ) -> [PeriodRollup] {
        var buckets: [Date: PeriodRollup] = [:]
        for event in events {
            let start = periodStart(for: event.playedAt, period: period, calendar: calendar)
            let listened = rowsByID[event.trackId].map {
                listenedSeconds(for: event, row: $0)
            } ?? 0
            var rollup = buckets[start] ?? PeriodRollup(start: start, playCount: 0, listeningTime: 0)
            rollup.playCount += 1
            rollup.listeningTime += listened
            buckets[start] = rollup
        }
        return buckets.values.sorted { $0.start < $1.start }
    }

    private static func streaks(
        from dates: [Date],
        calendar: Calendar,
        now: Date
    ) -> (current: Int, longest: Int) {
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        guard !days.isEmpty else { return (0, 0) }
        let sortedDays = days.sorted()

        var longest = 1
        var run = 1
        for index in sortedDays.indices.dropFirst() {
            let previous = sortedDays[sortedDays.index(before: index)]
            let current = sortedDays[index]
            if calendar.dateComponents([.day], from: previous, to: current).day == 1 {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
        }

        var current = 0
        var day = calendar.startOfDay(for: now)
        while days.contains(day) {
            current += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }

        return (current, longest)
    }

    private static func review(
        year: Int,
        events: [PlayEvent],
        rowsByID: [Int64: TrackRow],
        calendar: Calendar,
        rankLimit: Int
    ) -> YearInReview {
        let eventsThisYear = events.filter { calendar.component(.year, from: $0.playedAt) == year }
        let summary = summarizeForReview(
            events: eventsThisYear,
            rowsByID: rowsByID,
            rankLimit: rankLimit)
        let topArtist = summary.topArtists.first?.name
        let topTrack = summary.topTracks.first?.row.track.title
        let text = shareText(year: year, playCount: eventsThisYear.count,
                             listeningTime: summary.totalListeningTime,
                             topArtist: topArtist, topTrack: topTrack)
        return YearInReview(year: year, playCount: eventsThisYear.count,
                            listeningTime: summary.totalListeningTime,
                            topArtist: topArtist, topTrack: topTrack,
                            shareText: text)
    }

    private static func summarizeForReview(
        events: [PlayEvent],
        rowsByID: [Int64: TrackRow],
        rankLimit: Int
    ) -> (totalListeningTime: TimeInterval, topTracks: [TrackRank], topArtists: [NameRank]) {
        var trackBuckets: [Int64: TrackBucket] = [:]
        var artistBuckets: [String: NameBucket] = [:]
        var total: TimeInterval = 0

        for event in events {
            guard let row = rowsByID[event.trackId] else { continue }
            let listened = listenedSeconds(for: event, row: row)
            total += listened
            trackBuckets[event.trackId, default: TrackBucket(row: row)]
                .addPlay(listenedSeconds: listened)
            artistBuckets[artistName(for: row), default: NameBucket(name: artistName(for: row))]
                .addPlay(listenedSeconds: listened)
        }

        return (
            total,
            rankedTracks(Array(trackBuckets.values), limit: rankLimit),
            rankedNames(Array(artistBuckets.values), limit: rankLimit))
    }

    private static func periodStart(for date: Date, period: Period, calendar: Calendar) -> Date {
        switch period {
        case .day:
            return calendar.startOfDay(for: date)
        case .month:
            return calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        case .year:
            return calendar.dateInterval(of: .year, for: date)?.start ?? calendar.startOfDay(for: date)
        }
    }

    private static func shareText(
        year: Int,
        playCount: Int,
        listeningTime: TimeInterval,
        topArtist: String?,
        topTrack: String?
    ) -> String {
        var lines = [
            "Platterhead \(year)",
            "\(playCount) plays",
            durationText(listeningTime),
        ]
        if let topArtist {
            lines.append(String(localized: "Top artist: \(topArtist)", bundle: .module))
        }
        if let topTrack {
            lines.append(String(localized: "Top track: \(topTrack)", bundle: .module))
        }
        return lines.joined(separator: "\n")
    }

    /// The play row stores the seconds actually heard. Clamp it to the track
    /// duration so a corrupt/legacy value can never exceed the real length.
    private static func listenedSeconds(for event: PlayEvent, row: TrackRow) -> TimeInterval {
        let duration = max(0, row.track.durationSec ?? 0)
        let listened = event.listenedSeconds.isFinite ? max(0, event.listenedSeconds) : 0
        return duration > 0 ? min(listened, duration) : listened
    }

    private static func artistName(for row: TrackRow) -> String {
        TrackArtistDisplayPolicy.artistName(for: row)
            ?? String(localized: "Unknown Artist", bundle: .module)
    }

    private static func albumName(for row: TrackRow) -> String {
        let title = row.album?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? String(localized: "Unknown Album", bundle: .module) : title
    }

    private static func trackSortKey(_ row: TrackRow) -> String {
        [artistName(for: row), row.track.title]
            .joined(separator: "\u{0}")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// Compact listening-time label. Owner request from field testing: don't
    /// keep listing a smaller unit once a larger one is meaningful — over an
    /// hour shows whole hours only, over 96 hours shows whole days only, and
    /// over 90 days shows whole months only. A 30-day month keeps the label
    /// stable (and matches how the yearly review already talks about months).
    public static func durationText(_ duration: TimeInterval) -> String {
        let minutes = max(0, Int(duration.rounded()) / 60)
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 96 { return "\(hours)h" }
        let days = hours / 24
        if days < 90 { return "\(days)d" }
        return "\(days / 30)mo"
    }
}
