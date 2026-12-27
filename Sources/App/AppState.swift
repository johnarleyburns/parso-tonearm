import Foundation
import ParsoAudioStreaming
import SwiftUI
import TonearmCore
import TonearmDiscovery

/// Three iPhone root tabs — My Music is browsing-only (and is where Libraries is now reached,
/// via its own toolbar icon), Find owns its dedicated discovery/search flow. Settings is
/// presented from Listen rather than occupying a browsing tab. Raw values are explicit and
/// never reused/renumbered: they're persisted under `lastTabKey`, and `AppTab(rawValue:)`
/// failing closed (restoring nothing, defaulting to `.listen`) only works if a value nobody
/// holds anymore is never handed to a different case later. Raw value 2 belonged to a removed
/// tab and is deliberately left open, not reused, so a pre-update install's saved selection
/// safely falls back to `.listen` instead of landing on whatever case happened to claim 2
/// next. `libraries` (4) was folded into My Music the same way, except the case itself is kept
/// (not left as an open gap) because
/// `SourcesView`'s internal `.rootTabChrome(.libraries, ...)` call still needs *some* `AppTab`
/// value to compare against even though no tab can select it anymore — the `init`'s explicit
/// `restored == .libraries ? .myMusic : restored` fallback is what actually keeps a persisted
/// pre-update selection from landing nowhere. RootView's TabView body order, not this enum's
/// declaration order, controls visual placement.
enum AppTab: Int, CaseIterable {
    case listen = 0, myMusic = 1, find = 3, libraries = 4
}

enum PendingImport: Equatable {
    case folder, files
}

/// Cross-tab intent from Listen's "More…" shelves: land on one of My Music's
/// browsing scopes after switching tabs.
enum MyMusicRoute: Equatable, Sendable {
    case songs, artists, albums
}

@MainActor
final class AppState: ObservableObject {
    /// Stable, non-observing access for context-menu actions. Reading a
    /// property through `@EnvironmentObject` subscribes the reader to every
    /// `@Published` change (the watch-transfer tick alone is every few
    /// seconds), which made long-press menus rebuild while open. Actions and
    /// menu labels use this reference instead and therefore do not subscribe.
    static weak var shared: AppState?

    let store: LibraryStore
    /// One analysed pool shared by Keep Playing and Listen's recommendations.
    /// Owned here so it always uses this AppState's store, including a custom
    /// store injected by a preview or test.
    let keepPlayingMixContinuation: KeepPlayingMixContinuation
    /// Injectable so `download(rows:)`/`makeOffline(source:)` can be exercised against a stubbed
    /// response in tests instead of making a real network call.
    var downloadSession: URLSession = .shared
    /// Result of the last "Check Downloaded Cloud Tracks" run (`repairPoisonedCloudDownloads`),
    /// shown in Settings per CLAUDE.md's no-silent-background-work rule — the scan is manual and
    /// one-shot, but its result must still be inspectable, not just acted on silently.
    @Published var lastCacheRepairResult: CacheRepairResult?
    /// Restored from the last launch (real report: "when I enter Platterhead it doesn't return to
    /// where I was, it starts from scratch" — the tab always reset to `.listen`, nothing persisted
    /// it). The playback queue/position already survive relaunch
    /// (`AudioPlayer.restorePersistedQueue()`); this is the matching fix for which *screen* comes
    /// back. Not `@AppStorage` directly on the property (that requires a property-wrapper-only
    /// declaration) — a plain `UserDefaults` round-trip in `didSet`/`init` instead, so `tab` stays
    /// an ordinary `@Published` property everything else already binds to.
    @Published var tab: AppTab = .listen {
        didSet {
            guard tab != oldValue else { return }
            UserDefaults.standard.set(tab.rawValue, forKey: Self.lastTabKey)
        }
    }
    // v6: the remaining tabs became first-class and Settings is no longer a
    // tab. The versioned key prevents an old Settings raw value from opening
    // an unrelated new tab after the navigation change.
    private static let lastTabKey = "lastActiveTab.v6"
    @Published var sources: [Source] = []
    @Published var playlists: [Playlist] = []
    @Published var allTracks: [TrackRow] = []
    /// Real report: "My Music says I have no music, then a few seconds
    /// later loads it all in" — `allTracks` starts empty and `LibraryView`
    /// had no way to tell "still loading" apart from "genuinely empty," so
    /// it showed the empty state first every launch. `false` until the
    /// first `reload()` completes (success or failure — an error still
    /// means the load attempt is over, not "still loading forever").
    @Published var didLoadLibraryOnce = false
    /// Non-nil when the last full catalog reload threw. The UI otherwise
    /// leaves every library array empty on a failed load, which looks exactly
    /// like "all my music disappeared"; diagnostics must distinguish the two.
    @Published var libraryLoadError: String?
    @Published var recentlyPlayed: [TrackRow] = []
    @Published var recentlyAdded: [TrackRow] = []
    @Published var favoriteRows: [TrackRow] = []
    @Published var favoriteIds: Set<Int64> = []
    /// Precomputed off the main actor from the catalog snapshot. Listen's body
    /// used to re-scan every track for these sets on each player tick (twice
    /// per second), which made the iPhone home screen stutter on large
    /// libraries.
    @Published private(set) var ambientArtistNames: Set<String> = []
    @Published private(set) var ambientAlbumTitles: Set<String> = []
    @Published private(set) var hasVisibleLibraryTracks = false
    /// Real report: re-browsing to and replaying/favoriting the same Dropbox/Google Drive file in
    /// quick succession created a genuine duplicate track — a second `persistRemoteTrack` call
    /// for the same provider node could start before the first one's insert had committed, so
    /// neither saw the other's not-yet-written row. Keyed by `"<sourceID>:<nodeID-or-URL>"`
    /// (`AppState+Downloads.swift`'s `persistRemoteTrack`); a second call for the same identity
    /// awaits the first one's in-flight `Task` instead of starting its own.
    var pendingRemotePersists: [String: Task<TrackRow?, Never>] = [:]
    /// Guards against an older, slower provider response replacing a newer
    /// query's unified results. Bumped on every new search.
    private var unifiedSearchGeneration = 0
    @Published var listeningStats: ListeningStats.Summary = .empty
    /// Rolling seven-day view used by Listen's generated "Your Listening"
    /// blurb. Kept alongside the all-time summary so the copy never mistakes
    /// lifetime totals for this week.
    @Published var weeklyListening = ListeningStats.WeeklySnapshot.empty
    /// Listen's "Most Played" rankings for each picker window.
    /// Computed with the same play-history pass as the stats summary, so the
    /// picker never re-reads the database when the user changes periods.
    @Published private(set) var listenTopTracks: [ListeningPeriod: [ListeningStats.TrackRank]] = [:]
    /// The same period-scoped ranking for artists and albums, used by the
    /// Listening Stats detail pickers.
    @Published private(set) var listenTopArtists: [ListeningPeriod: [ListeningStats.NameRank]] = [:]
    @Published private(set) var listenTopAlbums: [ListeningPeriod: [ListeningStats.NameRank]] = [:]
    @Published var searchText: String = ""
    /// True only while the Find query field has keyboard focus. The root shell combines it with
    /// the active tab (`FindSearchChromeState`) so a stale value can never hide other tabs' chrome.
    @Published var findQueryFocused: Bool = false
    @Published var searchResults: [TrackRow] = []
    /// App-wide unified search rows: local songs/artists/albums plus provider
    /// search hits, all in one list (the UI labels each row's kind).
    @Published private(set) var unifiedSearchResults: [UnifiedSearchResult] = []
    @Published private(set) var isUnifiedSearching = false
    /// What the latest search did in each remote library: how many results, or the real error.
    @Published private(set) var remoteSearchReport = RemoteSearchReport()
    /// Shared musical metadata for My Music and the DJ load browser.  This is
    /// refreshed from the same persisted discovery/DJ-prep records after a
    /// catalog reload, so existing and newly onboarded tracks get BPM and key
    /// without requiring the user to open DJ first.
    @Published private(set) var musicalInfo: [Int64: DJLoadTrackInfo] = [:]
    /// Bumps when BPM/key metadata changes so large My Music renders can be
    /// recomputed off the main actor without comparing the whole dictionary.
    @Published private(set) var musicalInfoRevision = 0
    /// Monotonic catalog/search revision. Views use this scalar as their
    /// render key instead of hashing or mapping the full track array in body.
    @Published private(set) var libraryRevision = 0
    @Published var showAddMenu = false
    @Published var showNowPlaying = false
    @Published var showAddSource = false
    @Published var showAddRemoteLibrary = false
    @Published var showCreatePlaylist = false
    /// One app-wide Settings sheet, presented by `AppPresentations`, so the
    /// gear in every root tab (and in Libraries/Source Detail) opens the same
    /// screen instead of requiring a trip back to Listen.
    @Published var showSettings = false
    /// Bumped by the Mac's Edit › Find (⌘F) to focus the toolbar search field.
    @Published var macSearchFocusRequest = 0
    /// Set by a Top Artist row's tap on the Listen tab: the artist name to
    /// land on. Consumed
    /// once by `MyMusicView` on appear (switches to the Artists scope,
    /// resolves the name to a `LibraryBrowse.Entry`, pushes it onto the
    /// bound navigation path), then cleared — same one-shot launch-intent
    /// pattern used elsewhere in this file.
    @Published var pendingArtistFilter: String?
    /// Album id to land on after a Listen shelf tap; consumed by MyMusicView.
    @Published var pendingAlbumFilter: Int64?
    /// Track id to push inside My Music after a Listening Stats top-song tap.
    @Published var pendingSongFilter: Int64?
    /// Scope to land on after a Listen shelf's "More…"; consumed by MyMusicView.
    @Published var pendingMyMusicRoute: MyMusicRoute?
    /// One-shot source to push after a global Add Remote Library flow. The
    /// sheet has no navigation stack of its own, so My Music consumes this
    /// when the tab becomes visible.
    @Published var pendingSourceToOpen: Source?
    /// One-shot route from Listen's Top 40 "More…" into Find's Creative
    /// Commons scope, always reset to All genres and an empty query.
    @Published var pendingFindCreativeCommons = false
    /// One-shot route from My Music's empty Podcasts scope into Find's
    /// Podcasts pill.
    @Published var pendingFindPodcasts = false
    /// One-shot route from My Music's search button: Find, all music, keyboard up.
    @Published var pendingFindSearch = false
    @Published var downloadRevision = 0
    /// Bumped (coalesced) when off-actor phone-download lookups land, so rows re-read the cache.
    /// Kept for the few non-list consumers (Now Playing, context menus) that use the synchronous
    /// `phoneDownloadState(for:)` API. List rows resolve their own glyph asynchronously and never
    /// subscribe to this tick; see `phoneDownloadStateAsync(for:)`.
    @Published var phoneDownloadResolvedTick = 0
    var phoneDownloadCache: [Int64: PhoneDownloadState] = [:]
    var phoneDownloadInFlight: Set<Int64> = []
    /// In-flight off-actor lookups started by `phoneDownloadStateAsync(for:)`, so list rows do
    /// not each start their own duplicate disk read for the same track.
    var phoneDownloadAsyncTasks: [Int64: Task<PhoneDownloadState, Never>] = [:]
    var phoneDownloadCacheRevision = 0
    var phoneDownloadFlushScheduled = false
    /// Last snapshot of WatchConnectivity's active transfer fractions. `WCSession` enumeration is
    /// too expensive to repeat for every row during body evaluation, so the watch tick refreshes
    /// this once and every row's glyph reads it.
    var cachedWatchTransferFractions: [String: Double] = [:]
    @Published var activePhoneDownloads: Set<Int64> = []
    /// The row (not just id) whose "Change Artwork" picker is open — a remote
    /// row's id can still be transient/negative here, so the picker's
    /// `onChange` must persist it before assigning artwork.
    @Published var artworkChangeTrackRow: TrackRow?
    /// The row whose title/artist edit sheet is open (real report: an
    /// imported file's own embedded tags were wrong, with no way to fix it
    /// short of re-tagging the file outside the app).
    @Published var metadataEditTrackRow: TrackRow?
    @Published var offlineProgress: OfflineProgress?
    @Published var offlineSourceID: Int64?
    @Published var backgroundTitle: String?
    @Published var backgroundDone = false
    @Published var backgroundFailed = false
    @Published var pickedFolder: URL?
    @Published var pickedFolderBookmark: Data?
    @Published var pendingImport: PendingImport?
    // Watch
    @Published var watchSessionState: WatchSessionDisplayState = .unsupported
    @Published var showWatchSettings = false
    @Published var watchTransferActiveCount: Int = 0
    /// Watch track IDs (`PhoneWatchID` stable strings) the watch has reported as installed.
    @Published var watchInstalledTrackIDs: Set<String> = []
    /// Watch download job state keyed by the same stable string ID.
    @Published var watchJobStates: [String: String] = [:]
    @Published var watchInstalledBytes: Int64 = 0
    @Published var watchFailedCount: Int = 0
    /// Phase 8: the full Settings › Apple Watch projection (P1–P5).
    @Published var watchManagement = PhoneWatchManagementPresenter.Snapshot.empty
    // Settings-backed values
    @AppStorage("streamOnCellular") var streamOnCellular = true
    @AppStorage("preferFLAC") var preferFLAC = false
    @AppStorage("prefetchDepth") var prefetchDepth = 2
    @AppStorage("artworkLookup") var artworkLookup = true
    @AppStorage("didOnboard") var didOnboard = false

    /// "Keep Playing" (main-library queue continuation under Build a Mix's
    /// BPM/key/energy rules): on by default.
    /// the primary discoverable toggle is in Now Playing (CLAUDE.md "no silent/
    /// magic background work" — a settings-only toggle isn't sufficient).
    @AppStorage("keepPlayingEnabled") var keepPlayingEnabled = true

    // The following are declared here (rather than in AppState+Watch.swift,
    // where they are used) because Swift extensions cannot hold stored
    // instance properties. `watchRuntime` is also used by `bootstrap()`
    // below and by AppState+CustomArtwork.swift.
    #if os(iOS)
    var tickTask: Task<Void, Never>?
    lazy var watchRuntime = PhoneWatchRuntime(store: store, player: AudioPlayer.shared)
    #endif

    private var musicalInfoObserver: NSObjectProtocol?
    private var playHistoryObserver: NSObjectProtocol?

    init(store: LibraryStore = .shared) {
        self.store = store
        self.keepPlayingMixContinuation = KeepPlayingMixContinuation(store: store)
        Self.shared = self
        // Wire Keep Playing's musical continuation as soon as the app state
        // exists, not only after Discovery's launch sequence finishes. A
        // toggle flip in the first seconds of a launch must still get a real
        // BPM/key mix instead of falling through to shuffle.
        AudioPlayer.shared.keepPlayingMixProvider = keepPlayingMixContinuation
        if let saved = UserDefaults.standard.object(forKey: Self.lastTabKey) as? Int,
            let restored = AppTab(rawValue: saved)
        {
            // Libraries folded into My Music and no longer has its own tab (see AppTab's own
            // doc comment for the same "never reuse, fall back instead" convention) — a
            // pre-update install's saved Libraries selection lands on My Music,
            // where Libraries is now reachable, instead of a tab that no longer exists.
            tab = restored == .libraries ? .myMusic : restored
        }
        musicalInfoObserver = NotificationCenter.default.addObserver(
            forName: .tonearmMusicalMetadataDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshMusicalInfo()
            }
        }
        playHistoryObserver = NotificationCenter.default.addObserver(
            forName: .tonearmPlayHistoryDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshRecentlyPlayed()
                await self?.refreshListeningStats()
            }
        }
    }

    func bootstrap() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("UI_TEST_SLOW_LIBRARY_LOAD") {
            try? await Task.sleep(for: .seconds(12))
        }
        #endif
        await fixLegacySourceTitles()
        await cleanupMergedSourceCredentials()
        await repairDuplicatePlaylistsOnce()
        // Before DiscoveryRuntimeController.startAfterBootstrap() (called
        // right after this returns, from TonearmApp) runs its launch
        // reconciliation sweep — these need to be real rows already, so
        // they're queued for indexing on the very first pass rather than
        // waiting for a later one.
        await seedBuiltInLibraryContentIfNeeded()
        await ArtworkService.shared.migrateCacheIfNeeded()
        applySettingsToPlayer()

        // Draw My Music from the catalog snapshot first. Queue restore, stats,
        // widget publishing, artwork warm-up and cache cleanup are useful but
        // must not hold the first screen behind a 2,000-track restore.
        await reload()
        #if DEBUG
        if !ScreenshotAutomation.skipQueueRestoreRequested {
            Task { await AudioPlayer.shared.restorePersistedQueue() }
        }
        #else
        Task { await AudioPlayer.shared.restorePersistedQueue() }
        #endif
        Task { [weak self] in await self?.backfillLocalContentFingerprintsOnce() }
        Task { await AudioCache.shared.garbageCollectStalePartials() }
        Task { await warmLocalSourceArtwork() }
        #if os(iOS)
        watchRuntime.onChange = { [weak self] in self?.refreshWatchStateFromRuntime() }
        await watchRuntime.activate()
        startWatchTransferTick()
        #endif
    }

    /// v53 merges duplicate reattached sources (and their tracks) at DB open.
    /// The migration keeps the newest source, so its credential is already the
    /// current one; this deletes the orphaned Keychain items for the rows it
    /// removed.
    private func cleanupMergedSourceCredentials() async {
        guard let audit = try? await store.mergedSourceAudit(), !audit.isEmpty else { return }
        let credentials = CredentialStore()
        for row in audit {
            for account in RemoteLibraryProviderFactory.credentialAccounts(
                for: row.oldSourceId, kind: row.kind) {
                try? credentials.delete(account: account)
            }
        }
        try? await store.clearMergedSourceAudit()
        AppLogger.app.notice("Merged \(audit.count, privacy: .public) duplicate reattached source(s)")
    }

    /// Bounded, resumable hash backfill plus local duplicate consolidation.
    /// New imports already store a fingerprint; this catches libraries that
    /// existed before v53. A large library continues on the next launch.
    private func backfillLocalContentFingerprintsOnce() async {
        let key = "dedup.localContentFingerprint.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let updated = await LocalContentFingerprintBackfill.run(store: store)
        if updated > 0 {
            let report = (try? await store.consolidateLocalDuplicates())
                ?? (groupsMerged: 0, tracksRemoved: 0)
            if report.tracksRemoved > 0 {
                await reload()
                AppLogger.app.notice("Consolidated \(report.groupsMerged, privacy: .public) duplicate local track group(s)")
            }
        }
        // Stop retrying a batch that cannot make progress (unavailable files);
        // otherwise continue on the next launch until the library is covered.
        if updated == 0 {
            UserDefaults.standard.set(true, forKey: key)
        } else if let remaining = try? await store.localFingerprintCandidates(limit: 1),
                  remaining.isEmpty {
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    private func repairDuplicatePlaylistsOnce() async {
        let key = "repair.playlistDedup.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        _ = try? await store.mergeDuplicateFolderPlaylists()
        _ = try? await store.removeDuplicatePlaylistItems()
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Resolves and caches a representative cover for local sources that don't yet
    /// have one remembered, so app-update installs pick up embedded artwork without
    /// waiting for each tile to appear. Runs off the launch critical path.
    private func warmLocalSourceArtwork() async {
        let locals = sources.filter { $0.kind == .local && $0.artworkTrackId == nil }
        guard !locals.isEmpty else { return }
        for source in locals {
            _ = await resolvedArtwork(for: source)
        }
        // Pick up the persisted artworkTrackId values so tiles use the remembered
        // pick directly instead of rescanning.
        await reload()
    }

    /// One-time repair for sources saved before the list/collection naming fix:
    /// re-derive human-readable titles from the stored originalURL slug.
    func fixLegacySourceTitles() async {
        guard let existing = try? await store.allSources() else { return }
        for source in existing {
            guard let id = source.id else { continue }
            var newTitle: String?

            switch source.kind {
            case .iaList:
                if let raw = source.originalURL,
                   case .list(_, _, let slug)? = try? URLGrammar.parse(raw).get(),
                   let slug, !slug.isEmpty {
                    newTitle = SourceService.prettify(slug)
                }
            case .iaCollection:
                // Buggy rows stored the raw identifier as the title.
                if let idf = source.iaIdentifier, source.title == idf {
                    newTitle = SourceService.prettify(idf)
                }
            default:
                break
            }

            if let newTitle, !newTitle.isEmpty, newTitle != source.title {
                try? await store.updateSourceTitle(id: id, title: newTitle)
            }
        }
    }

    /// Switch to My Music and land on a scope from a Listen shelf's More action.
    func openMyMusic(_ route: MyMusicRoute) {
        pendingMyMusicRoute = route
        tab = .myMusic
    }

    /// Listen's Top 40 "More…": open Find on the full Creative Commons chart,
    /// All genres, no text query.
    func openFindCreativeCommons() {
        pendingFindCreativeCommons = true
        tab = .find
    }

    /// My Music's search button. There is one search, and it lives in Find.
    func openFindSearch() {
        pendingFindSearch = true
        tab = .find
    }

    func applySettingsToPlayer() {
        AudioPlayer.shared.remoteRowFreshener = { [weak self] row in
            guard let self else { return row }
            return await self.freshenedForPlayback(row)
        }
        AudioPlayer.shared.streamOnCellular = streamOnCellular
        AudioPlayer.shared.prefetchDepth = PrefetchDepthPolicy.clamp(prefetchDepth)
        AudioPlayer.shared.preferFLAC = preferFLAC
        AudioPlayer.shared.keepPlayingMixProvider = keepPlayingMixContinuation
        AudioPlayer.shared.keepPlayingEnabled = keepPlayingEnabled
        let lookup = artworkLookup
        Task { await ArtworkService.shared.setArtworkLookupEnabled(lookup) }
    }

    /// The catalog snapshot the UI needs to draw My Music. Kept separate from
    /// listening statistics and per-track BPM/key metadata so a large library's
    /// first usable screen is not held behind derived work.
    private struct LibraryCoreSnapshot: Sendable {
        var sources: [Source]
        var playlists: [Playlist]
        var tracks: [TrackRow]
        var recentlyPlayed: [TrackRow]
        var recentlyAdded: [TrackRow]
        var favoriteRows: [TrackRow]
        var favoriteIds: Set<Int64>
        var ambientArtistNames: Set<String>
        var ambientAlbumTitles: Set<String>
        var hasVisibleLibraryTracks: Bool
    }

    nonisolated private static func loadCoreSnapshot(
        store: LibraryStore
    ) async throws -> LibraryCoreSnapshot {
        async let sources = store.allSources()
        async let playlists = store.allPlaylists()
        async let tracks = store.allTrackRows()
        async let recentlyPlayed = store.recentlyPlayedRows()
        async let recentlyAdded = store.recentlyAddedRows()
        async let favoriteRows = store.favoriteRows()
        async let favoriteIds = store.favoriteTrackIds()

        let loadedTracks = try await tracks
        let ambientRows = loadedTracks.filter(AmbientLibraryPolicy.isAmbient)
        return try await LibraryCoreSnapshot(
            sources: sources,
            playlists: playlists,
            tracks: loadedTracks,
            recentlyPlayed: recentlyPlayed,
            recentlyAdded: recentlyAdded,
            favoriteRows: favoriteRows,
            favoriteIds: favoriteIds,
            ambientArtistNames: Set(ambientRows.compactMap {
                TrackArtistDisplayPolicy.artistName(for: $0)
            }),
            ambientAlbumTitles: Set(ambientRows.compactMap { $0.album?.title }),
            hasVisibleLibraryTracks: loadedTracks.contains { !AmbientLibraryPolicy.isAmbient($0) })
    }

    func reload() async {
        do {
            let core = try await Self.loadCoreSnapshot(store: store)
            sources = core.sources
            playlists = core.playlists
            allTracks = core.tracks
            libraryRevision &+= 1
            recentlyPlayed = core.recentlyPlayed
            recentlyAdded = core.recentlyAdded
            favoriteRows = core.favoriteRows
            favoriteIds = core.favoriteIds
            ambientArtistNames = core.ambientArtistNames
            ambientAlbumTitles = core.ambientAlbumTitles
            hasVisibleLibraryTracks = core.hasVisibleLibraryTracks
            // The catalog is usable now. Derived metadata below must not hold
            // My Music behind a full-screen Loading state on large libraries.
            libraryLoadError = nil
            didLoadLibraryOnce = true
            WidgetSnapshotPublisher.publish(appState: self, player: AudioPlayer.shared)
            await loadDerivedData(for: core.tracks)
        } catch {
            AppLogger.app.error("Reload failed: \(error.localizedDescription, privacy: .public)")
            libraryLoadError = error.localizedDescription
            didLoadLibraryOnce = true
        }
    }

    /// Listening history and DJ metadata are independent of the catalog's
    /// first paint. Build them off-main, then publish once.
    private func loadDerivedData(for tracks: [TrackRow]) async {
        let ids = tracks.map(\.id)
        let (info, events) = await Self.loadDerivedSnapshot(store: store, trackIds: ids)
        musicalInfo = info
        musicalInfoRevision &+= 1

        let derived = await Task.detached(priority: .utility) {
            let now = Date()
            let calendar = Calendar.current
            return (
                ListeningStats.summarize(events: events, tracks: tracks, rankLimit: 20),
                ListeningStats.lastSevenDays(events: events, tracks: tracks),
                Self.computeListenTopTracks(events: events, tracks: tracks,
                                     calendar: calendar, now: now),
                Self.computeListenTopArtists(events: events, tracks: tracks,
                                      calendar: calendar, now: now),
                Self.computeListenTopAlbums(events: events, tracks: tracks,
                                     calendar: calendar, now: now)
            )
        }.value
        listeningStats = derived.0
        weeklyListening = derived.1
        listenTopTracks = derived.2
        listenTopArtists = derived.3
        listenTopAlbums = derived.4
        WidgetSnapshotPublisher.publish(appState: self, player: AudioPlayer.shared)
    }

    /// Rankings for Listen's picker. Ambient loops and podcast episodes are
    /// not "songs"; rank extra rows before filtering so a handful of ambient
    /// plays cannot leave the top-10 list short.
    nonisolated private static func computeListenTopTracks(
        events: [PlayEvent], tracks: [TrackRow], calendar: Calendar, now: Date
    ) -> [ListeningPeriod: [ListeningStats.TrackRank]] {
        var result: [ListeningPeriod: [ListeningStats.TrackRank]] = [:]
        for period in ListeningPeriod.allCases {
            let ranked = ListeningStats.topTracks(
                events: events, tracks: tracks,
                since: period.start(calendar: calendar, now: now), limit: 40)
            result[period] = Array(
                ranked.lazy
                    .filter {
                        !AmbientLibraryPolicy.isAmbient($0.row)
                            && !AmbientLibraryPolicy.isPodcast($0.row)
                    }
                    .prefix(10))
        }
        return result
    }

    /// Period-scoped artist ranking for Listening Stats' period picker.
    /// Ambient loops and podcast episodes are removed before ranking so they
    /// can never surface as a "Top Artist" through a representative row.
    nonisolated private static func computeListenTopArtists(
        events: [PlayEvent], tracks: [TrackRow], calendar: Calendar, now: Date
    ) -> [ListeningPeriod: [ListeningStats.NameRank]] {
        let eligible = tracks.filter {
            !AmbientLibraryPolicy.isAmbient($0) && !AmbientLibraryPolicy.isPodcast($0)
        }
        var result: [ListeningPeriod: [ListeningStats.NameRank]] = [:]
        for period in ListeningPeriod.allCases {
            let ranked = ListeningStats.topArtists(
                events: events, tracks: eligible,
                since: period.start(calendar: calendar, now: now), limit: 10)
            result[period] = ranked
        }
        return result
    }

    /// Period-scoped album ranking for Listening Stats' period picker.
    nonisolated private static func computeListenTopAlbums(
        events: [PlayEvent], tracks: [TrackRow], calendar: Calendar, now: Date
    ) -> [ListeningPeriod: [ListeningStats.NameRank]] {
        let eligible = tracks.filter {
            !AmbientLibraryPolicy.isAmbient($0) && !AmbientLibraryPolicy.isPodcast($0)
        }
        var result: [ListeningPeriod: [ListeningStats.NameRank]] = [:]
        for period in ListeningPeriod.allCases {
            let ranked = ListeningStats.topAlbums(
                events: events, tracks: eligible,
                since: period.start(calendar: calendar, now: now), limit: 10)
            result[period] = ranked
        }
        return result
    }

    nonisolated private static func loadDerivedSnapshot(
        store: LibraryStore,
        trackIds: [Int64]
    ) async -> ([Int64: DJLoadTrackInfo], [PlayEvent]) {
        async let info = (try? await store.djLoadTrackInfo(trackIds: trackIds)) ?? [:]
        async let events = (try? await store.allPlayEvents()) ?? []
        return await (info, events)
    }

    /// Jump Back In is a projection of play_history. Refresh it as soon as a
    /// play is credited, rather than waiting for the next full catalog reload.
    func refreshRecentlyPlayed() async {
        recentlyPlayed = (try? await store.recentlyPlayedRows()) ?? recentlyPlayed
        WidgetSnapshotPublisher.publish(appState: self, player: AudioPlayer.shared)
    }

    /// Recomputes the all-time and rolling-seven-day listening summaries from
    /// play_history. A play's listenedSeconds grows while the track is playing
    /// (not just when the row is first inserted), so Listen must not wait for
    /// the next full catalog reload to show the time.
    func refreshListeningStats() async {
        let tracks = allTracks
        guard !tracks.isEmpty else {
            listeningStats = .empty
            weeklyListening = .empty
            listenTopTracks = [:]
            listenTopArtists = [:]
            listenTopAlbums = [:]
            return
        }
        let events = (try? await store.allPlayEvents()) ?? []
        let derived = await Task.detached(priority: .utility) {
            let now = Date()
            let calendar = Calendar.current
            return (
                ListeningStats.summarize(events: events, tracks: tracks, rankLimit: 20),
                ListeningStats.lastSevenDays(events: events, tracks: tracks),
                Self.computeListenTopTracks(events: events, tracks: tracks,
                                     calendar: calendar, now: now),
                Self.computeListenTopArtists(events: events, tracks: tracks,
                                      calendar: calendar, now: now),
                Self.computeListenTopAlbums(events: events, tracks: tracks,
                                     calendar: calendar, now: now)
            )
        }.value
        listeningStats = derived.0
        weeklyListening = derived.1
        listenTopTracks = derived.2
        listenTopArtists = derived.3
        listenTopAlbums = derived.4
        WidgetSnapshotPublisher.publish(appState: self, player: AudioPlayer.shared)
    }

    /// Listen's "Recommended for you" rows: one musical pick per analysed top
    /// song, with every song currently visible in the top-10 list, the durable
    /// never-recommend blocklist, ambient loops and podcasts excluded. Returns
    /// empty when nothing analysed can be matched; the caller then shows the
    /// current Creative Commons chart.
    func listenRecommendations(
        anchors: [Int64], excluding: Set<Int64>, limit: Int = 10
    ) async -> [TrackRow] {
        guard !anchors.isEmpty, limit > 0 else { return [] }
        var excluded = excluding
        if let blocked = try? await store.excludedTrackIDs() {
            excluded.formUnion(blocked)
        }
        let result = await keepPlayingMixContinuation.recommendations(
            anchors: anchors, excluding: excluded, limit: limit)
        var rows: [TrackRow] = []
        var seen: Set<Int64> = []
        for id in result.trackIDs where rows.count < limit {
            guard !seen.contains(id), let row = try? await store.trackRow(id: id) else { continue }
            guard !AmbientLibraryPolicy.isAmbient(row),
                  !AmbientLibraryPolicy.isPodcast(row) else { continue }
            seen.insert(id)
            rows.append(row)
        }
        return rows
    }

    /// Refresh only the derived BPM/key projection after the discovery worker
    /// commits a completed analysis. A full catalog reload here would rebuild
    /// every library array and make My Music visibly stutter on large catalogs.
    func refreshMusicalInfo() async {
        let ids = allTracks.map(\.id)
        guard !ids.isEmpty else {
            if !musicalInfo.isEmpty { musicalInfo = [:] }
            musicalInfoRevision &+= 1
            return
        }
        guard let updated = try? await store.djLoadTrackInfo(trackIds: ids),
              updated != musicalInfo else { return }
        musicalInfo = updated
        musicalInfoRevision &+= 1
    }

    func runSearch() async {
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else {
            searchResults = []
            unifiedSearchResults = []
            return
        }
        searchResults = (try? await store.search(searchText)) ?? []
        await refreshLocalUnifiedResults(for: searchText)
        libraryRevision &+= 1
    }

    /// The full search used by Find: local catalog rows plus every
    /// configured provider that exposes a search API. Debouncing belongs to the
    /// calling view; this method is safe to call repeatedly because a stale
    /// response can never overwrite a newer query.
    func runUnifiedSearch() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        unifiedSearchGeneration &+= 1
        let generation = unifiedSearchGeneration
        guard !query.isEmpty else {
            searchResults = []
            unifiedSearchResults = []
            remoteSearchReport = RemoteSearchReport()
            isUnifiedSearching = false
            return
        }

        // Never show a previous query's rows under a new query while the
        // debounced local/remote work is in flight.
        unifiedSearchResults = []
        remoteSearchReport = RemoteSearchReport()
        isUnifiedSearching = true

        async let local: Void = refreshLocalUnifiedResults(for: query)
        let remote = await searchRemoteLibraries(query: query)
        await local
        guard generation == unifiedSearchGeneration,
              searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        remoteSearchReport = remote.report
        unifiedSearchResults = mergedResults(local: unifiedSearchResults,
                                             remote: remote.results)
        isUnifiedSearching = false
    }

    /// Search only the local catalog (used when BPM/key/energy filters change,
    /// so a slider adjustment never re-hits every remote server).
    func refreshLocalUnifiedResults(for rawQuery: String) async {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let matched = (try? await store.search(query)) ?? []
        let all = allTracks
        let local = await Task.detached(priority: .userInitiated) {
            UnifiedSearchBuilder.localResults(query: query, matchedTracks: matched, allTracks: all)
        }.value
        guard searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        unifiedSearchResults = mergedResults(local: local,
                                             remote: unifiedSearchResults.filter {
                                                 $0.remoteHit != nil
                                             })
    }

    private func searchRemoteLibraries(query: String) async -> (results: [UnifiedSearchResult], report: RemoteSearchReport) {
        let candidates = sources.filter {
            RemoteSearchPolicy.searchableSourceKinds.contains($0.kind)
        }
        guard !candidates.isEmpty else { return ([], RemoteSearchReport()) }

        isUnifiedSearching = true
        var providers: [(Source, any RemoteSearchProviding)] = []
        // A provider that cannot even be constructed (missing credentials,
        // malformed URL) is a failed library too. Silently skipping it was
        // the other half of "everything looks green but nothing was searched".
        var entries: [RemoteSearchReport.Entry] = []
        for source in candidates {
            do {
                let provider = try remoteProvider(for: source)
                guard let searchProvider = provider as? any RemoteSearchProviding else { continue }
                providers.append((source, searchProvider))
            } catch {
                entries.append(.init(source: source, status: .failed(
                    RemoteSearchFailure(source: source, error: error))))
            }
        }
        guard !providers.isEmpty else {
            isUnifiedSearching = false
            return ([], RemoteSearchReport(entries: entries))
        }

        let outcomes = await withTaskGroup(
            of: (Source, JellyfinDemoSession.Outcome, RemoteSearchFailure?).self,
            returning: [(Source, JellyfinDemoSession.Outcome, RemoteSearchFailure?)].self
        ) { group in
            for (source, provider) in providers {
                group.addTask {
                    do {
                        let outcome = try await Self.searchWithTimeout(
                            source: source, provider: provider, query: query, limit: 24)
                        return (source, outcome, nil)
                    } catch {
                        return (source, .init(hits: [], signedInAgain: false),
                                RemoteSearchFailure(source: source, error: error))
                    }
                }
            }
            var collected: [(Source, JellyfinDemoSession.Outcome, RemoteSearchFailure?)] = []
            for await outcome in group { collected.append(outcome) }
            return collected
        }

        var rawHits: [(Source, RemoteSearchHit)] = []
        for (source, outcome, failure) in outcomes {
            let status: RemoteSearchReport.Status
            if let failure {
                status = .failed(failure)
            } else {
                status = .searched(results: outcome.hits.count, signedInAgain: outcome.signedInAgain)
            }
            entries.append(.init(source: source, status: status))
            rawHits.append(contentsOf: outcome.hits.map { (source, $0) })
        }
        let report = RemoteSearchReport(entries: entries)
        guard !rawHits.isEmpty else { return ([], report) }

        var excludedByKind: [SourceKind: Set<String>] = [:]
        var existingByKind: [SourceKind: Set<String>] = [:]
        for kind in Set(rawHits.map { $0.0.kind }) {
            let ids = rawHits.filter { $0.0.kind == kind }.map { $0.1.id }
            excludedByKind[kind] = (try? await store.excludedRemoteNodeIDs(sourceKind: kind)) ?? []
            existingByKind[kind] = (try? await store.remoteNodeIDsInLibrary(
                sourceKind: kind, nodeIDs: ids)) ?? []
        }

        var results: [UnifiedSearchResult] = []
        for (source, hit) in rawHits {
            if excludedByKind[source.kind]?.contains(hit.id) == true { continue }
            let kind: UnifiedSearchResult.Kind
            switch hit.kind {
            case .song: kind = .song
            case .artist: kind = .artist
            case .album: kind = .album
            case .folder: kind = .folder
            }
            let kindLabel: String
            switch kind {
            case .song: kindLabel = String(localized: "Song")
            case .artist: kindLabel = String(localized: "Artist")
            case .album: kindLabel = String(localized: "Album")
            case .folder: kindLabel = String(localized: "Folder")
            }
            let detail = hit.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = [kindLabel, source.title, detail]
                .compactMap { $0?.isEmpty == false ? $0 : nil }
                .joined(separator: " · ")
            results.append(UnifiedSearchResult(
                id: "remote:\(source.id ?? -1):\(hit.id)",
                kind: kind,
                title: hit.title,
                subtitle: subtitle,
                remoteHit: hit,
                remoteSource: source,
                isInLibrary: existingByKind[source.kind]?.contains(hit.id) == true))
        }
        return (results, report)
    }

    private func mergedResults(local: [UnifiedSearchResult],
                               remote: [UnifiedSearchResult]) -> [UnifiedSearchResult] {
        let localOnly = local.filter { $0.remoteHit == nil }
        let remoteOnly = remote.filter { $0.remoteHit != nil }
        return localOnly + remoteOnly
    }

    nonisolated private static func searchWithTimeout(
        source: Source,
        provider: any RemoteSearchProviding,
        query: String,
        limit: Int
    ) async throws -> JellyfinDemoSession.Outcome {
        try await withThrowingTaskGroup(of: JellyfinDemoSession.Outcome.self) { group in
            group.addTask {
                try await JellyfinDemoSession.search(
                    source: source, provider: provider, query: query, limit: limit)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(6))
                throw URLError(.timedOut)
            }
            guard let first = try await group.next() else { throw CancellationError() }
            group.cancelAll()
            return first
        }
    }

    /// Persist a Find row's "Not interested" choice with enough display
    /// metadata to make the Settings blocklist readable and editable.
    func excludeFromFind(source: Source, node: RemoteNode,
                         title: String, artist: String? = nil,
                         album: String? = nil, artworkURL: String? = nil) async {
        try? await store.excludeFromRecommendations(
            sourceKind: source.kind,
            remoteNodeID: node.id,
            reason: "notInterested",
            displayTitle: title,
            displayArtist: artist,
            displayAlbum: album,
            sourceTitle: source.title,
            artworkURL: artworkURL)
        unifiedSearchResults.removeAll { result in
            result.remoteSource?.id == source.id && result.remoteHit?.id == node.id
        }
    }

    func removeRecommendationExclusion(_ exclusion: RecommendationExclusion) async {
        try? await store.removeRecommendationExclusion(
            sourceKind: exclusion.sourceKind, remoteNodeID: exclusion.remoteNodeID)
    }

    func clearRecommendationExclusions() async {
        try? await store.clearRecommendationExclusions()
    }

    func tracks(for source: Source) async -> [TrackRow] {
        guard let id = source.id else { return [] }
        return (try? await store.tracks(forSource: id)) ?? []
    }
}

extension Notification.Name {
    static let tonearmMusicalMetadataDidChange = Notification.Name(
        "tonearm.musicalMetadataDidChange")
}

