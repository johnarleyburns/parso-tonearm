import SwiftUI
import TonearmCore

struct ListenView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var player: AudioPlayer
    @ObservedObject private var support = SupportDevelopmentStore.shared
    /// Settings › Support can hide the purely cosmetic badge without giving
    /// up supporter status. On by default, as it was before the knob existed.
    @AppStorage("showSupporterHeartOnListen") private var showSupporterHeartOnListen = true

    /// Backs the shared `trackDetailSheet` (plan §3.6) — every track tap on
    /// this screen sets this instead of calling `player.play(...)` directly.
    @State private var selectedTrackForDetail: TrackRow?
    @State private var showSettings = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let presentation = player.continueListeningPresentation {
                    ContinueListeningCard(presentation: presentation) {
                        player.resumePlayback()
                        appState.showNowPlaying = true
                    }
                    .padding(.bottom, 20)
                }
                shelves
                statsCard(appState.listeningStats)
                    .redacted(reason: appState.didLoadLibraryOnce ? [] : .placeholder)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 160)
        }
        .navigationTitle("Listen")
        .largeNavigationTitle()
        .toolbar {
            if support.isSupporter && showSupporterHeartOnListen {
                ToolbarItem(placement: .topBarLeading) {
                    supporterBadge
                }
            }
            ToolbarItem(placement: .primaryAction) {
                settingsButton
            }
        }
        .foregroundStyle(Palette.ink)
        .task {
            guard appState.didLoadLibraryOnce else { return }
            await appState.reload()
        }
        .trackDetailSheet(for: $selectedTrackForDetail)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    /// Shown only when `SupportDevelopmentStore.isSupporter` is true — the
    /// one, purely cosmetic acknowledgement of the optional "Contribute to
    /// Development" purchase (business decision: nothing in Tonearm is
    /// gated, so this badge unlocks nothing either). Owner request: keep it
    /// standalone on the far left, separate from Settings on the top right.
    /// Native iOS 26+ toolbar glass renders it, so no manual glass modifier.
    private var supporterBadge: some View {
        // An HStack, not `Label`: a `Label` placed in a navigation-bar
        // toolbar collapses to its icon, so the heart rendered but the word
        // "Supporter" never did. Voxglass spells the badge out the same way.
        HStack(spacing: 4) {
            Image(systemName: "heart.fill")
            Text("Supporter")
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.accent)
        // The native toolbar glass hugs its content; without breathing room
        // it clips the right edge of the word "Supporter".
        .padding(.horizontal, 8)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("listen.supporterBadge")
    }

    private var settingsButton: some View {
        Button { showSettings = true } label: {
            Image(systemName: "gearshape.fill")
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("listen.settings")
    }


    // MARK: - Most-played shelves

    @ViewBuilder
    private var shelves: some View {
        let stats = appState.listeningStats
        let songs = Array(stats.topTracks.prefix(20))
        let artists = Array(stats.topArtists.prefix(20))
        let albums = Array(stats.topAlbums.prefix(20))

        if !songs.isEmpty {
            ListenShelfSection(
                title: "Songs", rowCount: 4,
                items: songs.map(songShelfItem),
                identifier: "listen.shelf.songs",
                onMore: { appState.openMyMusic(.songs) })
        }
        if !artists.isEmpty {
            ListenShelfSection(
                title: "Artists", rowCount: 3,
                items: artists.compactMap(artistShelfItem),
                identifier: "listen.shelf.artists",
                onMore: { appState.openMyMusic(.artists) })
        }
        if !albums.isEmpty {
            ListenShelfSection(
                title: "Albums", rowCount: 2,
                items: albums.compactMap(albumShelfItem),
                identifier: "listen.shelf.albums",
                onMore: { appState.openMyMusic(.albums) })
        }
    }

    private func songShelfItem(_ rank: ListeningStats.TrackRank) -> ListenShelfItem {
        ListenShelfItem(
            id: "song:\(rank.row.id)",
            artworkRow: rank.row,
            title: rank.row.track.title,
            subtitle: "\(artistName(for: rank.row)) · \(String(localized: "Plays")) \(rank.playCount)",
            action: { selectedTrackForDetail = rank.row })
    }

    private func artistShelfItem(_ rank: ListeningStats.NameRank) -> ListenShelfItem? {
        guard let row = rank.artworkRow else { return nil }
        return ListenShelfItem(
            id: "artist:\(rank.name)",
            artworkRow: row,
            title: rank.name,
            subtitle: "\(String(localized: "Plays")) \(rank.playCount)",
            action: {
                appState.pendingArtistFilter = rank.name
                appState.tab = .myMusic
            })
    }

    private func albumShelfItem(_ rank: ListeningStats.NameRank) -> ListenShelfItem? {
        guard let row = rank.artworkRow else { return nil }
        return ListenShelfItem(
            id: "album:\(rank.name)",
            artworkRow: row,
            title: rank.name,
            subtitle: "\(artistName(for: row)) · \(String(localized: "Plays")) \(rank.playCount)",
            action: {
                appState.pendingMyMusicRoute = .albums
                if let albumID = row.album?.id {
                    appState.pendingAlbumFilter = albumID
                }
                appState.tab = .myMusic
            })
    }

    private func artistName(for row: TrackRow) -> String {
        if let artist = TrackArtistDisplayPolicy.artistName(for: row) { return artist }
        return row.asset?.kind == .remote
            ? PlaybackDisplayPolicy.providerName(for: row.source)
            : String(localized: "Unknown Artist")
    }

    // MARK: - Listening Stats

    private func statsCard(_ stats: ListeningStats.Summary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Listening Stats")
                Spacer()
                if stats.totalPlayCount > 0 {
                    ShareLink(item: stats.yearInReview.shareText) {
                        Image(systemName: "square.and.arrow.up")
                            .font(Typography.callout)
                            .foregroundStyle(Palette.accent)
                    }
                    .accessibilityLabel("Share")
                }
            }

            HStack(spacing: 10) {
                statTile(title: "Plays", value: "\(stats.totalPlayCount)")
                statTile(title: "Time", value: ListeningStats.durationText(stats.totalListeningTime))
                statTile(title: "Streak", value: "\(stats.currentStreakDays)d")
            }

            if stats.totalPlayCount > 0 {
                weeklyChart(stats.dailyRollups)
            }

        }
        .padding(.bottom, 22)
    }

    private func statTile(title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(Typography.headline)
            Text(title)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .glassSurface(cornerRadius: 8)
    }

    /// A 7-day listening-time bar chart, in the style of the parso-voxglass sibling app's
    /// "Listening Stats" weekly chart — plain SwiftUI shapes (no Charts-framework dependency),
    /// scaled to the tallest day, brass gradient bars, day-letter labels underneath. Uses
    /// `stats.dailyRollups` (already computed by `ListeningStats.summarize`) — no new data model.
    private func weeklyChart(_ dailyRollups: [ListeningStats.PeriodRollup]) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let byDay = Dictionary(uniqueKeysWithValues: dailyRollups.map {
            (calendar.startOfDay(for: $0.start), $0.listeningTime)
        })
        let formatter: DateFormatter = {
            let f = DateFormatter()
            f.dateFormat = "EEEEE"
            return f
        }()
        let bars: [(label: String, seconds: TimeInterval)] = (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            return (formatter.string(from: day), byDay[day] ?? 0)
        }
        let maxSeconds = max(bars.map(\.seconds).max() ?? 1, 1)

        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Palette.accent, Palette.accent.opacity(0.7)],
                            startPoint: .top, endPoint: .bottom))
                        .frame(height: max(3, CGFloat(bar.seconds / maxSeconds) * 44))
                        .accessibilityHidden(true)
                    Text(bar.label)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(bar.label): \(ListeningStats.durationText(bar.seconds))")
            }
        }
        .frame(height: 58, alignment: .bottom)
        .padding(12)
        .glassSurface(cornerRadius: 8)
    }
}
