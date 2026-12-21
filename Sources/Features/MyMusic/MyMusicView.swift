import SwiftUI
import TonearmCore
import TonearmDiscovery

/// The unified collection surface — replaces the former standalone
/// Playlists and Music (Library) root tabs (see
/// docs/plans/UNIFIED_TONEARM_MY_MUSIC_TRANSITION_LAB_HANDOFF.md §4).
///
/// One unified scope bar (Playlists/Artists/Albums/Songs/Genres) drives both
/// `PlaylistsView` and `LibraryView` — `LibraryView`'s own internal
/// Artists/Albums/Songs/Genres picker is driven externally via
/// `externalMode` rather than duplicated (docs/plans/ui-simplification-plan.md
/// item 4; this used to stack a second Music/Playlists picker on top of
/// LibraryView's own one, which read as two nested pickers).
struct MyMusicView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("myMusic.selectedScope.v1") private var scope: Scope = .playlists
    @State private var showClearRecentConfirm = false
    /// Real gap found auditing the listening-intent flow: landing on a
    /// specific artist from another tab is a genuinely PUSHED navigation
    /// destination, and there was no way to push into this stack
    /// programmatically before this — a plain `NavigationStack { … }` only
    /// responds to a user's own `NavigationLink` tap. `NavigationPath` (not
    /// a typed array/enum) because this one stack already carries two
    /// different `navigationDestination` types (`Playlist.self` from the
    /// embedded `PlaylistsView`, `String.self` for the "ambient" row) plus
    /// `LibraryBrowse.Entry.self` from `LibraryView` — `NavigationPath`
    /// accepts any `Hashable` without unifying them under one shared type.
    @State private var navigationPath = NavigationPath()
    /// Real report: "[Sound Index is] buried down in Settings, I'd like it to be reachable up in
    /// My Music, maybe an Indexing icon they can click on with visually showing if it's currently
    /// indexing/progressing or paused." Owned here (not constructed fresh inside the sheet) so the
    /// toolbar icon's own live badge and the sheet it opens always reflect the exact same state —
    /// the sheet owns one model for its whole lifetime.
    @StateObject private var indexStatusModel = IndexStatusModel()
    @State private var showIndexStatus = false
    @State private var searchMode: MyMusicSearchMode = .all
    @State private var bpmPreset: MixBPMPreset?
    @State private var mixKey: String?
    @State private var energyPreset: MixEnergyPreset?
    @FocusState private var isSearchFocused: Bool
    #if os(iOS)
    @State private var showWatchMusicPicker = false
    #endif

    enum Scope: String, CaseIterable, Identifiable {
        case playlists = "Playlists"
        #if os(iOS)
        case onMyWatch = "On My Watch"
        #endif
        case jumpBackIn = "Jump Back In"
        case favorites = "Favorites"
        case artists = "Artists"
        case albums = "Albums"
        case songs = "Songs"
        case ambient = "Ambient"
        case genres = "Genres"
        case unlabeled = "Unlabeled"
        // Podcasts moved to the end of the rail: spoken-word content is a
        // deliberate destination, not part of the music browse scopes.
        case podcasts = "Podcasts"
        case appleMusic = "Apple Music"
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .playlists: "Playlists"
            case .artists: "Artists"
            case .albums: "Albums"
            case .songs: "Songs"
            case .ambient: "Ambient"
            case .genres: "Genres"
            case .unlabeled: "Unlabeled"
            #if os(iOS)
            case .onMyWatch: "On My Watch"
            #endif
            case .jumpBackIn: "Jump Back In"
            case .favorites: "Favorites"
            case .podcasts: "Podcasts"
            case .appleMusic: "Apple Music"
            }
        }

        var libraryMode: LibraryBrowseMode? {
            switch self {
            case .playlists: return nil
            case .artists: return .artists
            case .albums: return .albums
            case .songs: return .songs
            case .ambient: return nil
            case .genres: return .genres
            case .unlabeled: return nil
            #if os(iOS)
            case .onMyWatch: return nil
            #endif
            case .jumpBackIn: return nil
            case .favorites: return nil
            case .podcasts: return nil
            case .appleMusic: return nil
            }
        }

        init(libraryMode: LibraryBrowseMode) {
            switch libraryMode {
            case .artists: self = .artists
            case .albums: self = .albums
            case .songs: self = .songs
            case .genres: self = .genres
            }
        }
    }

    private var libraryModeBinding: Binding<LibraryBrowseMode> {
        Binding(
            get: { scope.libraryMode ?? .artists },
            set: { scope = Scope(libraryMode: $0) }
        )
    }

    private var filter: MyMusicFilter {
        guard searchMode == .mix else { return .init() }
        return MyMusicFilter(
            mixBPM: bpmPreset.map { ($0.range.lowerBound + $0.range.upperBound) / 2 },
            mixBPMRange: bpmPreset?.range,
            mixKey: mixKey,
            energyRange: energyPreset?.range)
    }

    private var searchActive: Bool {
        switch searchMode {
        case .all: LibrarySearchPolicy.shouldSearch(appState.searchText)
        case .mix: !filter.isEmpty
        }
    }

    private var searchTaskKey: String {
        "\(searchMode.rawValue)|\(appState.searchText)|\(searchActive)|\(appState.libraryRevision)"
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            content
                // The visible result list contributes the header to its own
                // lazy scroll content, so search, scope rail and rows move as
                // one page instead of pinning the chrome above a second
                // scroll view.
                .environment(\.pageHeader, PageHeaderContent(view: AnyView(pageHeader)))
                .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("My Music")
            .largeNavigationTitle()
            .rootTabChrome(.myMusic)
            // A remote library added from the global Add Library flow is pushed
            // onto this root stack by `pendingSourceToOpen`. Register the
            // destination here as well as inside SourcesView: without it the
            // append has no matching destination and the user is left on the
            // Libraries screen.
            .navigationDestination(for: Source.self) { source in
                SourceDetailView(source: source)
            }
            .navigationDestination(for: LocalBrowseRoute.self) { route in
                LibraryGroupDetailView(entry: route.entry)
            }
            .navigationDestination(for: RemoteBrowseRoute.self) { route in
                SourceDetailView(source: route.source, initialRemotePath: route.path)
            }
            .toolbar {
                if scope == .playlists {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { appState.showCreatePlaylist = true } label: {
                            Image(systemName: "plus")
                                .font(Typography.body).foregroundStyle(Palette.accent)
                                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                        }
                        .accessibilityLabel("Create Playlist")
                        .accessibilityIdentifier("playlists.create")
                    }
                }
                #if os(iOS)
                if scope == .onMyWatch {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showWatchMusicPicker = true } label: {
                            Image(systemName: "plus")
                                .font(Typography.body).foregroundStyle(Palette.accent)
                                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                        }
                        .accessibilityLabel("Add Music to Apple Watch")
                        .accessibilityIdentifier("mymusic.watch.add")
                    }
                }
                #endif
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        let next: MyMusicSearchMode = searchMode == .all ? .mix : .all
                        searchMode = next
                        if next == .mix {
                            // The text field is hidden in BPM/Key/Energy; a
                            // leftover name query would silently reappear when
                            // switching back to Name.
                            appState.searchText = ""
                            isSearchFocused = false
                        }
                    } label: {
                        Image(systemName: searchMode == .all ? "textformat" : "metronome")
                            .foregroundStyle(searchMode == .mix ? Palette.accent : Palette.ink)
                    }
                    .accessibilityLabel(searchMode == .all
                                        ? String(localized: "Switch to BPM, key, and energy search")
                                        : String(localized: "Switch to name search"))
                    .accessibilityIdentifier("mymusic.search.mode")
                    .accessibilityValue(searchMode.rawValue)

                    NavigationLink {
                        SourcesView(ownsNavigationStack: false, showsBackButton: true)
                    } label: {
                        Image(systemName: "externaldrive.connected.to.line.below")
                    }
                    .accessibilityLabel("Libraries")
                    .accessibilityIdentifier("mymusic.libraries")

                    Button { showIndexStatus = true } label: {
                        indexStatusIcon
                    }
                    .accessibilityLabel(indexStatusAccessibilityLabel)
                    .accessibilityIdentifier("mymusic.indexStatus")

                    SettingsToolbarButton(identifier: "mymusic.settings")
                }
            }
        }
        .task {
            // On Mac the search field is the window toolbar's, and typing in
            // it is what brings My Music forward — keep what was typed. The
            // iPhone search field is likewise persistent now that My Music is
            // a real search surface.
            #if DEBUG
            if ScreenshotAutomation.myMusicSongsRequested {
                scope = .songs
            }
            #endif
            consumePendingNavigation()
        }
        .onChange(of: appState.pendingMyMusicRoute) { _, _ in
            consumePendingNavigation()
        }
        .onChange(of: appState.pendingAlbumFilter) { _, _ in
            consumePendingNavigation()
        }
        .onChange(of: appState.pendingSongFilter) { _, _ in
            consumePendingNavigation()
        }
        .onChange(of: appState.pendingSourceToOpen) { _, _ in
            consumePendingNavigation()
        }
        .onChange(of: appState.tab) { _, tab in
            if tab == .myMusic { consumePendingNavigation() }
            if tab != .myMusic { isSearchFocused = false }
        }
        .onChange(of: searchMode) { _, newMode in
            if newMode == .all {
                bpmPreset = nil
                mixKey = nil
                energyPreset = nil
            }
        }
        .task(id: searchTaskKey) {
            guard searchActive, searchMode == .all else { return }
            try? await Task.sleep(for: LibrarySearchPolicy.debounce)
            guard !Task.isCancelled else { return }
            await appState.runUnifiedSearch()
        }
        .task {
            await indexStatusModel.refresh()
            indexStatusModel.startPolling()
        }
        .onDisappear { indexStatusModel.stopPolling() }
        .sheet(isPresented: $showIndexStatus) {
            IndexStatusView(model: indexStatusModel)
        }
        #if os(iOS)
        .sheet(isPresented: $showWatchMusicPicker) {
            WatchAddMusicView()
                .environmentObject(appState)
                .sheetDismissChrome()
        }
        #endif
        .confirmationDialog("Clear Jump Back In?", isPresented: $showClearRecentConfirm,
                            titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                Task { await clearRecentHistory() }
            }
            .accessibilityIdentifier("mymusic.jumpBackIn.clearConfirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also resets Listening Stats — play counts, streaks, Top 10s, and Year in Review. This cannot be undone.")
        }
        .sensoryFeedback(.warning, trigger: showClearRecentConfirm)
    }

    /// Chrome that scrolls with whichever result list is visible. Each host
    /// inserts `PageHeaderSlot()` as the first row of its own lazy container,
    /// so a 2,000-track scope never becomes one eager VStack.
    @ViewBuilder
    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            if searchMode == .all {
                SearchField(text: $appState.searchText,
                            placeholder: "Search all your music…",
                            focus: $isSearchFocused)
                    .padding(.top, 16)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("mymusic.search.text")
            }

            if searchMode == .mix {
                MyMusicSearchControls(
                    mode: $searchMode,
                    bpmPreset: $bpmPreset,
                    mixKey: $mixKey,
                    energyPreset: $energyPreset,
                    focus: $isSearchFocused,
                    showsSearchField: false)
            }

            if !searchActive {
                scopePicker
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        if searchActive {
            if searchMode == .mix {
                FilteredMusicResultsView(
                    filter: filter,
                    query: appState.searchText,
                    identifier: "mymusic.search.results")
            } else {
                UnifiedSearchResultsView(
                    query: appState.searchText,
                    results: appState.unifiedSearchResults,
                    isSearching: appState.isUnifiedSearching,
                    remoteFailures: appState.remoteSearchFailures,
                    remoteTap: .details,
                    identifier: "mymusic.search.results")
            }
        } else {
            switch scope {
            #if os(iOS)
            case .onMyWatch:
                OnMyWatchMusicView()
                    .accessibilityIdentifier("mymusic.content.watch")
            #endif
            case .playlists:
                PlaylistsView(ownsNavigationStack: false)
                    .accessibilityIdentifier("mymusic.content.playlists")
            case .jumpBackIn:
                MyMusicTrackCollection(
                    rows: AmbientLibraryPolicy.visibleRows(appState.recentlyPlayed),
                    emptyMessage: "Your recently played music will appear here.",
                    identifier: "mymusic.content.jumpBackIn",
                    clearAction: { showClearRecentConfirm = true },
                    showRemoveFromJumpBackIn: true,
                    tapsResumePlayback: true)
            case .favorites:
                MyMusicTrackCollection(
                    rows: AmbientLibraryPolicy.visibleRows(appState.favoriteRows),
                    emptyMessage: "Your favorite music will appear here.",
                    identifier: "mymusic.content.favorites",
                    showNeverRecommend: true)
            case .podcasts:
                PodcastsLibraryView()
                    .accessibilityIdentifier("mymusic.content.podcasts")
            case .appleMusic:
                // Find's browser, limited to the user's own Apple
                // Music library: this scope never swaps in catalog
                // search results.
                AppleMusicFindView(libraryOnly: true,
                                   accessibilityIdentifier: "mymusic.content.appleMusic")
            case .ambient:
                AmbientPlaylistView(showsBackButton: false)
                    .accessibilityIdentifier("mymusic.content.ambient")
            case .unlabeled:
                MyMusicTrackCollection(
                    rows: AmbientLibraryPolicy.visibleRows(
                        UnlabeledTrackPolicy.rows(from: appState.allTracks)),
                    emptyMessage: "Tracks missing an artist or album will appear here. Long-press one to edit it.",
                    identifier: "mymusic.content.unlabeled")
            case .artists, .albums, .songs, .genres:
                // LibraryView owns its own core-loading state; the old
                // whole-screen gate here made every My Music scope wait
                // for the entire launch pipeline (queue restore, stats,
                // widgets) before drawing anything.
                LibraryView(ownsNavigationStack: false, externalMode: libraryModeBinding,
                            filter: .init(), searchRows: nil, searchRowsRevision: 0,
                            showsSearchField: false, showsHeader: false)
                    .accessibilityIdentifier("mymusic.content.music")
            }
        }
    }

    private func clearRecentHistory() async {
        try? await appState.store.clearPlayHistory()
        await appState.reload()
    }

    /// A glyph + tint that visually distinguishes "actively indexing," "paused," "needs
    /// attention" (failures) and "idle/up to date" at a glance, without opening the sheet —
    /// exactly the user's own words ("visually showing if it's currently indexing/progressing or
    /// paused"). Never fabricates a state: before the first real snapshot loads, this shows a
    /// plain, untinted waveform rather than guessing.
    @ViewBuilder
    private var indexStatusIcon: some View {
        let phase = indexStatusModel.presentation?.phase
        switch phase {
        case .indexing:
            Image(systemName: "waveform")
                .foregroundStyle(Palette.accent)
                .symbolEffect(.variableColor.iterative, isActive: true)
        case .paused:
            Image(systemName: "waveform.slash").foregroundStyle(Palette.inkTertiary)
        case .needsAttention:
            Image(systemName: "waveform.badge.exclamationmark").foregroundStyle(Palette.danger)
        case .waiting, .blockedByPolicy:
            Image(systemName: "waveform.badge.magnifyingglass").foregroundStyle(Palette.inkTertiary)
        case .upToDate, .emptyLibrary, .idle, nil:
            Image(systemName: "waveform").foregroundStyle(Palette.inkSecondary)
        }
    }

    private var indexStatusAccessibilityLabel: String {
        switch indexStatusModel.presentation?.phase {
        case .indexing: return String(localized: "Sound Index: indexing")
        case .paused: return String(localized: "Sound Index: paused")
        case .needsAttention: return String(localized: "Sound Index: needs attention")
        case .waiting, .blockedByPolicy: return String(localized: "Sound Index: waiting")
        default: return String(localized: "Sound Index")
        }
    }

    /// One-shot cross-tab intents: Listen's shelf "More…", artist tile and
    /// album tile all switch to My Music and optionally push the matching
    /// artist/album entry. A missing match degrades to the right scope rather
    /// than doing nothing.
    private func consumePendingNavigation() {
        if let source = appState.pendingSourceToOpen {
            appState.pendingSourceToOpen = nil
            navigationPath.append(source)
        }

        if let route = appState.pendingMyMusicRoute {
            appState.pendingMyMusicRoute = nil
            switch route {
            case .songs: scope = .songs
            case .artists: scope = .artists
            case .albums: scope = .albums
            }
        }

        if let artistName = appState.pendingArtistFilter {
            appState.pendingArtistFilter = nil
            scope = .artists
            let rows = appState.allTracks
            // Grouping a 2,000+ track catalog into artist sections is
            // non-UI work; keep it off the main actor so navigation stays
            // responsive.
            Task {
                let entries = await Task.detached(priority: .userInitiated) {
                    LibraryBrowse.sections(for: .artists, rows: rows).flatMap(\.entries)
                }.value
                guard !Task.isCancelled else { return }
                if let match = entries.first(where: { $0.title == artistName }) {
                    navigationPath.append(match)
                }
            }
        }

        if let albumID = appState.pendingAlbumFilter {
            appState.pendingAlbumFilter = nil
            scope = .albums
            let rows = appState.allTracks
            Task {
                let entries = await Task.detached(priority: .userInitiated) {
                    LibraryBrowse.sections(for: .albums, rows: rows).flatMap(\.entries)
                }.value
                guard !Task.isCancelled else { return }
                if let match = entries.first(where: { $0.rows.first?.album?.id == albumID }) {
                    navigationPath.append(match)
                }
            }
        }

        if let songID = appState.pendingSongFilter {
            appState.pendingSongFilter = nil
            scope = .songs
            let rows = appState.allTracks
            Task {
                let entries = await Task.detached(priority: .userInitiated) {
                    LibraryBrowse.sections(for: .songs, rows: rows).flatMap(\.entries)
                }.value
                guard !Task.isCancelled else { return }
                if let match = entries.first(where: { $0.rows.first?.id == songID }) {
                    navigationPath.append(match)
                }
            }
        }
    }

    /// A scrollable chip row rather than a native `.segmented` picker — the
    /// scope list is past where `UISegmentedControl` fits comfortably at
    /// phone width without shrinking or truncating text.
    private var scopePicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Scope.allCases) { candidate in
                        let selected = candidate == scope
                        Button { scope = candidate } label: {
                            Text(candidate.title)
                                .modifier(FilterPillLabel(selected: selected))
                        }
                        .buttonStyle(.plain)
                        .id(candidate)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("mymusic.scope.\(candidate.rawValue.lowercased().replacingOccurrences(of: " ", with: ""))")
                    }
                }
            }
            // A programmatic route (deep link, screenshot, or reopening My
            // Music on a saved scope) must bring its chip into view; the
            // horizontal bar otherwise stays pinned to Playlists.
            .onAppear { proxy.scrollTo(scope, anchor: .center) }
            .onChange(of: scope) { _, newScope in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newScope, anchor: .center)
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .accessibilityIdentifier("mymusic.scope")
    }
}

#if os(iOS)
/// A mirror of watch-confirmed audio plus the phone's explicitly selected transfers.
private struct OnMyWatchMusicView: View {
    @EnvironmentObject var appState: AppState
    @State private var removal: PhoneWatchManagementPresenter.WatchTrackRow?
    @State private var pendingRemovalIDs: Set<String> = []
    @State private var detail: TrackDetail?
    /// A dismissed failure badge stays dismissed for this batch. A new failure count (or a clean
    /// slate that later fails again) is a new, actionable condition and may show the badge once.
    @AppStorage("watch.failureBadgeDismissedCount.v1") private var dismissedFailureCount = 0

    var body: some View {
        List {
            PageHeaderSlot()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            Text("You can download any track to your watch and listen offline, it is recommended you turn OFF bluetooth and connect both watch and phone to the same wifi for best syncing of tracks from the phone to the watch")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("mymusic.watch.offlineHint")
            Text("Keep the Platterhead app open on your watch to speed up transfers.")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("mymusic.watch.keepOpenHint")

            if let message = PhoneWatchManagementPresenter.failureBadgeMessage(failedCount: appState.watchFailedCount),
               dismissedFailureCount != appState.watchFailedCount {
                Section {
                    Button {
                        dismissedFailureCount = appState.watchFailedCount
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Palette.danger)
                            Text(message)
                                .font(Typography.callout)
                                .foregroundStyle(Palette.danger)
                            Spacer()
                            Image(systemName: "xmark")
                                .foregroundStyle(Palette.inkTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(message)
                    .accessibilityHint("Dismisses this notice; the failed track is listed below")
                    .accessibilityIdentifier("mymusic.watch.failureBadge")
                }
            }
            if appState.watchManagement.watchTracks.isEmpty {
                Text(appState.watchManagement.syncHistory.lastWatchReportAt == nil
                     ? "Watch contents are unknown until its first report. No transfers are scheduled."
                     : "No audio reported on your watch or scheduled for transfer.")
                    .foregroundStyle(Palette.inkSecondary)
            }
            ForEach(appState.watchManagement.watchTracks.filter {
                $0.artworkRow.map { !AmbientLibraryPolicy.isAmbient($0) } ?? true
            }) { row in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        if let artworkRow = row.artworkRow,
                           appState.phoneDownloadState(for: artworkRow) == .downloaded {
                            ArtworkView(
                                trackRow: artworkRow,
                                seed: artworkRow.album?.title ?? artworkRow.track.title,
                                cornerRadius: Metrics.cornerSmall,
                                thumbnailMaxDimension: Metrics.artworkCard)
                                .frame(width: 40, height: 40)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "applewatch")
                                .foregroundStyle(Palette.inkTertiary)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(Typography.callout)
                            if row.isInstalled, let detail = row.artistAndAlbumText {
                                Text(detail).font(Typography.caption)
                                    .foregroundStyle(Palette.inkTertiary)
                            }
                        }
                        Spacer()
                        if row.isInstalled, let artworkRow = row.artworkRow {
                            Button {
                                Task { await play(artworkRow) }
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(Typography.title)
                                    .foregroundStyle(Palette.accent)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Play \(row.title)")
                            .accessibilityIdentifier("mymusic.watch.play.\(row.id)")
                        }
                    }
                    if pendingRemovalIDs.contains(row.id) {
                        Text("Removal requested; waiting for the watch report.").font(Typography.caption)
                    } else if !row.isInstalled, let activity = row.activity {
                        Text(WatchStageCopy.text(activity.stage)).font(Typography.caption)
                        if activity.stage == .transferring, let fraction = activity.fractionComplete {
                            ProgressView(value: fraction)
                            Text("\(Int(fraction * 100))% transferred").font(Typography.caption)
                        }
                        if let message = activity.failureMessage { Text(message).font(Typography.caption) }
                        if activity.canRetry {
                            Button("Try Again") { Task { await appState.retryWatchJob(activity.requestID) } }
                                .buttonStyle(.borderless)
                        }
                    } else if !row.isInstalled {
                        Text("Scheduled for Apple Watch").font(Typography.caption)
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let artworkRow = row.artworkRow {
                        detail = TrackDetail(row: artworkRow)
                    }
                }
                .accessibilityIdentifier("mymusic.watch.track.\(row.id)")
                // Swipe actions are not reliably reachable with VoiceOver;
                // expose the same destructive flow as a named rotor action.
                .accessibilityAction(named: Text("Remove from Apple Watch")) {
                    removal = row
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { removal = row } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .disabled(pendingRemovalIDs.contains(row.id))
                    .accessibilityIdentifier("mymusic.watch.remove.\(row.id)")
                }
            }
        }
        .listStyle(.plain)
        .trackDetailSheet(for: $detail)
        .onChange(of: appState.watchManagement.watchTracks.map(\.id)) { _, ids in
            // A later re-download of the same stable ID is not the old pending removal.
            pendingRemovalIDs.formIntersection(Set(ids))
        }
        .onChange(of: appState.watchFailedCount) { _, count in
            if count == 0 { dismissedFailureCount = 0 }
        }
        .task {
            while !Task.isCancelled {
                await appState.refreshWatchState()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .confirmationDialog("Remove from Apple Watch?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let row = removal else { return }
                removal = nil
                pendingRemovalIDs.insert(row.id)
                Task { await appState.removeTrackFromWatch(row.id) }
            }
            Button("Cancel", role: .cancel) { removal = nil }
        } message: {
            Text("Cancel its pending transfer and remove it from every selected watch collection. Your iPhone copy is kept.")
        }
    }

    private func play(_ row: TrackRow) async {
        let fresh = await appState.freshenedQueueStart([row], startAt: 0)
        AudioPlayer.shared.play(tracks: fresh, startAt: 0, source: .library)
    }
}
#endif
