#if !os(watchOS)
import Foundation
import AVFoundation
import ParsoAudioStreaming
import Combine

extension AudioPlayer {
    // MARK: - Session / Remote

    func observeNetworkPath() {
        pathMonitor.pathUpdateHandler = { [weak self] isExpensive in
            Task { @MainActor in
                self?.pathIsExpensive = isExpensive
            }
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }

    func resume() {
        if currentIsAppleMusic {
            resumeAppleMusicPlayback()
            return
        }
        seekToStartIfAtEnd()
        prepareAudioSessionForPlayback()
        player.play()
        isPlaying = true
        notePlaybackStarted()
        updateNowPlaying()
    }
    func pause() {
        if currentIsAppleMusic {
            pauseAppleMusicPlayback()
            return
        }
        // Credit the final partial tick before `isPlaying` flips false. Every
        // pause path funnels here: the transport button, lock-screen command,
        // route change and sleep timer.
        finishListeningHistoryForPause()
        catalogPlaybackAutoplay = false
        stallWatchTask?.cancel()
        stallWatchTask = nil
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    /// Nudges output volume by `delta`, clamped to [0, 1] — the Mac
    /// Playback menu's Increase/Decrease Volume commands (native-mac-
    /// app-plan.md §3, mockup §m-playback). No UI elsewhere in the app
    /// exposes a volume control today; this is real, not a placeholder —
    /// it drives the same `AVPlayer.volume` crossfade already reads/writes.
    public func adjustVolume(by delta: Float) {
        setOutputLevel(outputLevel + delta)
    }

    /// Sets the player's output level (0...1). Used by the watch Crown on the iPhone-target Now
    /// Playing; during a crossfade the next gain update re-applies the curve scaled by this level.
    public func setOutputLevel(_ level: Float) {
        let clamped = level.isFinite ? min(max(level, 0), 1) : 1
        outputLevel = clamped
        if crossfadePlayer == nil { player.volume = clamped }
    }

    /// AVPlayer never auto-rewinds: once an item plays to
    /// `AVPlayerItemDidPlayToEndTime` (the normal way a queue that isn't
    /// auto-extended — e.g. the Mood Starter Jamendo queue, which "Keep
    /// Playing" doesn't extend — reaches a real end with `repeatMode ==
    /// .off`), `currentItem` is left parked at its own duration. Calling
    /// `.play()` on an item already at its end is a no-op — real report:
    /// "the Jamendo track plays once, then pressing play again does
    /// nothing." Reproducible with any track whose queue actually ends
    /// (not just Jamendo), but Jamendo's non-extending queue is the
    /// common way to hit a genuine end in practice.
    func seekToStartIfAtEnd() {
        guard let item = player.currentItem else { return }
        // Real report: still hit this "plays once, then dead" symptom on a
        // build that already had the item.duration-based check below. Root
        // cause: AVPlayerItem's OWN duration can be unreliable for a
        // network-streamed asset served through CachingResourceLoader — it
        // depends on AVFoundation having parsed enough of the container to
        // know a real duration (e.g. an MP3's VBR header), which isn't
        // guaranteed for every remote track, Jamendo included. `self.
        // duration` (AudioPlayer+Loading.swift's loadCurrent, set directly
        // from the track's own library metadata) is always known and
        // doesn't depend on that parsing, so prefer it and only fall back
        // to the item's own value when a track genuinely has no known
        // duration at all.
        let knownDuration = self.duration > 0 ? self.duration : item.duration.seconds
        guard knownDuration.isFinite, knownDuration > 0 else { return }
        if item.currentTime().seconds >= knownDuration - 0.1 {
            player.seek(to: .zero)
            currentTime = 0
            seekListeningHistory(to: 0)
        }
    }

    func updateNowPlaying() {
        guard currentTrack != nil else {
            bridge.clearNowPlaying()
            return
        }
        persist(reason: .transportEvent)
        bridge.refreshNowPlaying(self)
    }

    func updateNowPlayingTime() {
        bridge.refreshNowPlayingTime(self)
    }

    // MARK: - Queue persistence (Fix 2)

    /// Persists the queue/position to the App Group on the same discrete events
    /// that publish now-playing info, so an intent-launched suspended app can
    /// rebuild the player instead of no-oping on an empty queue.
    internal func persistPlaybackState() {
        guard !isAmbient else { return }
        var ids: [Int64] = []
        var syncIDs: [String?] = []
        var provenance: [KeepPlayingProvenance?] = []
        var currentIndex = 0
        for (position, entry) in queueEntries.enumerated() {
            let row = entry.row
            guard let id = row.track.id, id > 0 else { continue }
            if position == index { currentIndex = ids.count }
            ids.append(id)
            syncIDs.append(row.track.syncID)
            provenance.append(entry.provenance)
        }
        guard !ids.isEmpty else {
            persistor.stateStore.clear()
            return
        }
        persistor.stateStore.save(PlaybackStateSnapshot(
            trackIDs: ids,
            trackSyncIDs: syncIDs,
            currentIndex: currentIndex,
            elapsed: currentTime,
            isPlaying: isPlaying,
            savedAt: Date(),
            keepPlayingProvenance: provenance.contains { $0 != nil } ? provenance : nil
        ))
    }

    /// Single persistence funnel. Builds a snapshot, then delegates to the
    /// injectable `persistor` (admission policy + composite store).
    internal func persist(reason: PlaybackWriteReason) {
        guard !isAmbient else { return }
        guard !isRestoring else { return }

        var ids: [Int64] = []
        var syncIDs: [String?] = []
        var provenance: [KeepPlayingProvenance?] = []
        var currentIndex = 0
        for (position, entry) in queueEntries.enumerated() {
            let row = entry.row
            guard let id = row.track.id, id > 0 else { continue }
            if position == index { currentIndex = ids.count }
            ids.append(id)
            syncIDs.append(row.track.syncID)
            provenance.append(entry.provenance)
        }

        if ids.isEmpty {
            persistor.save(candidate: nil, reason: reason)
            return
        }

        let candidate = PlaybackStateSnapshot(
            trackIDs: ids,
            trackSyncIDs: syncIDs,
            currentIndex: currentIndex,
            elapsed: currentTime,
            isPlaying: isPlaying,
            savedAt: Date(),
            keepPlayingProvenance: provenance.contains { $0 != nil } ? provenance : nil
        )

        persistor.save(candidate: candidate, reason: reason)
    }

    /// Called from the periodic tick.  The AVPlayer time observer is the source
    /// of truth for elapsed time, but `isAdvancing` can briefly lag during
    /// buffering, route changes, or a crossfade swap.  Dropping those ticks is
    /// exactly how a crash can lose the last few seconds, so persist whenever a
    /// real current-time sample arrived and let the admission policy reject
    /// stale snapshots.
    internal func persistTick() {
        guard currentTrack != nil, currentTime.isFinite, currentTime >= 0 else { return }
        let now = Date()
        guard now.timeIntervalSince(persistor.lastPersistAt) >= 1.0 else { return }
        persist(reason: .tick)
    }

    /// Exact, unthrottled persist for lifecycle events (app background /
    /// inactive). Admission still applies (G3: tick/background may not regress).
    public func persistNow() {
        persist(reason: .background)
    }

    /// Guarantees the persisted queue is restored before executing `action`, so
    /// cold-launch control surfaces (Siri intents, deep links, lock-screen
    /// commands) work from an empty-player state (F6).
    ///
    /// `resumingPlayback` is the remote-play gate: when this call had to restore
    /// the queue, a snapshot saved while paused is restored but not started.
    /// Once a real Tonearm start clears that restored-paused intent, an
    /// explicit play after an in-app pause still resumes.
    public func withRestoredQueue(
        resumingPlayback: Bool = false,
        _ action: @MainActor () -> Void
    ) async {
        let outcome: QueueRestoreOutcome
        if queue.isEmpty, !isAmbient {
            outcome = await restorePersistedQueue()
        } else if let restoredQueueWasPlaying {
            // The launch-time restore already ran (AppState.bootstrap). Keep
            // honoring the snapshot's paused intent until a real Tonearm
            // start replaces it; only then does this become an ordinary live
            // queue that an explicit remote play may resume.
            outcome = .restored(wasPlaying: restoredQueueWasPlaying)
        } else {
            outcome = .alreadyLoaded
        }
        if resumingPlayback, !RemotePlayCommandPolicy.shouldResume(after: outcome) {
            return
        }
        action()
    }

    /// Rebuilds the queue from the persisted state (paused, no autoplay) when the
    /// player is empty. Runs at most once per process; concurrent callers await
    /// the same restore. The returned outcome lets remote transport distinguish
    /// "the queue was already live" from "this is a previously paused snapshot".
    @discardableResult
    public func restorePersistedQueue() async -> QueueRestoreOutcome {
        if let restoreTask {
            return await restoreTask.value
        }
        let task = Task { await performQueueRestore() }
        restoreTask = task
        return await task.value
    }

    /// Resets the once-per-process restore guard so tests can re-run
    /// `restorePersistedQueue()` without restarting the process.
    /// Also clears the restore task so the next call can retry (F5 retry).
    /// Also cancels any in-flight Keep Playing extension: `AudioPlayer` is a
    /// process-wide singleton shared across every test in a run, so a
    /// leaked, un-cancelled extension `Task` from one test could otherwise
    /// resolve during a completely unrelated later test and mutate its
    /// state (queue, `keepPlayingAutoAddedTrackIDs`, the fallback reason).
    internal func resetRestoreForTesting() {
        restoreTask = nil
        restoredQueueWasPlaying = nil
        keepPlayingExtensionTask?.cancel()
        keepPlayingExtensionTask = nil
        keepPlayingExtensionInFlight = false
        cancelCatalogPlaybackLoad()
        resetKeepPlayingBoundary()
    }

    internal func performQueueRestore() async -> QueueRestoreOutcome {
        guard queue.isEmpty, !isAmbient else { return .alreadyLoaded }
        restoredQueueWasPlaying = nil
        guard let saved = await persistor.loadBest(), !saved.trackIDs.isEmpty else {
            return .unavailable
        }

        let plan = await QueueRestorePlanner.plan(
            saved: saved,
            resolveByID: { id in try? await LibraryStore.shared.trackRow(id: id) },
            resolveBySyncID: { syncID in try? await LibraryStore.shared.trackRow(syncID: syncID) }
        )

        guard let plan, !plan.rows.isEmpty, queue.isEmpty, !isAmbient else {
            // Retry: if nothing was restored, allow a second attempt later
            // (needed when a later restore attempt can still succeed, F8).
            restoreTask = nil
            return .unavailable
        }

        isRestoring = true
        pendingRestoreSeek = nil

        queueEntries = plan.rows.enumerated().map { offset, row in
            guard let p = plan.provenance[offset] else { return PlaybackQueueEntry(row: row, origin: .context) }
            return PlaybackQueueEntry(row: row, origin: .keepPlaying(p.reason),
                                      mixBPM: p.bpm, mixCamelotKey: p.camelotKey)
        }
        index = plan.startIndex
        let restoredOccurrence = queueOccurrences.indices.contains(index) ? queueOccurrences[index] : nil
        loadCurrent(autoplay: false)

        // Set currentTime to the seek target immediately so persist during the
        // seek window is accurate. Seek with zero tolerance for precision.
        currentTime = plan.seekTo
        if plan.seekTo > 0, let restoredOccurrence {
            let cmTime = CMTime(seconds: plan.seekTo, preferredTimescale: 600)
            await player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
            pendingRestoreSeek = (restoredOccurrence, plan.seekTo)
        }

        isRestoring = false

        restoredQueueWasPlaying = saved.isPlaying
        if pendingRestoreSeek == nil {
            persist(reason: .restoreCommit)
        }
        return .restored(wasPlaying: saved.isPlaying)
    }
}
#endif
