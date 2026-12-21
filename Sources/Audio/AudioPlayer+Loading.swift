#if !os(watchOS)
import Foundation
import AVFoundation
import ParsoAudioStreaming
import Combine
import Network
import OSLog

private let loadingLog = Logger(subsystem: "guru.parso.tonearm", category: "Playback")

private let localLog = Logger(subsystem: "guru.parso.tonearm", category: "LocalMedia")

/// An item for an imported local file. It owns the scoped-access lease, so
/// access lasts exactly as long as AVFoundation can use the item and is
/// released when the item is replaced, discarded or invalidated.
final class LocalPlayerItem: AVPlayerItem {
    private let lease: SecurityScopedAssetLease?
    let backing: ResolvedLocalAsset.Backing

    init(url: URL, lease: SecurityScopedAssetLease?, backing: ResolvedLocalAsset.Backing) {
        self.lease = lease
        self.backing = backing
        super.init(asset: AVURLAsset(url: url), automaticallyLoadedAssetKeys: nil)
    }

    /// Ends scoped access now (idempotent). The lease also releases on deinit.
    func releaseLease() { lease?.release() }
}

/// Why a remote item could not be opened, as shown to the user.
enum RemotePlaybackFailure: Equatable {
    case jamendoLocatorUnavailable

    var userMessage: String {
        String(localized: "Jamendo track unavailable — the stream link could not be refreshed", bundle: .module)
    }
}

/// An ordinary Jamendo load bound to its exact queue occurrence and load generation.
struct OrdinaryJamendoLoad {
    let row: TrackRow
    let asset: Asset
    let occurrence: QueueOccurrenceID?
    let generation: Int
    var retried: Bool
}

extension AudioPlayer {
    // MARK: - Loading

    /// A Jamendo-identity row — a `.jamendoGenre` library row, or a `.local` row whose stored
    /// locator is the durable `jamendo://track/<id>` provider reference (e.g. the bundled Mood
    /// Starter catalog) — must always go through `CatalogPlaybackURLResolver` before AVFoundation
    /// ever sees a URL. Shared by `loadCurrent`, `preloadNextItem`, `prepareCrossfadePlayer` and
    /// `prefetchNext` so none of them can independently drift into building a player item from
    /// the raw, unresolved locator — which `startOrdinaryJamendoLoad`'s preload-reuse branch in
    /// `finishOrdinaryLoad` would then play in place of the URL that had just been correctly
    /// resolved. A raw `jamendo://` (or stale) locator can never open, and (before the auto-advance
    /// revert) that cascaded silently through the entire queue.
    func needsJamendoResolve(_ row: TrackRow) -> Bool {
        row.source?.kind == .jamendoGenre || CatalogPlaybackURLResolver.jamendoTrackID(for: row) != nil
    }

    /// Detaches whatever is currently loaded/playing before starting an async Jamendo resolve or
    /// cloud-drive freshen. Architecture-review finding: without this, the PREVIOUS item kept
    /// playing — under the NEW track's displayed title — for the entire resolve window (lengthened
    /// by the Jamendo retry/backoff fix to as much as ~3 minutes): its end-of-track notification
    /// could fire `next()` mid-resolve, its stall timer could skip on behalf of the track that's
    /// actually resolving, and its periodic ticks kept writing its own elapsed time/duration onto
    /// the new track's title — a plausible mechanism for "nonsensical elapsed times". Also cancels
    /// any in-flight crossfade, since it was prepared for an edge that no longer applies.
    func stopOutgoingItemForAsyncResolve(newDuration: Double) {
        cancelCrossfade(resetVolume: true)
        stallWatchTask?.cancel()
        stallWatchTask = nil
        if let obs = itemEndObserver {
            NotificationCenter.default.removeObserver(obs)
            itemEndObserver = nil
        }
        itemStatusCancellable = nil
        player.pause()
        (player.currentItem as? LocalPlayerItem)?.releaseLease()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        currentTime = 0
        duration = newDuration
    }

    /// Advances past an entry that cannot be played at all (unsupported asset, or a nil
    /// `buildItem` result) without going through `next()`'s normal `loadCurrent()` recursion
    /// unboundedly. Architecture-review finding: with EVERY entry in the queue unplayable (or,
    /// with repeat-all, looping back to one already visited), `next()` → `loadCurrent()` →
    /// `next()` → ... has no base case and can overflow the call stack. Bounded by the queue
    /// length: advances at most once per distinct entry before giving up and stopping cleanly
    /// with a visible reason, the same contract every other failure path in this file holds to.
    private func skipUnplayableEntry() {
        unplayableSkipCount += 1
        guard unplayableSkipCount < max(queue.count, 1) else {
            unplayableSkipCount = 0
            loadingLog.error("every queue entry failed to load — stopping instead of skipping forever")
            player.pause()
            isPlaying = false
            networkSkipMessage = String(localized: "Playback stopped — nothing in the queue could play", bundle: .module)
            updateNowPlaying()
            return
        }
        next()
    }

    func loadCurrent(autoplay: Bool) {
        // Credit the outgoing track's last tick before its session is
        // replaced by the incoming one.
        flushListeningHistory()
        guard let row = currentTrack else {
            loadingLog.error("loadCurrent: no current track at index \(self.index, privacy: .public) of \(self.queue.count, privacy: .public)")
            return
        }
        guard var asset = row.asset else {
            loadingLog.error("loadCurrent: track \(row.track.id ?? -1, privacy: .public) \"\(row.track.title, privacy: .public)\" has no asset row — nothing to play")
            return
        }
        // Any new load supersedes a pending catalog resolve (exact queue occurrence + generation).
        let occurrence = queueOccurrences.indices.contains(index) ? queueOccurrences[index] : nil
        // A restore-seek target recorded for a DIFFERENT occurrence must never survive loading
        // this one — don't wait up to 0.5s for the next tick to notice (see
        // `pendingRestoreSeek`'s doc comment).
        if let pending = pendingRestoreSeek, pending.occurrence != occurrence {
            pendingRestoreSeek = nil
        }
        cancelCatalogPlaybackLoad()
        isLoadingCurrentTrack = false
        let generation = catalogPlaybackLoadGeneration
        // Loading any item ends the terminal boundary (waiting or exhausted).
        if keepPlayingBoundaryState != .idle { resetKeepPlayingBoundary() }
        if let trackId = row.track.id { recordKeepPlayingHistory(trackId) }

        if asset.kind == .appleMusic {
            startAppleMusicLoad(
                row: row, occurrence: occurrence, generation: generation, autoplay: autoplay)
            // MusicKit reports no end-of-song event, so Keep Playing must have
            // already appended its continuation by the time the last Apple
            // Music row finishes. Local loads reach this same call through
            // `finishOrdinaryLoad`.
            maybeExtendKeepPlayingQueue()
            return
        }
        // Every local load takes the engine back from MusicKit.
        stopAppleMusicPlaybackIfNeeded()

        if let reason = asset.unsupportedReason {
            loadingLog.error("loadCurrent: track \(row.track.id ?? -1, privacy: .public) \"\(row.track.title, privacy: .public)\" is unsupported (\(reason, privacy: .public)) — skipping to next")
            skipUnplayableEntry()
            return
        }

        let decision = playbackDecision(for: asset)
        if decision == .skipWiFiOnly {
            skipCurrentForWiFiOnly(row: row)
            return
        }

        if asset.kind == .remote, needsJamendoResolve(row) {
            // A fully downloaded copy needs no network or signed URL at all: play it from the cache
            // under the URL it was cached with instead of re-resolving (a re-signed URL is a
            // different cache key and would needlessly stream a file already on disk).
            if let cachedString = asset.remoteURL, let cachedURL = URL(string: cachedString),
               cachedPlaybackURL(cachedURL) != nil {
                finishOrdinaryLoad(row: row, asset: asset, autoplay: autoplay)
                return
            }
            stopOutgoingItemForAsyncResolve(newDuration: row.track.durationSec ?? 0)
            isLoadingCurrentTrack = true
            startOrdinaryJamendoLoad(OrdinaryJamendoLoad(row: row, asset: asset, occurrence: occurrence,
                                                         generation: generation, retried: false),
                                     autoplay: autoplay)
            return
        }
        if let freshen = remoteRowFreshener, asset.kind == .remote,
           row.source?.kind != .jamendoGenre,
           !(asset.remoteNodeID ?? "").isEmpty,
           !(preloadedNextItem != nil && preloadedNextTrackId == row.track.id) {
            // OAuth/cloud-drive and other provider-backed rows persist only a node reference: their
            // stored URL is stale and their auth headers are never persisted. Re-resolve through the
            // owning provider before every load, whatever UI path started playback.
            stopOutgoingItemForAsyncResolve(newDuration: row.track.durationSec ?? 0)
            isLoadingCurrentTrack = true
            catalogPlaybackAutoplay = autoplay
            catalogPlaybackLoadTask?.cancel()
            catalogPlaybackLoadTask = Task { @MainActor [weak self] in
                let fresh = await freshen(row)
                guard let self else { return }
                guard !Task.isCancelled,
                      self.catalogPlaybackLoadGeneration == generation,
                      self.queueOccurrences.indices.contains(self.index),
                      self.queueOccurrences[self.index] == occurrence else { return }
                var freshAsset = fresh.asset ?? asset
                if self.prepareOpusIfNeeded(
                    row: fresh, asset: &freshAsset,
                    occurrence: self.queueOccurrences[self.index],
                    generation: self.catalogPlaybackLoadGeneration,
                    autoplay: self.catalogPlaybackAutoplay) { return }
                self.finishOrdinaryLoad(row: fresh, asset: freshAsset,
                                        autoplay: self.catalogPlaybackAutoplay)
            }
            return
        }
        if prepareOpusIfNeeded(row: row, asset: &asset, occurrence: occurrence,
                               generation: generation, autoplay: autoplay) { return }
        finishOrdinaryLoad(row: row, asset: asset, autoplay: autoplay)
    }

    /// Invalidates any pending catalog resolve so a late result can never apply.
    func cancelCatalogPlaybackLoad() {
        catalogPlaybackLoadGeneration &+= 1
        catalogPlaybackLoadTask?.cancel()
        catalogPlaybackLoadTask = nil
        appleMusicLoadTask?.cancel()
        appleMusicLoadTask = nil
        opusPreparationTask?.cancel()
        opusPreparationTask = nil
        ordinaryJamendoLoad = nil
        isLoadingCurrentTrack = false
    }

    /// Resolves the durable `jamendo:<id>` locator off the render path, then builds the item with the
    /// fresh URL only if the exact occurrence/generation is still current.
    private func startOrdinaryJamendoLoad(_ load: OrdinaryJamendoLoad, autoplay: Bool) {
        ordinaryJamendoLoad = load
        isLoadingCurrentTrack = true
        catalogPlaybackAutoplay = autoplay
        catalogPlaybackLoadTask?.cancel()
        let resolver = catalogPlaybackURLResolver
        catalogPlaybackLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let cached = await resolver.cachedURL(for: load.row),
                   let cachedLocal = self.cachedPlaybackURL(cached) {
                    guard !Task.isCancelled,
                          self.catalogPlaybackLoadGeneration == load.generation,
                          self.queueOccurrences.indices.contains(self.index),
                          self.queueOccurrences[self.index] == load.occurrence else { return }
                    var transient = load.asset
                    transient.remoteURL = cachedLocal.absoluteString
                    self.finishOrdinaryLoad(
                        row: load.row, asset: transient,
                        autoplay: self.catalogPlaybackAutoplay)
                    return
                }
                let resolved = try await resolver.resolve(row: load.row)
                guard !Task.isCancelled,
                      self.catalogPlaybackLoadGeneration == load.generation,
                      self.queueOccurrences.indices.contains(self.index),
                      self.queueOccurrences[self.index] == load.occurrence else { return }
                var transient = load.asset
                if let resolved { transient.remoteURL = resolved.url.absoluteString }
                self.finishOrdinaryLoad(row: load.row, asset: transient, autoplay: self.catalogPlaybackAutoplay)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      self.catalogPlaybackLoadGeneration == load.generation else { return }
                self.failRemotePlayback(.jamendoLocatorUnavailable)
            }
        }
    }

    /// Classified HTTP failure from the ordinary remote loader for the current Jamendo item: a stale
    /// link refreshes once for the exact occurrence; a second one (or a permanent one) fails truthfully.
    func handleOrdinaryJamendoLoaderFailure(httpStatus: Int, terminal: Bool = false) {
        guard let load = ordinaryJamendoLoad,
              load.generation == catalogPlaybackLoadGeneration,
              queueOccurrences.indices.contains(index),
              queueOccurrences[index] == load.occurrence else { return }
        switch JamendoLocatorFailure.classify(httpStatus: httpStatus) {
        case .transient:
            // The loader's own bounded retry/backoff owns a live request; a terminal failure
            // (retry exhausted / item already failed) must not strand the item.
            if terminal { failRemotePlayback(.jamendoLocatorUnavailable) }
        case .permanent:
            failRemotePlayback(.jamendoLocatorUnavailable)
        case .expiredOrInvalid:
            guard !load.retried else {
                failRemotePlayback(.jamendoLocatorUnavailable)
                return
            }
            var retry = load
            retry.retried = true
            startOrdinaryJamendoLoad(retry, autoplay: catalogPlaybackAutoplay || isPlaying)
        }
    }

    /// A terminal failure of the current ordinary Jamendo item (failed AVPlayer item or the loader's
    /// exhausted retry). Always on the main actor; stale occurrences/generations are ignored.
    /// Without a usable HTTP status the cached URL cannot be called valid, so it fails truthfully.
    func handleOrdinaryJamendoTerminalLoaderFailure(httpStatus: Int?) {
        guard let load = ordinaryJamendoLoad,
              load.generation == catalogPlaybackLoadGeneration,
              queueOccurrences.indices.contains(index),
              queueOccurrences[index] == load.occurrence else { return }
        if let httpStatus {
            handleOrdinaryJamendoLoaderFailure(httpStatus: httpStatus, terminal: true)
        } else {
            failRemotePlayback(.jamendoLocatorUnavailable)
        }
    }

    /// Controlled stop for a remote item that cannot be opened; leaves the player idle and says why.
    /// Always stops and reports truthfully — never silently advances. A prior version
    /// (#387) auto-advanced past the dead track whenever `catalogPlaybackAutoplay ||
    /// isPlaying` was true, which is true for nearly any play attempt (including a plain
    /// manual tap), and only announced the first skip in a sequence. Combined with the
    /// other defects in this subsystem that made Jamendo resolves fail systematically,
    /// that silently walked the whole queue with at most one 3-second toast. Auto-skip-
    /// past-one-dead-track can come back later as its own carefully tested feature; until
    /// then, every failure is visible and the queue position never moves on its own.
    func failRemotePlayback(_ failure: RemotePlaybackFailure) {
        isLoadingCurrentTrack = false
        ordinaryJamendoLoad = nil
        catalogPlaybackLoadTask?.cancel()
        catalogPlaybackLoadTask = nil
        stallWatchTask?.cancel()
        stallWatchTask = nil
        shutdownLoaders()
        itemStatusCancellable = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        currentTime = 0
        catalogPlaybackAutoplay = false
        stallModel.resetSkipStreak()
        // A failed load must not keep claiming the previous item was 100%
        // cached; the next tap has to look like a real retry.
        cacheState = .none
        cachePercent = 0
        cachedFraction = 0
        networkSkipMessage = failure.userMessage
        updateNowPlaying()
    }

    private static func httpStatus(of item: AVPlayerItem) -> Int? {
        if let code = item.errorLog()?.events.map(\.errorStatusCode).last(where: { $0 > 0 }) { return code }
        var error = item.error as NSError?
        while let current = error {
            if let code = current.userInfo["HTTPStatusCode"] as? Int { return code }
            error = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return nil
    }

    /// Ogg Opus cannot be handed to AVFoundation. If the currently playable
    /// source is Opus and its CAF sibling isn't ready yet, download/remux it
    /// asynchronously and finish the load only for the still-current queue
    /// occurrence. Returns true when it took over the load.
    private func prepareOpusIfNeeded(row: TrackRow, asset: inout Asset,
                                     occurrence: QueueOccurrenceID?, generation: Int,
                                     autoplay: Bool) -> Bool {
        guard OpusPlaybackPreparation.isOpusAsset(asset) else { return false }

        let isLocal = asset.kind == .localRef || asset.kind == .managedCopy
        let source: URL?
        if isLocal {
            let resolved = try? localResolver.resolve(asset)
            source = resolved?.url
            resolved?.lease?.release()
        } else {
            source = OpusPlaybackPreparation.remoteSourceURL(for: asset)
        }
        guard let source else { return false }

        // Transient: tells `buildItem` which CAF to prefer once preparation
        // finishes. Never persisted.
        asset.opusRemoteURL = source.absoluteString
        if FileManager.default.fileExists(atPath: AudioCache.cafURL(forRemoteOpus: source).path) {
            return false
        }

        // `asset` is inout, so copy it: an escaping task cannot capture it.
        let snapshot = asset
        stopOutgoingItemForAsyncResolve(newDuration: row.track.durationSec ?? 0)
        catalogPlaybackAutoplay = autoplay
        opusPreparationTask?.cancel()
        opusPreparationTask = Task { @MainActor [weak self, snapshot] in
            guard let self else { return }
            do {
                let preparedSource: URL
                if isLocal {
                    let resolved = try self.localResolver.resolve(snapshot)
                    defer { resolved.lease?.release() }
                    _ = try await OpusPlaybackPreparation.prepare(
                        source: resolved.url,
                        cacheKey: AudioCache.key(for: resolved.url),
                        headers: [:])
                    preparedSource = resolved.url
                } else {
                    guard let remote = OpusPlaybackPreparation.remoteSourceURL(for: snapshot)
                    else { return }
                    _ = try await OpusPlaybackPreparation.prepare(
                        source: remote,
                        cacheKey: AudioCache.key(for: remote),
                        headers: snapshot.transientRemoteHeaders)
                    preparedSource = remote
                }
                guard !Task.isCancelled,
                      self.catalogPlaybackLoadGeneration == generation,
                      self.queueOccurrences.indices.contains(self.index),
                      self.queueOccurrences[self.index] == occurrence else { return }
                var transient = snapshot
                transient.opusRemoteURL = preparedSource.absoluteString
                self.finishOrdinaryLoad(row: row, asset: transient,
                                        autoplay: self.catalogPlaybackAutoplay)
            } catch {
                guard !Task.isCancelled else { return }
                if isLocal {
                    self.failLocalPlayback(.unreadableMedia)
                } else {
                    self.skipUnplayableEntry()
                }
            }
        }
        return true
    }

    /// Existing body of `loadCurrent` after its Starter/MixDeck checks. It receives the resolved
    /// transient asset and therefore keeps buildItem/cache behavior intact.
    private func finishOrdinaryLoad(row: TrackRow, asset: Asset, autoplay: Bool) {
        isLoadingCurrentTrack = false
        cancelCrossfade(resetVolume: true)
        shutdownLoaders()

        if asset.kind == .builtIn {
            loadBuiltInAsset(asset, row: row, autoplay: autoplay)
            return
        }

        prefetchedURLs.removeAll()

        let built: (item: AVPlayerItem, loader: CachingResourceLoader?)?
        // Near-gapless (T2.5): consume the preloaded next item if it matches the
        // track we're loading, so the boundary swap avoids a fresh teardown/build.
        let reusedPreload = preloadedNextItem != nil && preloadedNextTrackId == row.track.id
        if let preItem = preloadedNextItem, preloadedNextTrackId == row.track.id {
            built = (preItem, preloadedNextLoader)
        } else {
            lastLocalFailure = nil
            built = ordinaryBuildItemHook?(asset) ?? buildItem(for: asset)
        }
        // TEMPORARY diagnostic — real, repeated report ("I click on a track
        // I've played before and nothing happens"), 4th occurrence despite
        // 3 distinct fixes this session. Remove once root-caused live.
        loadingLog.notice("loadCurrent: track \(row.track.id ?? -1, privacy: .public) \"\(row.track.title, privacy: .public)\" kind=\(asset.kind.rawValue, privacy: .public) reusedPreload=\(reusedPreload, privacy: .public) remoteURL=\(asset.remoteURL ?? "nil", privacy: .public) transientSupportsByteRanges=\(asset.transientRemoteSupportsByteRanges, privacy: .public) autoplay=\(autoplay, privacy: .public)")
        preloadedNextItem = nil
        preloadedNextTrackId = nil
        preloadedNextLoader = nil

        if built == nil, let failure = lastLocalFailure {
            lastLocalFailure = nil
            failLocalPlayback(failure)
            return
        }
        guard let built else {
            loadingLog.error("loadCurrent: buildItem(for:) returned nil for track \(row.track.id ?? -1, privacy: .public) \"\(row.track.title, privacy: .public)\" (asset kind \(asset.kind.rawValue, privacy: .public), remoteURL=\(asset.remoteURL ?? "nil", privacy: .public)) — skipping to next")
            skipUnplayableEntry()
            return
        }
        unplayableSkipCount = 0
        if let loader = built.loader { loaders.append(loader) }
        let item = built.item

        item.preferredForwardBufferDuration = 120
        item.automaticallyPreservesTimeOffsetFromLive = false

        replaceItem(item, autoplay: autoplay)
        beginListeningHistory(for: row)
        applyEQ(to: item, row: row)
        protectCacheKeys(for: asset)
        if autoplay {
            prepareAudioSessionForPlayback()
            player.play()
            isPlaying = true
            notePlaybackStarted()
        }
        duration = row.track.durationSec ?? 0
        updateNowPlaying()
        prefetchNext()
        preloadNextItem()
        maybeExtendKeepPlayingQueue()
    }

    /// Builds an `AVPlayerItem` (and its cache loader, if remote) for an asset,
    /// applying the "Opus when ready" policy (T2.4): if a remuxed `.caf` exists
    /// for the track's Opus derivative, play that local file; otherwise cold-play
    /// FLAC/MP3 via the caching resource loader. The loader is returned rather
    /// than attached, so callers (near-gapless preload) can own it.
    func buildItem(for asset: Asset) -> (item: AVPlayerItem, loader: CachingResourceLoader?)? {
        // Opus-when-ready: a remuxed CAF upgrades playback to Opus.
        if let opusString = asset.opusRemoteURL, let opusURL = URL(string: opusString) {
            let caf = AudioCache.cafURL(forRemoteOpus: opusURL)
            if FileManager.default.fileExists(atPath: caf.path) {
                return (AVPlayerItem(url: caf), nil)
            }
        }

        // Built-in tracks
        // live in the app bundle, not Application Support — `managedURL(_:)`
        // below would silently never find them.
        if asset.kind == .builtIn, let channelId = asset.relPath,
           let url = BuiltInContentProvider.bundledAudioURL(forChannelId: channelId) {
            return (AVPlayerItem(url: url), nil)
        }

        if asset.kind == .remote, let urlString = remoteURLString(for: asset), let remote = URL(string: urlString) {
            let assetOptions = audioAssetOptions(for: remote, knownContentType: asset.remoteContentType)

            // Jamendo's resolved stream URL is a query-only URL (`?trackid=…&format=mp32`),
            // so the cache blob has no filename extension.  Once the blob is complete,
            // play it directly and provide AVFoundation the format hint it cannot infer
            // from the extensionless cache filename.  This also makes cached playback
            // independent of Jamendo's current signed URL response.
            if let cachedURL = cachedPlaybackURL(remote) {
                var cachedOptions = assetOptions
                if cachedOptions[AVURLAssetOverrideMIMETypeKey] == nil,
                   let prefix = AudioFileSniffer.readPrefix(of: cachedURL),
                   let sniffed = AudioFileSniffer.mimeType(prefix: prefix) {
                    cachedOptions[AVURLAssetOverrideMIMETypeKey] = sniffed
                }
                loadingLog.notice("loadCurrent: using complete cached file for \(remote.absoluteString, privacy: .public) mime=\(cachedOptions[AVURLAssetOverrideMIMETypeKey] as? String ?? "none", privacy: .public)")
                return (AVPlayerItem(asset: AVURLAsset(url: cachedURL, options: cachedOptions)), nil)
            }

            if !asset.transientRemoteSupportsByteRanges {
                return (directRemoteItem(url: remote, headers: asset.transientRemoteHeaders), nil)
            }
            let cacheURL = RemoteAudioURL.cacheURL(for: remote, scheme: AudioCache.scheme)
            let avAsset = AVURLAsset(url: cacheURL, options: assetOptions)
            let loader = CachingResourceLoader(originalURL: remote, store: AudioCache.shared, config: AudioCache.loaderConfig(headers: asset.transientRemoteHeaders))
            avAsset.resourceLoader.setDelegate(loader, queue: loaderQueue)
            return (AVPlayerItem(asset: avAsset), loader)
        } else if asset.bookmark != nil || asset.relPath != nil {
            let diag = LocalPlaybackDiagnostics.shared
            let loadID = diag.makeLoadID()
            diag.record(.resolveStart, loadID: loadID)
            do {
                let resolved = try localResolver.resolve(asset)
                diag.record(.resolveEnd, loadID: loadID)
                diag.record(resolved.lease != nil ? .accessAcquired : .itemBuilt, loadID: loadID)
                localLog.notice("local item resolved backing=\(resolved.backing.rawValue, privacy: .public) stale=\(resolved.bookmarkWasStale, privacy: .public) kind=\(asset.kind.rawValue, privacy: .public)")
                return (LocalPlayerItem(url: resolved.url, lease: resolved.lease, backing: resolved.backing), nil)
            } catch {
                lastLocalFailure = error
                diag.record(error == .accessDenied ? .accessDenied : .metadataError, loadID: loadID)
                localLog.error("local item unavailable class=\(error.logClass, privacy: .public) kind=\(asset.kind.rawValue, privacy: .public)")
                return nil
            }
        }
        return nil
    }

    /// Controlled stop for a local item that cannot play: leaves the player idle
    /// (releasing the item and its scoped-access lease) and tells the user why.
    func failLocalPlayback(_ failure: LocalMediaFailure) {
        isLoadingCurrentTrack = false
        localReadinessTask?.cancel()
        stallWatchTask?.cancel()
        stallWatchTask = nil
        itemStatusCancellable = nil
        player.pause()
        (player.currentItem as? LocalPlayerItem)?.releaseLease()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        currentTime = 0
        networkSkipMessage = failure.userMessage
        updateNowPlaying()
    }

    private func watchLocalReadiness(of item: LocalPlayerItem) {
        let started = ContinuousClock.now
        let timeout = localReadinessTimeout
        localReadinessTask?.cancel()
        localReadinessTask = Task { @MainActor [weak self, weak item] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, let item,
                  self.player.currentItem === item, item.status == .unknown else { return }
            localLog.error("local readiness timeout elapsed=\(String(describing: ContinuousClock.now - started), privacy: .public) backing=\(item.backing.rawValue, privacy: .public)")
            self.failLocalPlayback(.readinessTimeout)
        }
    }

    /// AVFoundation cannot infer a media type from Jamendo's extensionless
    /// `format=mp32` URLs, from their extensionless cache blobs, or from a
    /// cloud-drive provider's extensionless download URL (e.g. Google Drive's
    /// `?alt=media`). Keep this inference at the app boundary so the shared
    /// streaming package remains provider-agnostic. `knownContentType`, when
    /// given, is the provider's own MIME type for this asset
    /// (`Asset.remoteContentType`) and always wins over any guess — real
    /// report: a Google Drive track played fine on first stream but failed on
    /// the second, cached-file play, because nothing hinted the format once
    /// the URL's query string was no longer in play.
    private func audioAssetOptions(for remote: URL, knownContentType: String? = nil) -> [String: Any] {
        guard let mime = remoteAudioMIMEType(for: remote, knownContentType: knownContentType) else { return [:] }
        return [AVURLAssetOverrideMIMETypeKey: mime]
    }

    func remoteAudioMIMEType(for remote: URL, knownContentType: String? = nil) -> String? {
        if let knownContentType, !knownContentType.isEmpty {
            return knownContentType
        }
        if let mime = RemoteAudioURL.contentTypeMIME(for: remote) {
            return mime
        }
        guard let queryItems = URLComponents(url: remote, resolvingAgainstBaseURL: false)?.queryItems else {
            return nil
        }
        for name in ["format", "audioformat", "audiodlformat"] {
            guard let value = queryItems.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.value?.lowercased() else {
                continue
            }
            switch value {
            case "mp3", "mp31", "mp32", "mpeg": return "audio/mpeg"
            case "m4a", "aac", "mp4": return "audio/mp4"
            case "flac": return "audio/flac"
            case "wav": return "audio/wav"
            case "aif", "aiff": return "audio/aiff"
            default: continue
            }
        }
        return nil
    }

    func directRemoteItem(url: URL, headers: [String: String]) -> AVPlayerItem {
        guard !headers.isEmpty else { return AVPlayerItem(url: url) }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        return AVPlayerItem(asset: asset)
    }

    func networkAssetKind(for asset: Asset) -> NetworkPolicy.AssetKind {
        asset.kind == .remote ? .remote : .local
    }

    func playbackDecision(for asset: Asset) -> PlaybackDecision {
        NetworkPolicy.decide(
            assetKind: networkAssetKind(for: asset),
            isCached: isFullyCached(asset),
            pathIsExpensive: pathIsExpensive,
            streamOnCellular: streamOnCellular
        )
    }

    func isFullyCached(_ asset: Asset) -> Bool {
        guard asset.kind == .remote,
              asset.transientRemoteSupportsByteRanges,
              let urlString = remoteURLString(for: asset),
              let remote = URL(string: urlString) else {
            return asset.kind != .remote
        }
        return cachedPlaybackURL(remote) != nil
    }

    func skipCurrentForWiFiOnly(row: TrackRow) {
        networkSkipMessage = String(localized: "Skipped \(row.track.title): Wi-Fi only", bundle: .module)
        guard repeatMode != .one else {
            player.pause()
            isPlaying = false
            updateNowPlaying()
            return
        }
        guard let nextIndex = NetworkPolicy.nextPlayableIndex(
            after: index,
            count: queue.count,
            repeatAll: repeatMode == .all,
            decisionAt: { candidate in
                guard queue.indices.contains(candidate),
                      let asset = queue[candidate].asset else {
                    return .skipWiFiOnly
                }
                return playbackDecision(for: asset)
            }
        ) else {
            player.pause()
            isPlaying = false
            updateNowPlaying()
            return
        }
        index = nextIndex
        loadCurrent(autoplay: true)
    }

    /// Preloads the upcoming track's `AVPlayerItem` (with its own cache loader)
    /// so the natural track boundary swaps to a ready item instead of tearing the
    /// player down and rebuilding (T2.5). No-op when there is no next track, when
    /// the next item is unsupported, or when it is already preloaded.
    func preloadNextItem() {
        guard !isAmbient, repeatMode != .one else { return }
        guard crossfadePlayer == nil else { return }
        guard let nextIndex = upcomingQueueIndex() else { return }
        guard queue.indices.contains(nextIndex) else { return }
        let row = queue[nextIndex]
        guard !row.isAppleMusic else { return }
        guard let asset = row.asset, asset.unsupportedReason == nil else { return }
        // A Jamendo row must be resolved through loadCurrent's own ordinary path when the queue
        // actually reaches it, never preloaded straight from its raw locator (see
        // `needsJamendoResolve`).
        guard !needsJamendoResolve(row) else { return }
        guard playbackDecision(for: asset) != .skipWiFiOnly else { return }
        // Ogg Opus needs an async remux first; the ordinary load path owns that.
        guard !OpusPlaybackPreparation.isOpusAsset(asset) else { return }
        guard preloadedNextTrackId != row.track.id else { return }
        // Same gap `loadCurrent`/`prefetchNext` close: an OAuth/cloud-drive row's stored URL is
        // stale and its auth headers are never persisted. Real report: the near-gapless preload
        // reused a stale, unauthenticated build of the NEXT track, so a queue reaching a
        // cloud-drive track via this path (rather than a direct tap) silently failed.
        guard let freshen = remoteRowFreshener, asset.kind == .remote,
              !(asset.remoteNodeID ?? "").isEmpty else {
            buildAndStorePreloadedItem(row: row, asset: asset)
            return
        }
        preloadFreshenTask?.cancel()
        let trackId = row.track.id
        preloadFreshenTask = Task { @MainActor [weak self] in
            let fresh = await freshen(row)
            guard let self else { return }
            self.preloadFreshenTask = nil
            guard !Task.isCancelled,
                  self.upcomingQueueIndex().flatMap({ self.queue.indices.contains($0) ? self.queue[$0] : nil })?.track.id == trackId
            else { return }
            self.buildAndStorePreloadedItem(row: fresh, asset: fresh.asset ?? asset)
        }
    }

    private func buildAndStorePreloadedItem(row: TrackRow, asset: Asset) {
        guard let built = ordinaryBuildItemHook?(asset) ?? buildItem(for: asset) else { return }
        built.item.preferredForwardBufferDuration = 120
        applyEQ(to: built.item, row: row)
        preloadedNextItem = built.item
        preloadedNextTrackId = row.track.id
        preloadedNextLoader = built.loader
    }

    /// Discards the preloaded next item (and its scoped-access lease) without playing it.
    func dropPreloadedNext() {
        preloadFreshenTask?.cancel()
        preloadFreshenTask = nil
        preloadedNextLoader?.shutdown()
        (preloadedNextItem as? LocalPlayerItem)?.releaseLease()
        preloadedNextItem = nil
        preloadedNextTrackId = nil
        preloadedNextLoader = nil
    }

    func upcomingQueueIndex() -> Int? {
        guard !queueEntries.isEmpty, !isAmbient, repeatMode != .one else { return nil }
        if index < queueEntries.count - 1 { return index + 1 }
        if repeatMode == .all, queueEntries.count > 1 { return 0 }
        return nil
    }
    /// Chooses the FLAC alternate when the user prefers lossless and one exists,
    /// otherwise the primary (MP3) URL.
    func remoteURLString(for asset: Asset) -> String? {
        if preferFLAC, let alt = asset.altRemoteURL, !alt.isEmpty { return alt }
        return asset.remoteURL
    }

    func replaceItem(_ item: AVPlayerItem, autoplay: Bool) {
        let outgoing = player.currentItem
        player.replaceCurrentItem(with: item)
        if outgoing !== item {
            (outgoing as? LocalPlayerItem)?.releaseLease()
            LocalPlaybackDiagnostics.shared.record(outgoing is LocalPlayerItem ? .accessReleased : .playerReplaced, loadID: 0)
        }
        // Real report: skipping forward/back briefly showed the OUTGOING track's elapsed time
        // and progress-slider position under the new track's title — `currentTime` is only ever
        // updated by the periodic time observer, up to 0.5s later, so without this the stale
        // value from the item just replaced lingers on screen until the next tick corrects it.
        // (Callers that restore a specific position, e.g. queue restore, already overwrite this
        // with the real target immediately afterward — this only ever shows briefly otherwise.)
        currentTime = 0
        loadedSourceSampleRate = 0
        let generation = stallModel.beginLoad()
        // TEMPORARY diagnostic — see loadCurrent's matching comment. Logs
        // every status transition (unknown -> readyToPlay/failed) and the
        // real underlying error if AVFoundation ever reports one, which
        // print-based debugging of this exact bug has never captured yet.
        let trackTitle = currentTrack?.track.title ?? "?"
        itemStatusCancellable = player.observeItemStatus(item) { [weak self, weak item] status in
                if let self, status == .failed, let item, self.player.currentItem === item,
                   self.ordinaryJamendoLoad != nil {
                    self.handleOrdinaryJamendoTerminalLoaderFailure(httpStatus: Self.httpStatus(of: item))
                    return
                }
                if let self, let local = item as? LocalPlayerItem, self.player.currentItem === local {
                    switch status {
                    case .readyToPlay:
                        self.localReadinessTask?.cancel()
                        LocalPlaybackDiagnostics.shared.record(.itemStatus, loadID: 0, values: ["status": status.rawValue])
                        localLog.notice("local item ready backing=\(local.backing.rawValue, privacy: .public)")
                    case .failed:
                        localLog.error("local item failed backing=\(local.backing.rawValue, privacy: .public)")
                        self.failLocalPlayback(.unreadableMedia)
                        return
                    default: break
                    }
                }
                if let self, status == .readyToPlay {
                    self.stallModel.markReady(generation: generation)
                }
                loadingLog.notice("replaceItem: status change for \"\(trackTitle, privacy: .public)\" -> \(String(describing: status), privacy: .public), error=\(String(describing: item?.error), privacy: .public)")
            }
        // Drop EQ taps for items no longer in play (the outgoing current item,
        // and any preloaded item that wasn't the one we advanced to).
        eqTap?.prune(keeping: [item, preloadedNextItem].compactMap { $0 })
        let asset = item.asset
        Task { @MainActor [weak self, asset, weak item] in
            let audioTracks = asset.tracks(withMediaType: .audio)
            guard let self, let item,
                  self.player.currentItem === item,
                  let audioTrack = audioTracks.first,
                  let descriptions = try? await audioTrack.load(.formatDescriptions)
            else { return }
            for description in descriptions {
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description) {
                    self.loadedSourceSampleRate = asbd.pointee.mSampleRate
                    return
                }
            }
        }
        if let local = item as? LocalPlayerItem { watchLocalReadiness(of: local) } else { localReadinessTask?.cancel() }
        observeEnd(of: item)
        watchStallProgress(generation: generation, autoplay: autoplay)
    }

    /// Gives a newly loaded, auto-playing item a bounded window to confirm real progress (the
    /// periodic time observer's clock genuinely advancing — `stallModel.confirmPlayback`). Covers
    /// the one gap none of the other failure paths catch: an item that opens and becomes ready
    /// but then hangs in `.waitingToPlayAtSpecifiedRate` forever (a stuck remote buffer, or a
    /// local file that opens but never actually decodes) — AVFoundation never reports this as an
    /// error, so `failLocalPlayback`/`failRemotePlayback` never fire and the player would
    /// otherwise sit silently stalled with no escape. Skips once per stuck track; after
    /// `stallModel.maxConsecutiveSkips` in a row it stops and says so rather than silently
    /// cycling through the rest of the queue (CLAUDE.md: no silent/magic background work). A
    /// manually paused/not-yet-playing load (`autoplay == false`) is never watched — nothing is
    /// "stalled" about a track that isn't expected to be advancing yet.
    func watchStallProgress(generation: Int, autoplay: Bool) {
        stallWatchTask?.cancel()
        stallWatchTask = nil
        guard autoplay else { return }
        // A remote stream legitimately needs far longer than a local file to open and buffer
        // (cloud-drive auth, Jamendo link resolution, cold cache). Real report (#271): with the
        // local-file window, every slow-starting remote track was declared "stalled" after 12s,
        // skipped, and playback went back to paused with nothing ever playing.
        let isRemoteItem = (player.currentItem?.asset as? AVURLAsset).map { !$0.url.isFileURL } ?? false
        let timeout = isRemoteItem ? max(stallEvaluationTimeout, remoteStallEvaluationTimeout) : stallEvaluationTimeout
        stallWatchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self else { return }
            switch self.stallModel.evaluateStall(generation: generation, autoPlay: true) {
            case .healthy, .ignoreStale:
                break
            case .skip:
                loadingLog.error("playback never confirmed progress (generation \(generation, privacy: .public)) — skipping to next")
                self.networkSkipMessage = String(
                    localized: "Skipped a track that never started playing", bundle: .module)
                self.next()
            case .giveUp:
                loadingLog.error("playback failed to confirm progress \(self.stallModel.maxConsecutiveSkips, privacy: .public) times in a row — stopping")
                self.stallModel.resetSkipStreak()
                self.networkSkipMessage = String(
                    localized: "Playback stopped — too many tracks in a row failed to play", bundle: .module)
                self.pause()
            }
        }
    }

    func observeEnd(of item: AVPlayerItem) {
        if let obs = itemEndObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let nextIndex = self.crossfadeNextIndex,
                   self.queue.indices.contains(nextIndex) {
                    // Architecture-review finding: the outgoing item can reach its natural end
                    // before `updateCrossfade`'s own gain-based completion ever confirmed the
                    // incoming item was ready (e.g. a short fade window, or a slow-opening
                    // stream). Promoting an item that never became ready — and never started
                    // playing — would strand playback silently: nothing watches it for a stall.
                    // Fall back to the ordinary load path instead, which installs the full
                    // observer set from a clean start.
                    if self.crossfadePlayer?.isReady == true {
                        self.finishCrossfade(
                            to: nextIndex, row: self.queue[nextIndex], completedNaturally: true)
                    } else {
                        self.flushListeningHistory()
                        self.recordFinishedTrackForReview()
                        self.cancelCrossfade(resetVolume: true)
                        self.index = nextIndex
                        self.loadCurrent(autoplay: true)
                    }
                    return
                }
                if self.sleepAtEndOfTrack {
                    self.flushListeningHistory()
                    self.recordFinishedTrackForReview()
                    self.sleepAtEndOfTrack = false
                    self.pause()
                    return
                }
                self.flushListeningHistory()
                self.recordFinishedTrackForReview()
                self.next()
            }
        }
    }

    func managedURL(_ rel: String) -> URL {
        // Same fallback pattern as AudioCache.root: extremely unlikely to
        // fail on a real device/Mac, but this runs on every local-track
        // resolve — a force-try here is a needless crash risk versus a
        // graceful fallback to a directory that always resolves.
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(rel)
    }

    /// F6: protects the current track's cache key from eviction while it's playing.
    /// Also protects any active prefetch keys so they aren't evicted mid-stream before
    /// the track advances to them.
    func protectCacheKeys(for asset: Asset) {
        var keys: Set<String> = []
        if asset.kind == .remote,
           asset.transientRemoteSupportsByteRanges,
           let urlString = remoteURLString(for: asset),
           let remote = URL(string: urlString) {
            keys.insert(AudioCache.key(for: remote))
        }
        for loader in prefetchLoaders.values {
            keys.insert(loader.cacheKey)
        }
        Task { await AudioCache.shared.setProtectedKeys(keys) }
    }
}
#endif
