#if !os(watchOS)
import Foundation
import AVFoundation
import ParsoAudioStreaming
import Combine
import Network

extension AudioPlayer {
    // MARK: - Crossfade

    var normalizedCrossfadeSeconds: Double {
        guard crossfadeSeconds.isFinite else { return 0 }
        return max(0, crossfadeSeconds)
    }

    /// The plain crossfade between queue tracks on AVPlayer (the user's Crossfade setting) — the
    /// only track-to-track transition there is now that Smart Transitions is gone.
    func updateCrossfade(position: Double) {
        let fadeSeconds = normalizedCrossfadeSeconds
        guard fadeSeconds > 0,
              !sleepAtEndOfTrack,
              let nextIndex = upcomingQueueIndex(),
              queueEntries.indices.contains(nextIndex),
              let current = currentTrack else {
            cancelCrossfade(resetVolume: true)
            return
        }

        let next = queueEntries[nextIndex].row
        guard !CrossfadeCurve.suppressesForGaplessAlbum(
            current: CrossfadeCurve.AlbumContinuity(row: current),
            next: CrossfadeCurve.AlbumContinuity(row: next)
        ) else {
            cancelCrossfade(resetVolume: true)
            return
        }

        // Real report: the volume swelled and dropped repeatedly for minutes in the middle of a
        // track, nowhere near its end. Root cause: a remote/streamed item's AVPlayerItem.duration
        // estimate can keep changing as more of the file loads (no exact Content-Length up
        // front) — using that live, unstable value here made `fadeStart` drift back and forth
        // across the current position, flickering the fade in and out of "active" throughout
        // playback. The library's own stored duration is fixed once known and is authoritative
        // here; only fall back to the live estimate when the library has no duration for this
        // track at all.
        let currentDuration: Double
        if let known = current.track.durationSec, known > 0 {
            currentDuration = known
        } else {
            currentDuration = duration
        }
        let fadeStart = max(0, currentDuration - fadeSeconds)
        // Create the incoming item well before the fade so a stream has time to load.
        guard position >= fadeStart - Self.crossfadePrepareLeadSeconds else {
            player.volume = outputLevel
            return
        }
        guard prepareCrossfadePlayer(for: next, at: nextIndex),
              let incomingPlayer = crossfadePlayer else { return }
        startTransitionTicker()

        // `position` comes from a time observer hop and can be stale; read the clock now.
        let outgoingNow = freshOutgoingTime(fallback: position)
        let gains = CrossfadeCurve.gains(position: outgoingNow, fadeStart: fadeStart,
                                         fadeSeconds: fadeSeconds, curve: crossfadeCurve)
        guard gains.active else {
            player.volume = outputLevel
            incomingPlayer.volume = 0
            return
        }
        if !transitionStartedForCurrentEdge {
            // Starting an item that hasn't loaded raises; the outgoing keeps full level until it has.
            guard incomingPlayer.isReady else {
                player.volume = outputLevel
                incomingPlayer.volume = 0
                if outgoingNow >= currentDuration { cancelCrossfade(resetVolume: true) }
                return
            }
            prepareAudioSessionForPlayback()
            incomingPlayer.play()
            notePlaybackStarted()
            transitionStartedForCurrentEdge = true
            // Started after the fade began: fade in from here instead of jumping to the curve.
            transitionLateStartPosition = outgoingNow > fadeStart + 0.25 ? outgoingNow : nil
        }
        let lateFade = transitionLateStartPosition.map {
            min(max((outgoingNow - $0) / Self.crossfadeLateStartFadeSeconds, 0), 1)
        } ?? 1
        player.volume = Float(min(max(gains.outgoing, 0), 1)) * outputLevel
        incomingPlayer.volume = Float(min(max(gains.incoming * lateFade, 0), 1)) * outputLevel

        if outgoingNow >= fadeStart + fadeSeconds || outgoingNow >= currentDuration {
            finishCrossfade(to: nextIndex, row: next, completedNaturally: true)
        }
    }

    static let crossfadePrepareLeadSeconds: Double = 20
    static let crossfadeLateStartFadeSeconds: Double = 2

    /// The outgoing player's item time right now while it is playing; otherwise the observed
    /// position (a paused player's clock doesn't move).
    private func freshOutgoingTime(fallback: Double) -> Double {
        guard player.rate > 0 else { return fallback }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : fallback
    }

    private func startTransitionTicker() {
        guard transitionTicker == nil else { return }
        transitionTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.crossfadePlayer != nil else { self.transitionTicker = nil; return }
                guard self.isPlaying else { continue }
                self.updateCrossfade(position: self.player.currentTime().seconds)
            }
        }
    }

    @discardableResult
    func prepareCrossfadePlayer(for row: TrackRow, at nextIndex: Int) -> Bool {
        if crossfadePlayer != nil, crossfadeNextTrackId == row.track.id, crossfadeNextIndex == nextIndex {
            return true
        }

        cancelCrossfade(resetVolume: false)
        guard let asset = row.asset,
              asset.unsupportedReason == nil,
              // A Jamendo row must go through the ordinary resolve path at the natural boundary
              // instead of crossfading into its raw, unresolved locator (see `needsJamendoResolve`).
              !needsJamendoResolve(row),
              // Ogg Opus must be remuxed to CAF before it can be promoted; the natural boundary
              // falls back to the ordinary load path, which owns that preparation.
              !OpusPlaybackPreparation.isOpusAsset(asset),
              playbackDecision(for: asset) != .skipWiFiOnly else {
            return false
        }

        let built: (item: AVPlayerItem, loader: CachingResourceLoader?)?
        if let preloadedNextItem, preloadedNextTrackId == row.track.id {
            built = (preloadedNextItem, preloadedNextLoader)
            self.preloadedNextItem = nil
            preloadedNextTrackId = nil
            preloadedNextLoader = nil
        } else {
            built = ordinaryBuildItemHook?(asset) ?? buildItem(for: asset)
        }

        guard let built else { return false }
        applyEQ(to: built.item, row: row)

        let nextPlayer = makeCrossfadePlayer(built.item)
        nextPlayer.volume = 0
        crossfadePlayer = nextPlayer
        crossfadeNextTrackId = row.track.id
        crossfadeNextIndex = nextIndex
        crossfadeNextLoader = built.loader
        return true
    }

    func finishCrossfade(to nextIndex: Int, row: TrackRow, completedNaturally: Bool = false) {
        guard !crossfadeCompletionInFlight,
              let nextPlayer = crossfadePlayer,
              queue.indices.contains(nextIndex) else {
            return
        }
        crossfadeCompletionInFlight = true
        defer { crossfadeCompletionInFlight = false }
        transitionTicker?.cancel()
        transitionTicker = nil
        transitionLateStartPosition = nil
        // Finish crediting the outgoing track before the promoted player
        // replaces its item.
        flushListeningHistory()
        if completedNaturally {
            recordFinishedTrackForReview()
        }

        let oldPlayer = player
        let oldLoaders = loaders
        loaders.removeAll()

        if let obs = itemEndObserver {
            NotificationCenter.default.removeObserver(obs)
            itemEndObserver = nil
        }
        if let observer = timeObserver {
            oldPlayer.removeTimeObserver(observer)
            timeObserver = nil
        }
        timeControlCancellable = nil

        oldPlayer.pause()
        oldPlayer.replaceCurrentItem(with: nil)
        oldLoaders.forEach { $0.shutdown() }

        player = nextPlayer
        player.volume = outputLevel
        beginListeningHistory(for: row)
        observePromotedItemFailure(player.currentItem)
        // Architecture-review finding (I6): every item installed as current must get the same
        // observer set an ordinary load's `replaceItem` installs — a promoted crossfade item
        // was the one path that skipped the stall watcher, so a promoted-but-stuck item (never
        // confirms real progress) had no detector at all and would sit silently stalled forever.
        let generation = stallModel.beginLoad()
        if let loader = crossfadeNextLoader {
            loaders.append(loader)
        }
        crossfadePlayer = nil
        crossfadeNextTrackId = nil
        crossfadeNextIndex = nil
        crossfadeNextLoader = nil
        transitionStartedForCurrentEdge = false

        index = nextIndex
        // Reaching here always means continuing playback: either the fade already started it
        // (the ordinary `updateCrossfade` completion), or the caller is about to (the manual-
        // advance promotion), or it was promoted at a natural boundary specifically because it
        // was already confirmed `.readyToPlay`. Start it unconditionally rather than leaving a
        // promoted-but-never-started item parked at rate 0 with nothing watching it.
        if player.rate == 0 {
            prepareAudioSessionForPlayback()
            player.play()
            notePlaybackStarted()
        }
        isPlaying = true
        let seconds = player.currentTime().seconds
        currentTime = seconds.isFinite ? max(0, seconds) : 0
        if let rowDuration = row.track.durationSec {
            duration = rowDuration
        } else {
            let itemDuration = player.currentItem?.duration.seconds ?? 0
            duration = itemDuration.isFinite && itemDuration > 0 ? itemDuration : 0
        }
        if let item = player.currentItem {
            observeEnd(of: item)
        }
        addPeriodicObserver()
        observeTimeControlStatus()
        watchStallProgress(generation: generation, autoplay: true)
        updateNowPlaying()
        prefetchNext()
        preloadNextItem()
    }

    /// Explicit Next shares the natural-boundary handoff: when a prepared incoming item exists for
    /// the exact successor occurrence (`index` already points at it), promote it instead of
    /// cancelling it (which shuts down its loader) and cold-rebuilding. Returns false when there
    /// is nothing usable to promote so the caller falls back to `loadCurrent`.
    func promotePreparedCrossfadeForManualAdvance() -> Bool {
        guard let incoming = crossfadePlayer,
              crossfadeNextIndex == index,
              queue.indices.contains(index),
              crossfadeNextTrackId == queue[index].track.id,
              incoming.currentItem != nil,
              incoming.currentItem?.status != .failed else {
            // Start the fallback cold load from clean state, like an independent stop-then-play.
            cancelCrossfade(resetVolume: true)
            return false
        }
        cancelCatalogPlaybackLoad()
        if keepPlayingBoundaryState != .idle { resetKeepPlayingBoundary() }
        let row = queue[index]
        finishCrossfade(to: index, row: row)  // starts playback and arms stall-watch itself
        return player === incoming
    }

    /// Same failure detection `replaceItem` wires for ordinary loads, for crossfade-promoted items.
    func observePromotedItemFailure(_ item: AVPlayerItem?) {
        guard let item else { itemStatusCancellable = nil; return }
        itemStatusCancellable = player.observeItemStatus(item) { [weak self, weak item] status in
            guard let self, let item, status == .failed, self.player.currentItem === item else { return }
            if self.ordinaryJamendoLoad != nil {
                self.handleOrdinaryJamendoTerminalLoaderFailure(httpStatus: nil)
            } else if item is LocalPlayerItem {
                self.failLocalPlayback(.unreadableMedia)
            }
        }
    }

    func cancelCrossfade(resetVolume: Bool) {
        guard crossfadePlayer != nil || crossfadeNextLoader != nil || crossfadeNextIndex != nil else {
            if resetVolume { player.volume = outputLevel }
            return
        }
        crossfadePlayer?.pause()
        crossfadePlayer?.replaceCurrentItem(with: nil)
        crossfadePlayer = nil
        crossfadeNextTrackId = nil
        crossfadeNextIndex = nil
        crossfadeNextLoader?.shutdown()
        crossfadeNextLoader = nil
        crossfadeCompletionInFlight = false
        transitionStartedForCurrentEdge = false
        transitionTicker?.cancel()
        transitionTicker = nil
        transitionLateStartPosition = nil
        if resetVolume { player.volume = outputLevel }
    }

    func shutdownLoaders() {
        let oldLoaders = loaders
        loaders.removeAll()
        for loader in oldLoaders {
            loader.shutdown()
        }
    }
}
#endif
