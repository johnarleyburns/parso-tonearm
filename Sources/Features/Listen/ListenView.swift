import SwiftUI
import TonearmCore

struct ListenView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var support = SupportDevelopmentStore.shared
    /// Settings › Support can hide the purely cosmetic badge without giving
    /// up supporter status. On by default, as it was before the knob existed.
    @AppStorage("showSupporterHeartOnListen") private var showSupporterHeartOnListen = true

    /// Backs the shared `trackDetailSheet` (plan §3.6) — every track tap on
    /// this screen sets this instead of calling `AudioPlayer.shared.play(...)`
    /// directly.
    @State private var selectedTrackForDetail: TrackRow?
    @State private var selectedRemoteDetail: TrackDetail?
    @State private var showSettings = false
    @State private var yourListeningText: String?
    @State private var lastYourListeningSignature: String?
    @State private var showFullYourListening = false
    @State private var showListeningStats = false
    /// Four caption-sized rows. Reserving a minimum before generation means
    /// the section does not collapse, while a minimum (rather than a fixed
    /// height) still lets larger Dynamic Type grow it without clipping.
    @ScaledMetric(relativeTo: .caption) private var yourListeningTextMinHeight: CGFloat = 64
    /// Owner request: the Listen page's Most Listened list is period-scoped,
    /// defaulting to this month, and the picker sits on the section header's
    /// trailing edge.
    @AppStorage("listen.topSongs.period.v1") private var listenPeriod: ListeningPeriod = .month
    @State private var recommendationRows: [TrackRow] = []
    @State private var recommendationChart: [RemoteNode] = []
    @State private var recommendationState: RecommendationLoadState = .idle
    @State private var recommendationSource: RecommendationSource = .library
    @State private var recommendationChartIsStale = false

    private enum RecommendationLoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private enum RecommendationSource: Equatable {
        /// Musically matched to the visible top-10 songs.
        case library
        /// No history (or no analysed match): the current Creative Commons top 10.
        case chart
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ContinueListeningSlot()
                yourListening
                mostListened
                recommendedForYou
                statsCard(appState.listeningStats)
                    .redacted(reason: appState.didLoadLibraryOnce ? [] : .placeholder)
            }
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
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
            ToolbarItemGroup(placement: .primaryAction) {
                librariesButton
                settingsButton
            }
        }
        .foregroundStyle(Palette.ink)
        .task {
            // Play credits grow while a track plays; refresh the summary from
            // play_history when Listen is opened instead of showing a stale
            // "0m" until the next full library reload.
            await appState.refreshListeningStats()
            await refreshYourListening()
        }
        .onChange(of: appState.weeklyListening) { _, _ in
            Task { await refreshYourListening() }
        }
        .onChange(of: appState.tab) { _, tab in
            guard tab == .listen else { return }
            Task {
                await appState.refreshListeningStats()
                await refreshYourListening()
            }
        }
        .onChange(of: appState.allTracks.count) { _, _ in
            Task { await refreshYourListening() }
        }
        #if DEBUG
        .task {
            if ScreenshotAutomation.settingsRequested {
                showSettings = true
            }
        }
        #endif
        .trackDetailSheet(for: $selectedTrackForDetail)
        .trackDetailSheet(for: $selectedRemoteDetail)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showListeningStats) {
            ListeningStatsDetailView(stats: appState.listeningStats).sheetDismissChrome()
        }
    }

    /// Owner request: this belongs in the top-left toolbar, not in the
    /// scrolling Listen content. Native toolbar glass draws the capsule.
    private var supporterBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "heart.fill")
            Text("Supporter")
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.accent)
        .padding(.horizontal, 10)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("listen.supporterBadge")
    }

    private var librariesButton: some View {
        NavigationLink {
            SourcesView(ownsNavigationStack: false, showsBackButton: true)
        } label: {
            Image(systemName: "externaldrive.connected.to.line.below")
        }
        .accessibilityLabel("Libraries")
        .accessibilityIdentifier("listen.libraries")
    }

    private var settingsButton: some View {
        Button { showSettings = true } label: {
            Image(systemName: "gearshape.fill")
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("listen.settings")
    }

    // MARK: - Your Listening

    /// Two-line summary of the past seven days. The first value is the
    /// deterministic fallback, replaced by Apple's on-device Foundation Model
    /// when it is available; unavailable devices keep the fallback.
    private var yourListening: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Your Listening")
            Group {
                if let yourListeningText {
                    Button { showFullYourListening = true } label: {
                        TypewriterText(text: yourListeningText)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("listen.yourListening")
                    .accessibilityHint(Text("Shows the full summary"))
                } else {
                    Text("Listening to your week…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                        .accessibilityIdentifier("listen.yourListening.loading")
                }
            }
            .frame(minHeight: yourListeningTextMinHeight, alignment: .topLeading)
        }
        .padding(.bottom, 22)
        .sheet(isPresented: $showFullYourListening) {
            YourListeningFullTextSheet(text: yourListeningText ?? "")
                .sheetDismissChrome()
                .presentationDetents([.medium, .large])
        }
    }

    private var yourListeningContext: YourListeningContext {
        let weekly = appState.weeklyListening
        let artists = weekly.topArtists.filter { !appState.ambientArtistNames.contains($0.name) }
        let tracks = weekly.topTracks.filter { !AmbientLibraryPolicy.isAmbient($0.row) }
        return YourListeningContext(
            playCount: weekly.playCount,
            listeningTime: weekly.listeningTime,
            activeDays: weekly.activeDays,
            topArtists: artists.map(\.name),
            topTracks: tracks.map { $0.row.track.title },
            hasLibrary: appState.hasVisibleLibraryTracks,
            topArtistPlayCount: artists.first?.playCount ?? 0,
            topTrackPlayCount: tracks.first?.playCount ?? 0,
            currentStreakDays: appState.listeningStats.currentStreakDays,
            languageName: Locale.current.localizedString(
                forIdentifier: Bundle.main.preferredLocalizations.first
                    ?? Locale.current.identifier) ?? "English")
    }

    private func refreshYourListening() async {
        guard appState.didLoadLibraryOnce else { return }
        let context = yourListeningContext
        let signature = [
            "\(context.playCount)",
            "\(Int(context.listeningTime.rounded()))",
            "\(context.activeDays)",
            context.topArtists.joined(separator: "|"),
            context.topTracks.joined(separator: "|"),
            "\(context.hasLibrary)",
            "\(context.currentStreakDays)",
            context.languageName,
        ].joined(separator: "::")
        guard signature != lastYourListeningSignature || yourListeningText == nil else { return }

        // Claim the signature before awaiting so overlapping triggers (initial
        // task plus reload/onChange) can't generate concurrently and swap the
        // text twice. Generate the final copy before revealing it: assigning
        // the fallback first and then replacing it made the section visibly
        // reload itself and restarted the typewriter.
        lastYourListeningSignature = signature
        let generated = await YourListeningGenerator.summary(for: context)
        guard !Task.isCancelled else {
            if lastYourListeningSignature == signature { lastYourListeningSignature = nil }
            return
        }
        yourListeningText = generated
    }


    // MARK: - Most Listened to Songs

    private var rankingsReady: Bool {
        appState.didLoadLibraryOnce
            && (!appState.listenTopTracks.isEmpty || appState.allTracks.isEmpty)
    }

    private var topTracksForPeriod: [ListeningStats.TrackRank] {
        appState.listenTopTracks[listenPeriod] ?? []
    }

    private func periodTitle(_ period: ListeningPeriod) -> LocalizedStringKey {
        switch period {
        case .week: return "This Week"
        case .month: return "This Month"
        case .year: return "This Year"
        case .allTime: return "All Time"
        }
    }

    /// Owner request: one period-scoped top-10 list instead of the three
    /// artists/albums/songs shelves, with a compact period picker on the
    /// right. The picker defaults to This Month.
    private var mostListened: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                SectionHeader(title: "Most Listened to Songs")
                Picker("Period", selection: $listenPeriod) {
                    ForEach(ListeningPeriod.allCases) { period in
                        Text(periodTitle(period)).tag(period)
                    }
                }
                .pickerStyle(.menu)
                .font(Typography.caption)
                .tint(Palette.accent)
                .labelsHidden()
                .accessibilityLabel(Text("Period"))
                .accessibilityIdentifier("listen.topSongs.period")
            }

            if topTracksForPeriod.isEmpty {
                Group {
                    if rankingsReady {
                        Text("No plays in this period yet.")
                    } else {
                        Text("Loading your music…")
                    }
                }
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(topTracksForPeriod) { rank in
                        ListenShelfCell(item: songShelfItem(rank))
                            .accessibilityIdentifier("listen.topSongs.item.\(rank.row.id)")
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
        }
        .padding(.bottom, 22)
        .accessibilityIdentifier("listen.topSongs")
    }

    private func songShelfItem(_ rank: ListeningStats.TrackRank) -> ListenShelfItem {
        ListenShelfItem(
            id: "song:\(rank.row.id)",
            artworkRow: rank.row,
            title: rank.row.track.title,
            subtitle: "\(artistName(for: rank.row)) · \(String(localized: "Plays")) \(rank.playCount)",
            action: { selectedTrackForDetail = rank.row })
    }

    private func artistName(for row: TrackRow) -> String {
        if let artist = TrackArtistDisplayPolicy.artistName(for: row) { return artist }
        return row.asset?.kind == .remote
            ? PlaybackDisplayPolicy.providerName(for: row.source)
            : String(localized: "Unknown Artist")
    }

    // MARK: - Recommended for you

    /// Reloads whenever the visible top-10 list, the period, or the library
    /// changes. The top-10 ids are part of the key, so switching the picker
    /// can never leave a former top song inside the recommendations.
    private var recommendationToken: String {
        let ids = topTracksForPeriod.map { String($0.row.id) }.joined(separator: ",")
        return "\(listenPeriod.rawValue)|\(rankingsReady)|\(ids)|\(appState.libraryRevision)"
    }

    private var recommendationCaption: LocalizedStringKey {
        switch recommendationState {
        case .loaded:
            return recommendationSource == .library
                ? "Based on the songs you listen to most."
                : "The current Creative Commons top 10."
        default:
            return topTracksForPeriod.isEmpty
                ? "The current Creative Commons top 10."
                : "Based on the songs you listen to most."
        }
    }

    private var recommendedForYou: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Recommended for you")
            Text(recommendationCaption)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .padding(.horizontal, 2)
                .padding(.bottom, 2)
            if recommendationChartIsStale, recommendationSource == .chart {
                Text("Showing the last saved chart.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 2)
            }

            switch recommendationState {
            case .idle, .loading:
                HStack(spacing: 10) {
                    ProgressView().tint(Palette.accent)
                    Text("Loading recommendations…")
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkTertiary)
                }
                .padding(.vertical, 12)
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                    Button("Retry") {
                        Task { await retryRecommendations() }
                    }
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
                }
                .padding(.vertical, 12)
            case .loaded:
                if recommendationSource == .library {
                    if recommendationRows.isEmpty {
                        emptyRecommendations
                    } else {
                        VStack(spacing: 0) {
                            ForEach(recommendationRows) { row in
                                ListenShelfCell(item: recommendationShelfItem(row))
                                    .accessibilityIdentifier("listen.recommended.item.\(row.id)")
                                Divider().overlay(Palette.hairline)
                            }
                        }
                    }
                } else if recommendationChart.isEmpty {
                    emptyRecommendations
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(recommendationChart.enumerated()), id: \.element.id) { index, node in
                            TopTrackRow(node: node, index: index) {
                                openRecommendationChartTrack(at: index)
                            }
                            Divider().overlay(Palette.hairline)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 22)
        .task(id: recommendationToken) {
            await refreshRecommendations()
        }
        .accessibilityIdentifier("listen.recommended")
    }

    private var emptyRecommendations: some View {
        Text("No recommendations right now.")
            .font(Typography.callout)
            .foregroundStyle(Palette.inkTertiary)
            .padding(.vertical, 12)
    }

    private func recommendationShelfItem(_ row: TrackRow) -> ListenShelfItem {
        ListenShelfItem(
            id: "recommendation:\(row.id)",
            artworkRow: row,
            title: row.track.title,
            subtitle: artistName(for: row),
            action: { selectedTrackForDetail = row })
    }

    private func refreshRecommendations() async {
        guard rankingsReady else { return }
        let top = topTracksForPeriod
        if top.isEmpty {
            await loadRecommendationChart()
            return
        }

        recommendationSource = .library
        recommendationState = .loading
        recommendationRows = []
        recommendationChart = []
        recommendationChartIsStale = false
        let rows = await appState.listenRecommendations(
            anchors: top.map(\.row.id),
            excluding: Set(top.map(\.row.id)),
            limit: 10)
        guard !Task.isCancelled else { return }
        if rows.isEmpty {
            // No analysed match (or the matching rows were all filtered):
            // fall back to the current Creative Commons chart rather than a
            // silent empty section, excluding any chart track already visible
            // in the top-10 list.
            await loadRecommendationChart(
                excludingRemoteNodeIDs: Set(top.compactMap { $0.row.asset?.remoteNodeID }))
            return
        }
        recommendationRows = rows
        recommendationState = .loaded
    }

    private func retryRecommendations() async {
        if recommendationSource == .chart {
            await loadRecommendationChart(
                excludingRemoteNodeIDs: Set(
                    topTracksForPeriod.compactMap { $0.row.asset?.remoteNodeID }),
                forceRefresh: true)
        } else {
            await refreshRecommendations()
        }
    }

    private func loadRecommendationChart(
        excludingRemoteNodeIDs: Set<String> = [],
        forceRefresh: Bool = false
    ) async {
        recommendationSource = .chart
        recommendationState = .loading
        recommendationRows = []
        recommendationChart = []
        do {
            let snapshot = try await JamendoTopTracksStore.shared.snapshot(
                forceRefresh: forceRefresh)
            guard !Task.isCancelled else { return }
            let nodes = JamendoGenreProvider.nodes(from: snapshot.tracks)
                .filter { !excludingRemoteNodeIDs.contains($0.id) }
            recommendationChart = Array(nodes.prefix(10))
            recommendationChartIsStale = snapshot.isStale
            recommendationState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            recommendationState = .failed(
                (error as? LocalizedError)?.errorDescription
                    ?? String(localized: "Couldn't load recommendations."))
        }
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
            SectionHeader(title: "Listening Stats")
                .overlay(alignment: .trailing) {
                    if stats.totalPlayCount > 0 {
                        Button("Show more…") { showListeningStats = true }
                            .font(Typography.callout)
                            .foregroundStyle(Palette.accent)
                            .accessibilityIdentifier("listen.stats.more")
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
        .glassSurface(cornerRadius: Metrics.cornerS)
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
        let weekdaySymbols = calendar.veryShortWeekdaySymbols
        let bars: [(label: String, seconds: TimeInterval)] = (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let weekday = calendar.component(.weekday, from: day)
            let label = weekdaySymbols.indices.contains(weekday - 1)
                ? weekdaySymbols[weekday - 1] : ""
            return (label, byDay[day] ?? 0)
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
        .glassSurface(cornerRadius: Metrics.cornerS)
    }

    // MARK: - Recommendation chart fallback

    private static let recommendationChartSource = Source(
        id: nil,
        kind: .jamendoGenre,
        iaIdentifier: "listen-recommended",
        originalURL: nil,
        title: "Recommended for you",
        addedAt: Date(),
        lastResolvedAt: nil,
        followUpdates: false,
        licenseText: nil,
        memberCapHit: false)

    private func openRecommendationChartTrack(at index: Int) {
        guard recommendationChart.indices.contains(index) else { return }
        selectedRemoteDetail = FindTrackDetails.remote(
            RemoteFindItem(source: Self.recommendationChartSource,
                           node: recommendationChart[index]),
            appState: appState,
            location: String(localized: "Recommended for you"))
    }

}

/// Isolates the per-tick player observation to a small subtree. When this was
/// inline in `ListenView`, every 0.5-second playback tick rebuilt Listen's
/// whole body — including shelves and the weekly chart — which is what made
/// the iPhone home screen feel laggy.
private struct ContinueListeningSlot: View {
    @EnvironmentObject private var player: AudioPlayer
    /// Elapsed time lives in its own object; observe it only here so a paused
    /// seek refreshes the card without rebuilding Listen.
    @ObservedObject private var clock = AudioPlayer.shared.playbackClock

    var body: some View {
        if let presentation = player.continueListeningPresentation {
            ContinueListeningCard(presentation: presentation) {
                player.resumePlayback()
                AppState.shared?.showNowPlaying = true
            }
            .padding(.bottom, 20)
        }
    }
}

/// Same reason as `ContinueListeningSlot`: only these five rows need to know
/// which track is loading, not the entire Listen screen.
private struct TopTrackRow: View {
    let node: RemoteNode
    let index: Int
    let action: () -> Void

    @EnvironmentObject private var player: AudioPlayer

    private var isLoading: Bool {
        player.isLoadingCurrentTrack
            && player.currentTrack?.asset?.remoteNodeID == node.id
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(verbatim: "\(index + 1)")
                    .font(Typography.caption.monospacedDigit())
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(width: 24, alignment: .trailing)
                if let artwork = node.metadata?.artwork {
                    RemoteArtworkImageView(artwork: artwork, seed: node.title, cornerRadius: Metrics.cornerTiny)
                        .frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(node.metadata?.artist ?? String(localized: "Unknown Artist"))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Palette.accent)
                        .accessibilityLabel("Loading")
                } else {
                    Image(systemName: "chevron.right")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text(verbatim: "\(index + 1). \(node.title), \(node.metadata?.artist ?? String(localized: "Unknown Artist"))"))
        .accessibilityHint(Text("Opens track details"))
        .accessibilityIdentifier("listen.recommended.track.\(node.id)")
    }
}

/// Full copy of the generated blurb. A sheet (not an alert) because alerts
/// truncate long messages; this scrolls and always shows every word.
private struct YourListeningFullTextSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .textSelection(.enabled)
            }
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("Your Listening")
            .compactNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("listen.yourListening.fullText")
    }
}
