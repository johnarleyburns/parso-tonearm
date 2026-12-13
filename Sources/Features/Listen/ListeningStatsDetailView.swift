import SwiftUI
import TonearmCore

/// Full Listening Stats screen. The Listen tab keeps a compact roll-up (play
/// count, time, streak and the seven-day chart); "Show more…" opens this
/// deeper read with the top song, album and artist.
struct ListeningStatsDetailView: View {
    let stats: ListeningStats.Summary

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headline
                    weeklyChart
                    if !stats.topTracks.isEmpty {
                        termsCard(title: "Top Songs", terms: stats.topTracks.map {
                            ($0.row.track.title, $0.playCount)
                        })
                    }
                    if !stats.topAlbums.isEmpty {
                        termsCard(title: "Top Albums", terms: stats.topAlbums.map {
                            ($0.name, $0.playCount)
                        })
                    }
                    if !stats.topArtists.isEmpty {
                        termsCard(title: "Top Artists", terms: stats.topArtists.map {
                            ($0.name, $0.playCount)
                        })
                    }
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

    private var weeklyChart: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let byDay = Dictionary(uniqueKeysWithValues: stats.dailyRollups.map {
            (calendar.startOfDay(for: $0.start), $0.listeningTime)
        })
        let weekdaySymbols = calendar.veryShortWeekdaySymbols
        let bars: [(label: String, seconds: TimeInterval)] = (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let weekday = calendar.component(.weekday, from: day)
            let label = weekdaySymbols.indices.contains(weekday - 1)
                ? weekdaySymbols[weekday - 1] : ""
            return (label, byDay[day] ?? 0)
        }
        let maxSeconds = max(bars.map(\.seconds).max() ?? 1, 1)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Last 7 days")
                .font(Typography.calloutStrong)
                .foregroundStyle(Palette.ink)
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
                }
            }
            .frame(height: 150, alignment: .bottom)
        }
        .padding(14)
        .glassSurface(cornerRadius: Metrics.cornerSmall)
    }

    private func termsCard(
        title: LocalizedStringKey, terms: [(String, Int)]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.calloutStrong)
                .foregroundStyle(Palette.ink)
            ForEach(Array(terms.enumerated()), id: \.offset) { _, term in
                HStack {
                    Text(term.0)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(term.1)")
                        .font(Typography.monoStrong)
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
        }
        .padding(14)
        .glassSurface(cornerRadius: Metrics.cornerSmall)
    }
}
