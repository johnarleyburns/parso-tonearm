import SwiftUI
import TonearmCore

/// Full Listening Stats screen. The Listen tab keeps a compact roll-up (play
/// count, time, streak and the seven-day chart); "Show more…" opens this
/// deeper read with period-scoped top songs, albums and artists.
struct ListeningStatsDetailView: View {
    let stats: ListeningStats.Summary

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    /// Every top list has its own period control and starts on This Week, so
    /// comparing an artist this month against a song this year stays possible.
    @State private var songsPeriod: ListeningPeriod = .week
    @State private var albumsPeriod: ListeningPeriod = .week
    @State private var artistsPeriod: ListeningPeriod = .week
    @State private var chartRange: ChartRange = .days

    private enum ChartRange: String, CaseIterable, Identifiable {
        case days
        case weeks
        case months

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .days: "Last 7 Days"
            case .weeks: "Last 7 Weeks"
            case .months: "Last 7 Months"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headline
                    weeklyChart
                    songsCard
                    albumsCard
                    artistsCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("Listening Stats")
            .compactNavigationTitle()
            .toolbar {
                // Dismissal belongs to the shared upper-left "<" installed by
                // `.sheetDismissChrome()` at the presentation site. A second
                // "Done" control beside it duplicated the same action.
                if stats.totalPlayCount > 0 {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: stats.yearInReview.shareText) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share")
                    }
                }
            }
        }
        .accessibilityIdentifier("listen.stats.detail")
    }

    private var headline: some View {
        HStack(spacing: 12) {
            statTile(value: "\(stats.totalPlayCount)", label: "Plays")
            statTile(
                value: ListeningStats.durationText(stats.totalListeningTime),
                label: "Time")
            statTile(value: "\(stats.currentStreakDays)d", label: "Streak")
        }
    }

    private func statTile(value: String, label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(Typography.title)
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassSurface(cornerRadius: Metrics.cornerSmall)
    }

    // MARK: - Chart

    private var weeklyChart: some View {
        let bars = chartBars
        let maxSeconds = max(bars.map(\.seconds).max() ?? 1, 1)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(chartRange.title)
                    .font(Typography.calloutStrong)
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                Picker("Chart range", selection: $chartRange) {
                    ForEach(ChartRange.allCases) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.menu)
                .font(Typography.caption)
                .tint(Palette.accent)
                .labelsHidden()
                .accessibilityLabel(Text("Chart range"))
                .accessibilityIdentifier("listen.stats.chart.range")
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: Metrics.cornerMicro, style: .continuous)
                            .fill(LinearGradient(
                                colors: [Palette.accent, Palette.accent.opacity(0.72)],
                                startPoint: .top,
                                endPoint: .bottom))
                            .frame(height: max(4, CGFloat(bar.seconds / maxSeconds) * 120))
                        Text(bar.label)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        Text(verbatim: "\(bar.label): \(ListeningStats.durationText(bar.seconds))"))
                }
            }
            .frame(height: 150, alignment: .bottom)
            .accessibilityIdentifier("listen.stats.chart")
        }
        .padding(14)
        .glassSurface(cornerRadius: Metrics.cornerSmall)
    }

    /// Bars are built once per body evaluation from the summaries already on
    /// the AppState (daily and monthly rollups) — no per-row formatter and no
    /// database work while switching ranges.
    private var chartBars: [(label: String, seconds: TimeInterval)] {
        let calendar = Calendar.current
        let now = Date()

        switch chartRange {
        case .days:
            let today = calendar.startOfDay(for: now)
            let byDay = Dictionary(uniqueKeysWithValues: stats.dailyRollups.map {
                (calendar.startOfDay(for: $0.start), $0.listeningTime)
            })
            let weekdaySymbols = calendar.veryShortWeekdaySymbols
            return (0..<7).reversed().map { offset in
                let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
                let weekday = calendar.component(.weekday, from: day)
                let label = weekdaySymbols.indices.contains(weekday - 1)
                    ? weekdaySymbols[weekday - 1] : ""
                return (label, byDay[day] ?? 0)
            }

        case .weeks:
            var byWeek: [Date: TimeInterval] = [:]
            for rollup in stats.dailyRollups {
                let start = calendar.dateInterval(of: .weekOfYear, for: rollup.start)?.start
                    ?? calendar.startOfDay(for: rollup.start)
                byWeek[start, default: 0] += rollup.listeningTime
            }
            let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
                ?? calendar.startOfDay(for: now)
            return (0..<7).reversed().map { offset in
                let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: currentWeek)
                    ?? currentWeek
                let week = calendar.component(.weekOfYear, from: start)
                return ("\(week)", byWeek[start] ?? 0)
            }

        case .months:
            let byMonth = Dictionary(uniqueKeysWithValues: stats.monthlyRollups.map {
                (calendar.dateInterval(of: .month, for: $0.start)?.start
                    ?? calendar.startOfDay(for: $0.start), $0.listeningTime)
            })
            let currentMonth = calendar.dateInterval(of: .month, for: now)?.start
                ?? calendar.startOfDay(for: now)
            let monthSymbols = calendar.shortMonthSymbols
            return (0..<7).reversed().map { offset in
                let start = calendar.date(byAdding: .month, value: -offset, to: currentMonth)
                    ?? currentMonth
                let month = calendar.component(.month, from: start)
                let label = monthSymbols.indices.contains(month - 1)
                    ? monthSymbols[month - 1] : ""
                return (label, byMonth[start] ?? 0)
            }
        }
    }

    // MARK: - Top lists

    private var songsCard: some View {
        let ranks = appState.listenTopTracks[songsPeriod] ?? []
        return termsCard(
            title: "Top Songs",
            identifier: "listen.stats.topSongs.period",
            period: $songsPeriod,
            isEmpty: ranks.isEmpty
        ) {
            ForEach(ranks) { rank in
                Button {
                    openSong(rank)
                } label: {
                    termRow(
                        title: rank.row.track.title,
                        subtitle: artistName(for: rank.row),
                        playCount: rank.playCount)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("listen.stats.topSong.\(rank.row.id)")
            }
        }
    }

    private var albumsCard: some View {
        let ranks = appState.listenTopAlbums[albumsPeriod] ?? []
        return termsCard(
            title: "Top Albums",
            identifier: "listen.stats.topAlbums.period",
            period: $albumsPeriod,
            isEmpty: ranks.isEmpty
        ) {
            ForEach(ranks) { rank in
                Button {
                    openAlbum(rank)
                } label: {
                    termRow(
                        title: rank.name,
                        subtitle: nil,
                        playCount: rank.playCount)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("listen.stats.topAlbum.\(rank.id)")
            }
        }
    }

    private var artistsCard: some View {
        let ranks = appState.listenTopArtists[artistsPeriod] ?? []
        return termsCard(
            title: "Top Artists",
            identifier: "listen.stats.topArtists.period",
            period: $artistsPeriod,
            isEmpty: ranks.isEmpty
        ) {
            ForEach(ranks) { rank in
                Button {
                    openArtist(rank)
                } label: {
                    termRow(
                        title: rank.name,
                        subtitle: nil,
                        playCount: rank.playCount)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("listen.stats.topArtist.\(rank.id)")
            }
        }
    }

    private func termsCard<Rows: View>(
        title: LocalizedStringKey,
        identifier: String,
        period: Binding<ListeningPeriod>,
        isEmpty: Bool,
        @ViewBuilder rows: () -> Rows
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeaderWithAccessory(title: title) {
                ListeningPeriodMenu(selection: period, identifier: identifier)
            }
            if isEmpty {
                Text("No plays in this period yet.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                rows()
            }
        }
        .padding(14)
        .glassSurface(cornerRadius: Metrics.cornerSmall)
    }

    private func termRow(
        title: String, subtitle: String?, playCount: Int
    ) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text("\(playCount)")
                .font(Typography.monoStrong)
                .foregroundStyle(Palette.inkTertiary)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: - Cross-tab destinations

    /// The summary sheet lives above Listen. Tapping a row switches to My
    /// Music and hands it the same one-shot intent the old Listen shelves
    /// used, then dismisses so the destination is actually visible.
    private func openSong(_ rank: ListeningStats.TrackRank) {
        appState.pendingSongFilter = rank.row.id
        appState.tab = .myMusic
        dismiss()
    }

    private func openAlbum(_ rank: ListeningStats.NameRank) {
        if let albumID = rank.artworkRow?.album?.id {
            appState.pendingAlbumFilter = albumID
        } else {
            appState.pendingMyMusicRoute = .albums
        }
        appState.tab = .myMusic
        dismiss()
    }

    private func openArtist(_ rank: ListeningStats.NameRank) {
        appState.pendingArtistFilter = rank.name
        appState.tab = .myMusic
        dismiss()
    }

    private func artistName(for row: TrackRow) -> String {
        if let artist = TrackArtistDisplayPolicy.artistName(for: row) { return artist }
        return row.asset?.kind == .remote
            ? PlaybackDisplayPolicy.providerName(for: row.source)
            : String(localized: "Unknown Artist")
    }
}
