#if !os(watchOS)
import Foundation
import AVFoundation
import ParsoAudioStreaming
import Combine
import Network

@MainActor
public final class AudioPlayer: ObservableObject {
    public static let shared = AudioPlayer()

    /// Canonical queue state: one entry per slot with a stable occurrence identity and an origin.
    @Published public internal(set) var queueEntries: [PlaybackQueueEntry] = []
    /// Read-only compatibility projection of `queueEntries` (setter is for internal/test use).
    public internal(set) var queue: [TrackRow] {
        get { queueEntries.map(\.row) }
        set { setQueueRows(newValue) }
    }
    /// One stable identity per queue slot, parallel to `queue`. Survives reorder and delete;
    /// the same track queued twice has two identities.
    public var queueOccurrences: [QueueOccurrenceID] { queueEntries.map(\.id) }
    @Published public internal(set) var index: Int = 0
    @Published public internal(set) var isPlaying = false
    @Published public internal(set) var isStalled = false
    /// Bumped only when Tonearm playback genuinely starts — an explicit
    /// `play`/`resume`/toggle, a loaded item starting, ambient playback, or a
    /// crossfade continuation. It is deliberately *not* derived from raw
    /// `isPlaying`/`timeControlStatus` transitions: AVPlayer KVO can publish a
    /// stale `.playing` after `pausePlayback()`, and other in-app engines
    /// (Apple Music) must not interpret that transient as Tonearm taking the
    /// session back.
    @Published public internal(set) var playbackStartGeneration = 0
    /// Elapsed time and duration live in a separate observable object so a
    /// twice-a-second playback tick cannot invalidate every view that observes
    /// the player. Progress UI observes `playbackClock` directly; everything
    /// else still reads these values through the player.
    public let playbackClock = PlaybackClock()
    public internal(set) var currentTime: Double {
        get { playbackClock.currentTime }
        set { playbackClock.currentTime = newValue }
    }
    public internal(set) var duration: Double {
        get { playbackClock.duration }
        set { playbackClock.duration = newValue }
    }
    @Published public var shuffle = false {
        didSet {
            guard shuffle != oldValue else { return }
            if shuffle {
                applyShuffle()
            } else {
                restoreShuffle()
            }
        }
    }
    @Published public var repeatMode: RepeatMode = .off
    /// The user's output level for this player, 0...1 — set from the Mac volume menu commands and
    /// the watch Crown (watch redesign §6.1). Crossfades scale their gains by it, so a fade never
    /// jumps back to full volume.
    @Published public internal(set) var outputLevel: Float = 1
    /// "Keep Playing" (main-library path only — DJ decks stay fully manual):
    /// when the manually-built queue is about to run out, extend it with more
    /// tracks instead of stopping. On by default. Turning it off removes any
    /// not-yet-played auto-added tail (`removeUnplayedKeepPlayingTracks`).
    @Published public var keepPlayingEnabled = true {
        didSet {
            guard keepPlayingEnabled != oldValue else { return }
            if !keepPlayingEnabled {
                resetKeepPlayingBoundary()
                keepPlayingExtensionTask?.cancel()
                keepPlayingExtensionTask = nil
                keepPlayingExtensionInFlight = false
                removeUnplayedKeepPlayingTracks()
            } else if keepPlayingAutoExtendsOnEnable {
                // Turning Keep Playing on is an explicit request to fill the
                // queue now. Previously only the off branch did anything, so
                // toggling it on near the end of a queue waited for a track
                // change (or an app restart) before the tail appeared. Clear
                // the per-position attempt guard as well: a previous failed
                // attempt at this same index must not suppress this one.
                resetKeepPlayingBoundary()
                keepPlayingLastExtensionAttemptIndex = nil
                maybeExtendKeepPlayingQueue()
            }
        }
    }

    /// Production behavior: enabling Keep Playing fills the current queue
    /// immediately. Tests that set up a queue first and then explicitly call
    /// `extendKeepPlayingQueueForTesting()` disable this seam so the didSet
    /// cannot race their hand-driven extension.
    var keepPlayingAutoExtendsOnEnable = true
    /// Fallback shuffle order; injectable so tests are deterministic.
    var keepPlayingFallbackOrder: ([TrackRow]) -> [TrackRow] = { $0.shuffled() }
    /// Internal diagnostics only: the last extension had to relax album/artist diversity.
    var keepPlayingLastPlanRelaxedAlbum = false
    var keepPlayingLastPlanRelaxedArtist = false
    /// The core track ids of every track Keep Playing has appended to the
    /// current queue (played or not) — what lets the queue UI mark them as
    /// "Extended by Keep Playing" instead of a track the user chose.
    @Published public internal(set) var keepPlayingAutoAddedTrackIDs: Set<Int64> = []
    /// True when the most recent Keep Playing extension had to fall back to a
    /// shuffle-continue rather
    /// than a real similarity pick — surfaced in the UI per CLAUDE.md
    /// "no silent/magic background work": a substituted behavior is never
    /// silent.
    @Published public internal(set) var keepPlayingLastExtensionWasFallback = false
    /// Why the last fallback happened, `nil` when the last extension was a
    /// real BPM/key/energy pick (or nothing has extended yet this session).
    @Published public internal(set) var keepPlayingFallbackReason: KeepPlayingFallbackReason?
    /// Keep Playing's endless-mix continuation (Discovery's mix planner); nil until Discovery is up.
    public var keepPlayingMixProvider: (any KeepPlayingMixProviding)?
    /// Every track that has actually started playing during the current
    /// continuous-play session (most recent last), oldest-first. Reset by a
    /// fresh `play(tracks:startAt:)`. Keep Playing never re-suggests a track
    /// already in here, and the immediately-preceding entry is the
    /// "just-played track" it must never repeat.
    var keepPlayingHistory: [Int64] = []
    var keepPlayingExtensionInFlight = false
    /// Credits only elapsed playback, not the track's full duration, and
    /// records a play once the session has been heard long enough.
    var listeningHistorySession: ListeningHistorySession?
    /// The play_history row created for the current session. As playback
    /// continues, the row's listenedSeconds is updated in place so listening
    /// time reflects what was actually heard instead of the first tick.
    var listeningHistoryPlayEventID: Int64?
    /// Highest cumulative credit already written for this session's row.
    var listeningHistoryPersistedSeconds: TimeInterval = 0
    /// Serializes writes so a background update can never overtake the insert
    /// that creates the row (which would lose the event ID).
    var listeningHistoryWriteInFlight = false
    var listeningHistoryPendingPersist = false
    /// Distinguishes a session from the next track when an older write lands.
    var listeningHistorySessionToken = UUID()
    /// Real report: "Keep Playing is on, but after a queue's matches finish,
    /// I get dead air — nothing in the queue." Root cause: `next()`
    /// below permanently pauses when the queue is exhausted, with no path
    /// back to playing once the in-flight extension (`maybeExtendKeepPlaying
    /// Queue`, triggered when 1-2 tracks remain) finishes appending rows —
    /// `finishKeepPlayingExtension` only mutates `queue`, it never resumes.
    /// An extension can still be running when the last track ends. Set only
    /// when
    /// `next()` pauses specifically because it ran out of queue while an
    /// extension was still in flight; `finishKeepPlayingExtension` checks it
    /// to resume automatically once real tracks land, instead of leaving
    /// them queued-but-silent.
    var keepPlayingBoundaryState: KeepPlayingBoundaryState = .idle
    /// Bumped whenever the queue/session is replaced, Keep Playing is
    /// disabled, or the wait is cancelled, so a completion computed for an
    /// older boundary can never resume (or exhaust) a newer one.
    var keepPlayingBoundaryGeneration = 0
    /// The queue `index` Keep Playing last attempted an extension from, so a
    /// second `loadCurrent` for the same index (no queue-shape change) never
    /// double-fires the lookup.
    var keepPlayingLastExtensionAttemptIndex: Int?
    /// Handle to the in-flight extension lookup, so a fresh `play(tracks:)`
    /// or a test teardown can cancel it outright instead of leaving a
    /// detached `Task` free to mutate `queue`/`keepPlayingAutoAddedTrackIDs`
    /// well after the state it was computed for is gone — `AudioPlayer` is
    /// a process-wide singleton, so an uncancelled extension from one
    /// session (or one test) can otherwise resolve during a later,
    /// unrelated one. `performKeepPlayingExtension` checks
    /// `Task.isCancelled` before doing anything observable.
    var keepPlayingExtensionTask: Task<Void, Never>?
    var catalogPlaybackURLResolver = CatalogPlaybackURLResolver.live()
    var catalogPlaybackLoadTask: Task<Void, Never>?
    /// Async Ogg-Opus download/remux before playback; separate from the catalog
    /// resolve task so either one can be superseded independently.
    var opusPreparationTask: Task<Void, Never>?
    /// Re-resolves a provider-backed remote row (fresh URL + auth headers) just before it loads.
    /// Installed by the app layer, which owns the providers and credentials. `public` — the app
    /// layer (`AppState.applySettingsToPlayer()`, in `Sources/App`) is outside this module and
    /// assigns it directly.
    public var remoteRowFreshener: (@MainActor (TrackRow) async -> TrackRow)?
    var catalogPlaybackLoadGeneration = 0
    /// Autoplay intent of the pending Jamendo resolve; an explicit pause demotes it so a late
    /// result loads the item without starting playback.
    var catalogPlaybackAutoplay = false
    /// The ordinary Jamendo load in flight or on the player; scopes the one-time stale-link retry.
    var ordinaryJamendoLoad: OrdinaryJamendoLoad?
    /// Test seam: replaces `buildItem(for:)` inside the ordinary load path.
    var ordinaryBuildItemHook: ((Asset) -> (item: AVPlayerItem, loader: CachingResourceLoader?)?)?
    /// Consecutive entries skipped for being flatly unplayable (unsupported asset / a nil
    /// `buildItem` result) without ever confirming real progress. Bounds `skipUnplayableEntry`'s
    /// `next()` recursion — see its doc comment.
    var unplayableSkipCount = 0
    /// True while the current queue occurrence is doing an async provider
    /// resolve (Jamendo stream refresh or cloud-drive fresh URL) before
    /// AVFoundation has an item. Rows use it to show immediate startup
    /// feedback instead of looking like the tap did nothing.
    @Published public internal(set) var isLoadingCurrentTrack = false
    /// Cache-glyph state is split out for the same reason as the playback
    /// clock: the 0.5 s observer refreshes it, and views that only show the
    /// quality chip / buffer fill should not invalidate the whole Now Playing
    /// screen (or its menu host) when a remote download advances.
    public let cacheProgress = PlaybackCacheProgress()
    public internal(set) var cacheState: CacheGlyphState {
        get { cacheProgress.cacheState }
        set { cacheProgress.cacheState = newValue }
    }
    public internal(set) var cachePercent: Int {
        get { cacheProgress.cachePercent }
        set { cacheProgress.cachePercent = newValue }
    }
    public internal(set) var cachedFraction: Double {
        get { cacheProgress.cachedFraction }
        set { cacheProgress.cachedFraction = newValue }
    }
    @Published public internal(set) var isAmbient = false
    @Published public internal(set) var ambientChannelId: String?
    @Published public internal(set) var pathIsExpensive = false
    @Published public var networkSkipMessage: String?
    /// A blocking, explicit explanation for a queue item that could not play
    /// (Apple Music removed/subscription-lapsed, or any other engine failure).
    /// The root shell presents it as an alert; the queue position never moves
    /// silently past an attempted item.
    @Published public var playbackNotice: PlaybackNotice?
    @Published public var queueSource: QueueSource = .none

    /// The MusicKit engine seam, installed by the app at launch. Core queue
    /// logic never imports MusicKit.
    public weak var appleMusicEngine: (any AppleMusicPlaybackEngine)?
    /// True while the current Apple Music row has not been resolved/started.
    /// A paused restore leaves this true and never touches MusicKit.
    var appleMusicNeedsLoad = false
    /// The song id MusicKit currently has prepared, nil when no Apple Music
    /// engine owns the current item.
    var appleMusicLoadedSongID: String?
    var appleMusicLoadTask: Task<Void, Never>?

    public var streamOnCellular = true
    public var prefetchDepth = 2
    /// Keep Playing's library access; tests inject `.empty` so concurrent
    /// suites cannot see each other's tracks.
    public var keepPlayingLibrary = KeepPlayingLibrary.live
    /// Test seam for the "already fully cached" gate. Production reads the real
    /// sparse cache; tests can avoid touching the shared on-disk cache.
    var cachedPlaybackURL: (URL) -> URL? = { AudioCache.playableCompleteBlobURL(for: $0) }
    /// Test seam: record the prefetched URL without creating a real
    /// `CachingResourceLoader`/URLSession. Production keeps this `true`.
    var prefetchLoaderEnabled = true
    public var preferFLAC = false
    public var replayGainMode: ReplayGain.Mode = .track
    public var replayGainPreampDB: Double = 0
    public var replayGainPreventClipping = true
    /// Default is a real, audible blend, not off — with Smart Transitions gone this plain
    /// AVPlayer crossfade is now the only track-to-track transition, so a Spotify-style
    /// seamless blend has to be what every queue ships with, not something a setting has to
    /// discover first. Gapless-album continuity (`CrossfadeCurve.suppressesForGaplessAlbum`)
    /// already suppresses it for consecutive tracks on the same album.
    public var crossfadeSeconds: Double = 3 {
        didSet {
            if normalizedCrossfadeSeconds == 0 {
                cancelCrossfade(resetVolume: true)
            }
        }
    }
    public var crossfadeCurve: CrossfadeCurve = .equalPower
    public var sleepAtEndOfTrack = false
    @Published public internal(set) var sleepTimerEndsAt: Date?

    var player: any PlayerEngine
    var loopPlayer: AVQueuePlayer?
    var audioLooper: AVPlayerLooper?
    var timeObserver: Any?
    var itemEndObserver: NSObjectProtocol?
    var timeControlCancellable: AnyCancellable?
    var itemStatusCancellable: AnyCancellable?
    var localResolver = LocalAssetResolver.live
    var localReadinessTask: Task<Void, Never>?
    var localReadinessTimeout: Duration = .seconds(10)
    /// Set by `buildItem(for:)` when a local asset could not be opened.
    var lastLocalFailure: LocalMediaFailure?
    var restoreTask: Task<QueueRestoreOutcome, Never>?
    /// The playback intent of the persisted snapshot that supplied the current
    /// queue, until any real Tonearm start clears it. `AppState.bootstrap`
    /// restores the queue before a Bluetooth/remote command can arrive, so
    /// checking only "queue is empty" would miss a cold-launch paused snapshot.
    var restoredQueueWasPlaying: Bool?
    /// Captured when an audio interruption begins so the matching `.ended`
    /// event can honor the system's `shouldResume` hint only if the user was
    /// actually listening when the interruption started.
    var wasPlayingWhenInterruptionBegan = false
    var isRestoring = false
    /// A restore-time seek target, bound to the exact queue occurrence it was recorded for.
    /// Architecture-review finding: this used to be a bare `Double?` with no occurrence attached,
    /// so if the restored track hadn't converged on it yet (e.g. its Jamendo resolve was still
    /// pending) and the user loaded a DIFFERENT track before it did, the stale target kept getting
    /// reapplied — every tick showed that target as `currentTime` and re-seeked the new item to
    /// it, which, if the target exceeded the new track's length, could end it immediately. Now it
    /// is only ever honored while it still describes the occurrence currently loaded.
    var pendingRestoreSeek: (occurrence: QueueOccurrenceID, seconds: Double)?
    /// Injectable persistence funnel: tests can swap in fakes/spies.
    public var persistor = PlaybackPositionPersistor()
    /// Local-only App Store review prompt cadence. Tests inject an in-memory
    /// prompt so no suite writes the real preferences domain.
    var appReviewPrompt = AppReviewPrompt.shared
    var loaders: [CachingResourceLoader] = []
    let loaderQueue = DispatchQueue(label: "guru.parso.tonearm.loaders")
    var stallModel = StallModel()
    /// Gives an auto-playing item a bounded window to confirm real progress before treating it as
    /// stalled (`watchStallProgress`/`StallModel.evaluateStall`). Cancelled on any new load or on
    /// an explicit pause/stop, so a stale check can never skip or stop playback the user already
    /// moved on from.
    var stallWatchTask: Task<Void, Never>?
    var stallEvaluationTimeout: Duration = .seconds(12)
    /// Window for remote (non-file) items, which can legitimately take much longer to start.
    var remoteStallEvaluationTimeout: Duration = .seconds(60)
    var prefetchedURLs: [Int64: URL] = [:]
    /// Active prefetch loaders keyed by track id, so skipping a track can cancel
    /// its in-flight fetch (T3.5).
    var prefetchLoaders: [Int64: CachingResourceLoader] = [:]
    /// In-flight `remoteRowFreshener` calls for an upcoming prefetch, keyed by track id — lets a
    /// track that drops out of the prefetch window cancel its freshen just like a loader, and
    /// keeps a second `prefetchNext()` tick from starting a duplicate freshen for the same track
    /// while the first is still resolving.
    var prefetchFreshenTasks: [Int64: Task<Void, Never>] = [:]
    let retryPolicy = RetryPolicy()
    var unshuffledQueue: [PlaybackQueueEntry] = []
    /// Near-gapless (T2.5): the next queue item, preloaded (with its cache/EQ
    /// attached) so the boundary swap is seamless rather than a fresh teardown.
    var preloadedNextItem: AVPlayerItem?
    var preloadedNextTrackId: Int64?
    var preloadedNextLoader: CachingResourceLoader?
    /// In-flight `remoteRowFreshener` call for the item `preloadNextItem()` is about to build —
    /// cancelled by `dropPreloadedNext()`/a newer `preloadNextItem()` call the same way a
    /// prefetch loader is.
    var preloadFreshenTask: Task<Void, Never>?
    var loadedSourceSampleRate: Double = 0
    var crossfadePlayer: (any PlayerEngine)?
    var crossfadeNextTrackId: Int64?
    var crossfadeNextIndex: Int?
    var crossfadeNextLoader: CachingResourceLoader?
    var crossfadeCompletionInFlight = false
    var transitionStartedForCurrentEdge = false
    /// Runs updateCrossfade 20 times a second while a plain crossfade is armed, so the volume
    /// ramps in small steps (the 0.5 s time observer alone was steppy).
    var transitionTicker: Task<Void, Never>?
    /// Outgoing item time at which a late incoming start happened; its gain fades in from there.
    var transitionLateStartPosition: Double?
    /// EQ (T4.1): a single tap engine shared across items; reattached to the
    /// preloaded next item so EQ survives near-gapless swaps.
    var eqTap: EQAudioTap?
    let pathMonitor: any NetworkPathMonitoring
    /// Builds the incoming player for a crossfade. Production gets a real
    /// `AVPlayer`; tests get a deterministic fake so no crossfade test needs a
    /// real player.
    let makeCrossfadePlayer: (AVPlayerItem?) -> any PlayerEngine
    /// Whether the network path is currently usable (for pre-playback preparation gates).
    public var isNetworkAvailable: Bool { pathMonitor.isAvailable }
    let pathMonitorQueue = DispatchQueue(label: "guru.parso.tonearm.network")
    var sleepTimerTask: Task<Void, Never>?

    /// The platform seam. Defaults to a no-op so the queue/shuffle/repeat logic is
    /// host-testable; the app installs `SystemPlaybackBridge` via
    /// `attachPlatformBridge(_:)` at launch.
    var bridge: PlaybackPlatformBridge = NoopPlaybackBridge()

    /// The observed playback truth: playing AND not stalled/buffering. Drives
    /// advancing playback surfaces so they freeze at the real position during
    /// stalls, interruptions, and pauses.
    public var isAdvancing: Bool { isPlaying && !isStalled }

    /// True when the unified queue's current item must be rendered by MusicKit
    /// rather than the local AVPlayer stack.
    public var currentIsAppleMusic: Bool {
        guard !isAmbient, queueEntries.indices.contains(index) else { return false }
        return queueEntries[index].row.isAppleMusic
    }

    /// O(1). This used to go through the `queue` projection, which maps every
    /// `PlaybackQueueEntry` to a `TrackRow`; the 0.5 s observer calls it
    /// several times per tick, so a long queue meant thousands of row copies
    /// per second even when no view was involved.
    public var currentTrack: TrackRow? {
        if isAmbient, let channelId = ambientChannelId {
            return BuiltInContentProvider.allTrackRows.first {
                $0.asset?.relPath?.contains(channelId) == true
            } ?? queueEntries.first?.row
        }
        guard queueEntries.indices.contains(index) else { return nil }
        return queueEntries[index].row
    }

    public var upNextTracks: [TrackRow] {
        if isAmbient { return [] }
        guard index < queue.count - 1 else { return [] }
        return Array(queue.dropFirst(index + 1))
    }

    /// Internal, not `private`: visible to `@testable import TonearmCore` so
    /// tests can construct an isolated instance instead of sharing `.shared`.
    /// Not `public` — construction stays confined to this package and its
    /// tests, not external API. `player`/`pathMonitor` default to the real
    /// production path; tests that don't need genuine `AVPlayer`/`NWPathMonitor`
    /// behavior can inject lightweight fakes instead (see `AudioPlayer.makeForTesting()`).
    init(
        player: any PlayerEngine = AVPlayer(),
        pathMonitor: any NetworkPathMonitoring = RealNetworkPathMonitor(),
        makeCrossfadePlayer: @escaping (AVPlayerItem?) -> any PlayerEngine = { AVPlayer(playerItem: $0) }
    ) {
        self.player = player
        self.pathMonitor = pathMonitor
        self.makeCrossfadePlayer = makeCrossfadePlayer
        addPeriodicObserver()
        observeTimeControlStatus()
        observeNetworkPath()
    }

    /// `pathMonitor.start(queue:)` keeps its underlying OS-level dispatch source running until
    /// explicitly cancelled — it is not released just because this object's reference count hits
    /// zero. Harmless for the single, process-lifetime `.shared` instance, but every test now
    /// constructs its own `AudioPlayer()`; without this, each one leaks a live path monitor and
    /// its dedicated queue, and the accumulation across a full test run can leave the test
    /// process unable to exit cleanly after every test has already reported passed.
    isolated deinit {
        pathMonitor.cancel()
        // A test process that is kept alive by an in-flight task, observer or
        // resource-loader URLSession never exits, which looks like a CI hang.
        // Tear everything down explicitly; every one of these is idempotent.
        transitionTicker?.cancel()
        stallWatchTask?.cancel()
        keepPlayingExtensionTask?.cancel()
        catalogPlaybackLoadTask?.cancel()
        appleMusicLoadTask?.cancel()
        localReadinessTask?.cancel()
        restoreTask?.cancel()
        preloadFreshenTask?.cancel()
        sleepTimerTask?.cancel()
        for task in prefetchFreshenTasks.values { task.cancel() }
        for loader in loaders { loader.shutdown() }
        for loader in prefetchLoaders.values { loader.shutdown() }
        preloadedNextLoader?.shutdown()
        crossfadeNextLoader?.shutdown()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let itemEndObserver { NotificationCenter.default.removeObserver(itemEndObserver) }
        timeControlCancellable?.cancel()
    }

    /// Installs the real platform bridge and starts the iOS-only integrations
    /// (audio session, remote commands, route/interruption observation). Called
    /// once at app launch; never called under `swift test`, which keeps the
    /// no-op bridge.
    public func attachPlatformBridge(_ bridge: PlaybackPlatformBridge) {
        self.bridge = bridge
        bridge.configureSession()
        bridge.setupRemoteCommands(
            resume: { [weak self] in
                // `resumingPlayback` keeps a restored-but-paused snapshot from
                // starting when a Bluetooth accessory sends play into an app
                // that was idle. A live queue still resumes.
                Task { @MainActor [weak self] in
                    await self?.withRestoredQueue(resumingPlayback: true) { self?.resume() }
                }
            },
            pause: { [weak self] in
                Task { @MainActor [weak self] in await self?.withRestoredQueue { self?.pause() } }
            },
            next: { [weak self] in
                Task { @MainActor [weak self] in await self?.withRestoredQueue { self?.next() } }
            },
            previous: { [weak self] in
                Task { @MainActor [weak self] in await self?.withRestoredQueue { self?.previous() } }
            },
            seek: { [weak self] seconds in self?.seek(to: seconds) })
        bridge.startObservers(
            routeShouldPause: { [weak self] in
                // Losing headphones/Bluetooth still pauses. There is no
                // matching auto-resume on a later route change, and a route
                // loss cancels any pending interruption-resume intent.
                guard let self, self.isPlaying else { return }
                self.wasPlayingWhenInterruptionBegan = false
                self.pause()
            },
            interruptionPause: { [weak self] in self?.handleInterruptionBegan() },
            interruptionResume: { [weak self] shouldResume in
                self?.handleInterruptionEnded(systemShouldResume: shouldResume)
            })
    }

    /// Records whether audio was actually running before an interruption parks
    /// the player. The paired `.ended` handler uses this so a `shouldResume`
    /// hint can never start a session the user had already paused.
    func handleInterruptionBegan() {
        wasPlayingWhenInterruptionBegan = isPlaying
        pausePlayback()
    }

    func handleInterruptionEnded(systemShouldResume: Bool) {
        let shouldResume = PlaybackInterruptionPolicy.shouldResume(
            systemShouldResume: systemShouldResume,
            wasPlayingWhenInterruptionBegan: wasPlayingWhenInterruptionBegan)
        wasPlayingWhenInterruptionBegan = false
        guard shouldResume else {
            updateNowPlaying()
            return
        }
        resumePlayback()
    }

    /// Announces that Tonearm playback genuinely started. Call sites are real
    /// starts only — never a raw `isPlaying` mirror or a KVO `.playing`
    /// transition — so downstream engines can trust this as user/engine intent.
    func notePlaybackStarted() {
        restoredQueueWasPlaying = nil
        playbackStartGeneration &+= 1
    }

    /// Activates the process audio session only when playback is about to
    /// start. Launch-time configuration deliberately leaves the session
    /// inactive (see `SystemPlaybackBridge.configureSession`).
    func prepareAudioSessionForPlayback() {
        bridge.activateSessionForPlayback()
    }

    // MARK: - Public control

    public func play(tracks: [TrackRow], startAt start: Int, source: QueueSource = .none) {
        // A freshly built queue is this process's own state, not a restored
        // paused snapshot; remote play may resume it after a later pause.
        restoredQueueWasPlaying = nil
        playbackNotice = nil
        shutdownLoopPlayer()
        // Real, repeated report: "I click on a track I've played before and
        // nothing happens." Root cause found by reading loadCurrent
        // (AudioPlayer+Loading.swift): it reuses `preloadedNextItem`
        // whenever `preloadedNextTrackId` matches the track about to load,
        // as a near-gapless optimization for ADVANCING within the SAME
        // queue. But `play(tracks:startAt:)` starts a brand new, unrelated
        // queue — if the tapped track happens to still be sitting in
        // `preloadedNextTrackId` from an earlier, abandoned session (queued
        // next but never actually reached), loadCurrent would silently
        // reuse that stale item instead of building a fresh one. Invalidate
        // it here, before loadCurrent ever runs for this new queue — not
        // via invalidatePreloadedNext(), which also repreloads against the
        // OLD queue/index that are about to be overwritten below anyway.
        dropPreloadedNext()
        unshuffledQueue = []
        queueSource = source
        queueEntries = tracks.map { PlaybackQueueEntry(row: $0, origin: .context) }
        index = max(0, min(start, tracks.count - 1))
        // A manually-started queue begins a fresh Keep Playing session: no
        // history to avoid repeating, nothing auto-added yet. Cancel any
        // extension still in flight from the PREVIOUS session/queue — it was
        // computed against state that no longer exists, and letting it
        // resolve later would append tracks (or record a fallback reason)
        // against this new, unrelated queue.
        keepPlayingExtensionTask?.cancel()
        keepPlayingExtensionTask = nil
        keepPlayingExtensionInFlight = false
        cancelCatalogPlaybackLoad()
        resetKeepPlayingBoundary()
        keepPlayingHistory = []
        keepPlayingAutoAddedTrackIDs = []
        keepPlayingLastExtensionAttemptIndex = nil
        keepPlayingLastExtensionWasFallback = false
        keepPlayingFallbackReason = nil
        if shuffle { applyShuffle() }
        loadCurrent(autoplay: true)
    }

    public func playSingle(_ track: TrackRow) {
        play(tracks: [track], startAt: 0)
    }

    public func moveQueueItems(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !isAmbient, offsets.count == 1, let source = offsets.first else { return }
        let target = destination > source ? destination - 1 : destination
        moveQueueItem(from: source, to: target)
    }

    public func moveQueueItem(from source: Int, to destination: Int) {
        guard !isAmbient else { return }
        let edited = QueueEditor.move(
            from: source,
            to: destination,
            in: QueueEditor.State(queue: queueEntries, currentIndex: index))
        applyQueueEdit(edited, reloadCurrent: false, autoplay: isPlaying)
    }

    public func removeFromQueue(atOffsets offsets: IndexSet) {
        guard !isAmbient, !offsets.isEmpty else { return }
        var state = QueueEditor.State(queue: queueEntries, currentIndex: index)
        var removedCurrent = false
        for offset in offsets.sorted(by: >) {
            let normalized = state.normalized
            if offset == normalized.currentIndex { removedCurrent = true }
            state = QueueEditor.remove(at: offset, in: normalized)
        }
        applyQueueEdit(state, reloadCurrent: removedCurrent, autoplay: isPlaying)
    }

    public func removeFromQueue(at position: Int) {
        removeFromQueue(atOffsets: IndexSet(integer: position))
    }

    public func insertNext(_ row: TrackRow) {
        guard !isAmbient else { return }
        let wasEmpty = queue.isEmpty
        let edited = QueueEditor.State<PlaybackQueueEntry>.insertingListenerNext(
            row,
            in: QueueEditor.State(queue: queueEntries, currentIndex: index))
        applyQueueEdit(edited, reloadCurrent: wasEmpty, autoplay: false)
    }

    public func appendToQueue(_ row: TrackRow) {
        guard !isAmbient else { return }
        let wasEmpty = queue.isEmpty
        let edited = QueueEditor.State<PlaybackQueueEntry>.appendingListenerQueued(
            row,
            in: QueueEditor.State(queue: queueEntries, currentIndex: index))
        applyQueueEdit(edited, reloadCurrent: wasEmpty, autoplay: false)
    }

    public func togglePlayPause() {
        if isAmbient {
            if isPlaying {
                loopPlayer?.pause()
            } else {
                prepareAudioSessionForPlayback()
                loopPlayer?.play()
                notePlaybackStarted()
            }
            isPlaying.toggle()
            updateNowPlaying()
            return
        }
        if currentIsAppleMusic {
            if isPlaying { pausePlayback() } else { resumePlayback() }
            return
        }
        // Real report #1: the mini-player's play/pause button sometimes needed 3-4 taps before
        // anything audible happened. Root cause: a play request on a remote/streamed track
        // doesn't confirm `.playing` immediately — it sits in `.waitingToPlayAtSpecifiedRate`
        // while buffering — but `isPlaying` optimistically flips to true the instant play() is
        // called. An impatient repeat tap during that window read the optimistic `isPlaying` as
        // "already playing" and called pause(), silently canceling the still-pending play before
        // it ever got a chance to start.
        //
        // Real report #2 (the first fix's own regression): ignoring *every* toggle during
        // `.waitingToPlayAtSpecifiedRate` also blocked a genuine pause tap during a mid-track
        // rebuffer on an already-confirmed-playing track — `timeControlStatus` revisits that
        // same status on any re-buffer, not just a track's very first play(), so once remote
        // playback stalled even briefly the button went unresponsive until buffering resolved on
        // its own, which on this app's many remote-streamed sources was often enough that the
        // button felt "rarely does anything". `player.pause()` is always safe to issue
        // immediately regardless of buffering — nothing is "pending" to protect once this track
        // has ever been confirmed actually advancing. `shouldIgnoreToggle` now also takes
        // `stallModel`'s load/confirm generations (bumped once per track load, confirmed once
        // the periodic time observer sees real progress) so it only ignores a tap that could
        // cancel this track's still-unconfirmed first play — `timeControlStatus` alone can't
        // tell "just loaded, never played yet" apart from "was playing fine, now re-buffering".
        guard !Self.shouldIgnoreToggle(
            timeControlStatus: player.timeControlStatus,
            confirmedGeneration: stallModel.confirmedGeneration, loadGeneration: stallModel.loadGeneration)
        else { return }
        // Decide from the real player state, not the cached `isPlaying` flag, and set the flag
        // explicitly to the value this action just took rather than blindly toggling it — the
        // cached flag and `handleTimeControlChange`'s mirror of real state are two independent
        // writers, so a toggle can land on the wrong branch and then "fix" the flag by accident
        // while doing nothing audible (a tap that looks like it did nothing).
        if player.timeControlStatus != .paused {
            finishListeningHistoryForPause()
            player.pause()
            isPlaying = false
        } else {
            seekToStartIfAtEnd()
            prepareAudioSessionForPlayback()
            player.play()
            isPlaying = true
            notePlaybackStarted()
        }
        updateNowPlaying()
    }

    /// Pulled out of `togglePlayPause()` as a pure, directly-testable function: a real
    /// `AVPlayer` only ever reaches `.waitingToPlayAtSpecifiedRate` through genuine network
    /// buffering, which isn't reproducible deterministically in a unit test — this at least
    /// pins down the exact decision `togglePlayPause()` makes for every combination of status
    /// and load/confirm generation. A tap is ignored only while the current track's load has
    /// never once been confirmed actually advancing (`confirmedGeneration != loadGeneration`)
    /// *and* the player is still waiting on that first play to start — once a track has been
    /// confirmed playing even once, a later re-buffer must never block a toggle again.
    static func shouldIgnoreToggle(
        timeControlStatus: AVPlayer.TimeControlStatus, confirmedGeneration: Int, loadGeneration: Int
    ) -> Bool {
        confirmedGeneration != loadGeneration && timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    public func resumePlayback() {
        guard !isPlaying else {
            updateNowPlaying()
            return
        }
        if !isAmbient, currentIsAppleMusic {
            resumeAppleMusicPlayback()
            return
        }
        if isAmbient {
            prepareAudioSessionForPlayback()
            loopPlayer?.play()
            isPlaying = true
            notePlaybackStarted()
            updateNowPlaying()
        } else {
            resume()
        }
    }

    public func pausePlayback() {
        guard isPlaying else {
            updateNowPlaying()
            return
        }
        if !isAmbient, currentIsAppleMusic {
            pauseAppleMusicPlayback()
            return
        }
        if isAmbient {
            loopPlayer?.pause()
            isPlaying = false
            updateNowPlaying()
        } else {
            pause()
        }
    }

    public func applySleepTimer(_ plan: IntentResolver.SleepTimerPlan, now: Date = Date()) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerEndsAt = nil

        switch plan {
        case .minutes(let minutes):
            sleepAtEndOfTrack = false
            let end = now.addingTimeInterval(TimeInterval(minutes * 60))
            sleepTimerEndsAt = end
            sleepTimerTask = Task { [weak self] in
                let remaining = max(0, end.timeIntervalSinceNow)
                guard remaining > 0 else { return }
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.sleepTimerEndsAt == end else { return }
                    self.resetKeepPlayingBoundary()
                    self.pausePlayback()
                    self.sleepTimerEndsAt = nil
                    self.sleepTimerTask = nil
                }
            }
        case .endOfTrack:
            sleepAtEndOfTrack = true
        case .cancel:
            sleepAtEndOfTrack = false
        }
    }

    public func next() {
        if isAmbient { nextAmbientTrack(); return }
        guard !queue.isEmpty else { return }
        if repeatMode == .one {
            seek(to: 0)
            if currentIsAppleMusic {
                resumeAppleMusicPlayback()
            } else {
                prepareAudioSessionForPlayback()
                player.play()
                notePlaybackStarted()
            }
            return
        }
        if index < queue.count - 1 {
            index += 1
        } else if repeatMode == .all {
            index = 0
        } else {
            if keepPlayingEnabled {
                // The end notification can race the asynchronous extension
                // started from the second-to-last track. Kick off the final
                // attempt here as well so that race can never strand the
                // player paused at the queue boundary.
                if !keepPlayingExtensionInFlight, !keepPlayingBoundaryState.isExhausted {
                    maybeExtendKeepPlayingQueue()
                }
                if keepPlayingExtensionInFlight {
                    keepPlayingBoundaryState = .waiting(
                        queueGeneration: keepPlayingBoundaryGeneration, terminalIndex: index)
                }
            }
            if currentIsAppleMusic { stopAppleMusicPlayback() }
            player.pause(); isPlaying = false; updateNowPlaying(); return
        }
        if promotePreparedCrossfadeForManualAdvance() { return }
        loadCurrent(autoplay: true)
    }

    public func previous() {
        if isAmbient { previousAmbientTrack(); return }
        guard !queue.isEmpty else { return }
        if currentTime > 3 { seek(to: 0); return }
        index = max(0, index - 1)
        loadCurrent(autoplay: true)
    }

    public func skipToIndex(_ newIndex: Int) {
        if isAmbient { return }
        guard queue.indices.contains(newIndex), newIndex != index else { return }
        index = newIndex
        loadCurrent(autoplay: true)
    }

    public func seek(to seconds: Double) {
        guard !isAmbient else { return }
        pendingRestoreSeek = nil  // user-initiated seek cancels restore confirmation
        // Clamp to the known duration: an inflated/unknown value here (e.g. a scrub computed
        // against a since-corrected duration estimate) must not seek past the item's real end,
        // which would end it and silently trigger next().
        let clamped: Double
        if seconds.isFinite {
            clamped = duration > 0 ? min(max(0, seconds), duration) : max(0, seconds)
        } else {
            clamped = 0
        }
        if currentIsAppleMusic {
            seekAppleMusicPlayback(to: clamped)
            currentTime = clamped
            updateNowPlayingTime()
            persist(reason: .userSeek)
            return
        }
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time)
        currentTime = clamped
        seekListeningHistory(to: clamped)
        updateNowPlayingTime()
        persist(reason: .userSeek)
        bridge.publishSnapshot(self)
    }

    func applyQueueEdit(_ edited: QueueEditor.State<PlaybackQueueEntry>,
                                reloadCurrent: Bool,
                                autoplay: Bool) {
        queueEntries = edited.queue
        index = edited.currentIndex
        if shuffle { unshuffledQueue = queueEntries }

        guard !queue.isEmpty else {
            clearQueuePlayback()
            return
        }

        if reloadCurrent {
            loadCurrent(autoplay: autoplay)
        } else {
            invalidatePreloadedNext()
            prefetchNext()
            updateNowPlaying()
        }
    }

    func clearQueuePlayback() {
        stopAppleMusicPlayback()
        cancelCatalogPlaybackLoad()
        stallWatchTask?.cancel()
        stallWatchTask = nil
        cancelCrossfade(resetVolume: true)
        shutdownLoaders()
        for loader in prefetchLoaders.values {
            loader.shutdown()
        }
        prefetchLoaders.removeAll()
        prefetchedURLs.removeAll()
        for task in prefetchFreshenTasks.values { task.cancel() }
        prefetchFreshenTasks.removeAll()
        dropPreloadedNext()
        Task { await AudioCache.shared.setProtectedKeys([]) }

        localReadinessTask?.cancel()
        itemStatusCancellable = nil
        player.pause()
        (player.currentItem as? LocalPlayerItem)?.releaseLease()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        currentTime = 0
        duration = 0
        cacheState = .none
        cachePercent = 0
        cachedFraction = 0
        queueSource = .none
        restoredQueueWasPlaying = nil
        applySleepTimer(.cancel)
        persist(reason: .userClear)
        bridge.clearNowPlaying()
    }
}
#endif
