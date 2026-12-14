import Foundation
import Testing

@testable import TonearmCore

@Suite struct ListeningStatsTests {
    @Test func testEmptyHistory() {
        let summary = ListeningStats.summarize(events: [], tracks: [], now: Date(timeIntervalSince1970: 0))

        #expect(summary.totalPlayCount == 0)
        #expect(summary.totalListeningTime == 0)
        #expect(summary.currentStreakDays == 0)
        #expect(summary.longestStreakDays == 0)
        #expect(summary.topArtists.isEmpty)
        #expect(summary.dailyRollups.isEmpty)
    }

    @Test func testSingleEventBuildsTotalsAndTopLists() {
        let row = track(id: 1, title: "Song", artist: "Artist", album: "Album", duration: 180)
        let date = Date(timeIntervalSince1970: 10_000)
        let summary = ListeningStats.summarize(
            events: [event(trackId: 1, at: date, listenedSeconds: 180)],
            tracks: [row],
            now: date)

        #expect(summary.totalPlayCount == 1)
        #expect(summary.totalListeningTime == 180)
        #expect(summary.topTracks.map { $0.row.track.title } == ["Song"])
        #expect(summary.topArtists.map(\.name) == ["Artist"])
        #expect(summary.topAlbums.map(\.name) == ["Album"])
        #expect(summary.topArtists.first?.artworkRow?.id == 1)
        #expect(summary.topAlbums.first?.artworkRow?.id == 1)
    }

    /// Real report: home-page artist shelves echoed an imported file's
    /// filename because the album artist was a duplicate fallback. A real
    /// per-track artist must win over a placeholder/duplicated album artist.
    @Test func testTopArtistsIgnoreADuplicatedAlbumArtistFallback() {
        let row = track(id: 1, title: "Calming Nature 4k", artist: "Calming Nature 4k",
                        trackArtist: "Real Artist", album: "Album", duration: 180)
        let date = Date(timeIntervalSince1970: 10_000)
        let summary = ListeningStats.summarize(
            events: [event(trackId: 1, at: date)],
            tracks: [row],
            now: date)

        #expect(summary.topArtists.map(\.name) == ["Real Artist"])
    }

    /// A shared import album's album artist can name a different track. The
    /// home shelves must show this track's own (possibly edited) artist.
    @Test func testTopArtistsDoNotBorrowAnotherTracksAlbumArtist() {
        let row = track(id: 1, title: "Track B", artist: "Track A Filename",
                        trackArtist: "Real Artist B", album: "Album", duration: 180)
        let date = Date(timeIntervalSince1970: 10_000)
        let summary = ListeningStats.summarize(
            events: [event(trackId: 1, at: date)],
            tracks: [row],
            now: date)

        #expect(summary.topArtists.map(\.name) == ["Real Artist B"])
    }

    @Test func testDeterministicTieBreaking() {
        let beta = track(id: 2, title: "Beta", artist: "Same", album: "Album", duration: 100)
        let alpha = track(id: 1, title: "Alpha", artist: "Same", album: "Album", duration: 100)
        let summary = ListeningStats.summarize(
            events: [
                event(trackId: 2, at: Date(timeIntervalSince1970: 1)),
                event(trackId: 1, at: Date(timeIntervalSince1970: 2)),
            ],
            tracks: [beta, alpha],
            now: Date(timeIntervalSince1970: 2))

        #expect(summary.topTracks.map { $0.row.track.title } == ["Alpha", "Beta"])
    }

    /// Real report: "This week: 11 plays, 4 h, led by TheFrenZ. Top song:
    /// Dance all night." A four-hour track that was auto-advanced and skipped
    /// used to count as a full play and win the top-song tie-break purely on
    /// its duration. Only credited listening time may influence the ranking.
    @Test func testBriefListenToALongTrackDoesNotDominateStats() {
        let longMix = track(id: 1, title: "Dance all night", artist: "TheFrenZ",
                            duration: 4 * 3_600)
        let shortSong = track(id: 2, title: "Real Song", artist: "Artist",
                              duration: 180)
        let day = Date(timeIntervalSince1970: 30_000)
        let summary = ListeningStats.summarize(
            events: [
                event(trackId: 1, at: day, listenedSeconds: 20),
                event(trackId: 2, at: day, listenedSeconds: 180),
            ],
            tracks: [longMix, shortSong],
            now: day)

        #expect(summary.totalPlayCount == 2)
        #expect(summary.totalListeningTime == 200)
        #expect(summary.topTracks.first?.row.track.title == "Real Song")
        #expect(summary.topTracks.map { $0.row.track.title } == ["Real Song", "Dance all night"])
        #expect(summary.topTracks.first?.listeningTime == 180)
    }

    @Test func testDSTBoundaryKeepsConsecutiveDayStreaks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let dates = [
            date(calendar, year: 2026, month: 3, day: 7, hour: 23),
            date(calendar, year: 2026, month: 3, day: 8, hour: 3),
            date(calendar, year: 2026, month: 3, day: 9, hour: 1),
        ]
        let row = track(id: 1, duration: 60)

        let summary = ListeningStats.summarize(
            events: dates.map { event(trackId: 1, at: $0) },
            tracks: [row],
            calendar: calendar,
            now: dates[2])

        #expect(summary.currentStreakDays == 3)
        #expect(summary.longestStreakDays == 3)
        #expect(summary.dailyRollups.map(\.playCount) == [1, 1, 1])
    }

    @Test func testYearBoundarySeparatesYearlyRollupsAndReview() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let row = track(id: 1, title: "Year Song", artist: "Artist", duration: 120)
        let dec31 = date(calendar, year: 2025, month: 12, day: 31, hour: 23)
        let jan1 = date(calendar, year: 2026, month: 1, day: 1, hour: 1)

        let summary = ListeningStats.summarize(
            events: [event(trackId: 1, at: dec31), event(trackId: 1, at: jan1)],
            tracks: [row],
            calendar: calendar,
            now: jan1)

        #expect(summary.yearlyRollups.map(\.playCount) == [1, 1])
        #expect(summary.yearInReview.year == 2026)
        #expect(summary.yearInReview.playCount == 1)
        #expect(summary.yearInReview.shareText.contains("Year Song"))
    }

    @Test func testDeletedTracksStillCountInHistoryButNotTopListsOrDuration() {
        let row = track(id: 1, title: "Existing", artist: "Artist", duration: 90)
        let day = Date(timeIntervalSince1970: 20_000)
        let summary = ListeningStats.summarize(
            events: [
                event(trackId: 1, at: day, listenedSeconds: 90),
                event(trackId: 999, at: day.addingTimeInterval(60), listenedSeconds: 60),
            ],
            tracks: [row],
            now: day)

        #expect(summary.totalPlayCount == 2)
        #expect(summary.totalListeningTime == 90)
        #expect(summary.topTracks.map { $0.row.id } == [1])
        #expect(summary.dailyRollups.map(\.playCount) == [2])
        #expect(summary.dailyRollups.map(\.listeningTime) == [90])
    }

    /// Owner request: once listening time reaches an hour, the compact stat
    /// shows whole hours only (no minutes); once it reaches 96 hours it shows
    /// whole days only; once it reaches 90 days it shows whole months only.
    @Test func testDurationTextDropsSmallerUnitsAsTimeGrows() {
        #expect(ListeningStats.durationText(59 * 60 + 59) == "59m")
        #expect(ListeningStats.durationText(60 * 60) == "1h")
        #expect(ListeningStats.durationText(2 * 3_600 + 45 * 60) == "2h")
        #expect(ListeningStats.durationText(95 * 3_600 + 59 * 60) == "95h")
        #expect(ListeningStats.durationText(96 * 3_600) == "4d")
        #expect(ListeningStats.durationText(10 * 24 * 3_600 + 23 * 3_600) == "10d")
        #expect(ListeningStats.durationText(89 * 24 * 3_600) == "89d")
        #expect(ListeningStats.durationText(90 * 24 * 3_600) == "3mo")
        #expect(ListeningStats.durationText(365 * 24 * 3_600) == "12mo")
    }

    @Test func testLastSevenDaysUsesOnlyTheRollingWindow() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let recent = track(id: 1, title: "Recent", artist: "Artist A", duration: 120)
        let old = track(id: 2, title: "Old", artist: "Artist B", duration: 600)
        let snapshot = ListeningStats.lastSevenDays(
            events: [
                event(trackId: 1, at: now.addingTimeInterval(-60), listenedSeconds: 120),
                event(trackId: 1, at: now.addingTimeInterval(-2 * 86_400), listenedSeconds: 120),
                event(trackId: 2, at: now.addingTimeInterval(-8 * 86_400), listenedSeconds: 600),
            ],
            tracks: [recent, old],
            calendar: Calendar(identifier: .gregorian),
            now: now)

        #expect(snapshot.playCount == 2)
        #expect(snapshot.listeningTime == 240)
        #expect(snapshot.activeDays == 2)
        #expect(snapshot.topTracks.map(\.row.track.title) == ["Recent"])
        #expect(snapshot.topArtists.map(\.name) == ["Artist A"])
    }

    // MARK: - Listen's period top 10

    @Test func testListeningPeriodStartsAtTheCalendarBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2  // Monday
        let now = date(calendar, year: 2026, month: 12, day: 9, hour: 12)

        #expect(ListeningPeriod.week.start(calendar: calendar, now: now)
                == date(calendar, year: 2026, month: 12, day: 7, hour: 0))
        #expect(ListeningPeriod.month.start(calendar: calendar, now: now)
                == date(calendar, year: 2026, month: 12, day: 1, hour: 0))
        #expect(ListeningPeriod.year.start(calendar: calendar, now: now)
                == date(calendar, year: 2026, month: 1, day: 1, hour: 0))
        #expect(ListeningPeriod.allTime.start(calendar: calendar, now: now) == nil)
    }

    @Test func testTopArtistsAndAlbumsFilterToTheSelectedPeriod() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        let now = date(calendar, year: 2026, month: 12, day: 9, hour: 12)
        let rows = [
            track(id: 1, title: "This Week", artist: "Artist A", album: "Album A", duration: 180),
            track(id: 2, title: "Older", artist: "Artist B", album: "Album B", duration: 180),
        ]
        let events = [
            event(trackId: 1, at: date(calendar, year: 2026, month: 12, day: 8, hour: 9)),
            event(trackId: 1, at: date(calendar, year: 2026, month: 12, day: 8, hour: 10)),
            event(trackId: 2, at: date(calendar, year: 2026, month: 11, day: 10, hour: 9)),
        ]

        let week = ListeningPeriod.week.start(calendar: calendar, now: now)
        #expect(ListeningStats.topArtists(events: events, tracks: rows, since: week, limit: 10)
            .map(\.name) == ["Artist A"])
        #expect(ListeningStats.topAlbums(events: events, tracks: rows, since: week, limit: 10)
            .map(\.name) == ["Album A"])
        #expect(ListeningStats.topArtists(events: events, tracks: rows, since: nil, limit: 10)
            .map(\.name) == ["Artist A", "Artist B"])
        #expect(ListeningStats.topAlbums(events: events, tracks: rows, since: nil, limit: 10)
            .map(\.name) == ["Album A", "Album B"])
    }

    @Test func testTopTracksFiltersToTheSelectedPeriodAndRanksByListenCount() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        let now = date(calendar, year: 2026, month: 12, day: 9, hour: 12)
        let rows = [
            track(id: 1, title: "This Week", duration: 180),
            track(id: 2, title: "This Month", duration: 180),
            track(id: 3, title: "This Year", duration: 180),
            track(id: 4, title: "Last Year", duration: 180),
        ]
        let events = [
            event(trackId: 1, at: date(calendar, year: 2026, month: 12, day: 8, hour: 9)),
            event(trackId: 1, at: date(calendar, year: 2026, month: 12, day: 8, hour: 10)),
            event(trackId: 2, at: date(calendar, year: 2026, month: 12, day: 2, hour: 9),
                  listenedSeconds: 180),
            event(trackId: 3, at: date(calendar, year: 2026, month: 11, day: 10, hour: 9),
                  listenedSeconds: 170),
            event(trackId: 4, at: date(calendar, year: 2025, month: 12, day: 10, hour: 9),
                  listenedSeconds: 160),
        ]

        func titles(_ period: ListeningPeriod) -> [String] {
            ListeningStats.topTracks(
                events: events, tracks: rows,
                since: period.start(calendar: calendar, now: now),
                limit: 10
            ).map { $0.row.track.title }
        }

        #expect(titles(.week) == ["This Week"])
        #expect(titles(.month) == ["This Week", "This Month"])
        #expect(titles(.year) == ["This Week", "This Month", "This Year"])
        #expect(titles(.allTime) == ["This Week", "This Month", "This Year", "Last Year"])
        #expect(ListeningStats.topTracks(
            events: events, tracks: rows,
            since: ListeningPeriod.month.start(calendar: calendar, now: now),
            limit: 1
        ).map { $0.row.track.title } == ["This Week"])
    }

    private func track(
        id: Int64,
        title: String = "Track",
        artist: String = "Artist",
        trackArtist: String? = nil,
        album: String = "Album",
        duration: TimeInterval
    ) -> TrackRow {
        let artistRow = trackArtist.map { Artist(id: 1, name: $0, sortName: $0) }
        return TrackRow(
            track: Track(id: id, albumId: id, sourceId: 1, title: title,
                         trackNo: nil, discNo: nil, durationSec: duration,
                         codec: nil, sampleRate: nil, bitDepthOrBitrate: nil,
                         sortKey: title, genre: nil, composer: nil, artistId: nil),
            album: Album(id: id, sourceId: 1, title: album, artist: artist,
                         artistId: nil, albumArtist: artist, genre: nil,
                         year: nil, artworkId: nil),
            source: nil,
            asset: nil,
            artist: artistRow)
    }

    private func event(
        trackId: Int64,
        at date: Date,
        listenedSeconds: TimeInterval = 0
    ) -> PlayEvent {
        PlayEvent(
            id: nil,
            trackId: trackId,
            playedAt: date,
            listenedSeconds: listenedSeconds,
            syncID: nil)
    }

    private func date(
        _ calendar: Calendar,
        year: Int,
        month: Int,
        day: Int,
        hour: Int
    ) -> Date {
        calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour))!
    }
}
