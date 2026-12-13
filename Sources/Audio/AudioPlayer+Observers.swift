#if !os(watchOS)
import Foundation
import AVFoundation
import ParsoAudioStreaming
import Combine
import Network

extension AudioPlayer {
    // MARK: - Observers

    func addPeriodicObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            Task { @MainActor in
                // MusicKit reports Apple Music elapsed time through its own
                // engine callback; a stale AVPlayer item must never overwrite it.
                guard !self.currentIsAppleMusic else { return }
                let previous = self.currentTime
                self.currentTime = time.seconds
                if let chosen = PlaybackDisplayPolicy.effectiveDuration(
                    libraryKnown: self.currentTrack?.track.durationSec,
                    itemEstimate: self.player.currentItem?.duration.seconds) {
                    self.duration = chosen
                }
                self.updateCrossfade(position: time.seconds)
                if time.seconds > 0 && time.seconds != previous {
                    self.stallModel.confirmPlayback(generation: self.stallModel.loadGeneration)
                }
                self.refreshCacheState()
                // The system extrapolates elapsed time from the rate/elapsed
                // pair already published on transport events; rewriting the
                // Now Playing payload twice a second reset its progress
                // animation and did MediaPlayer IPC on every tick.

                // F3: persist on tick (throttled to ≥1 write/s inside persistTick)
                // F5: seek confirmation for restore — only while the pending target still
                // describes the occurrence actually loaded right now (see `pendingRestoreSeek`'s
                // doc comment: a different track must never inherit a stale restore target).
                if let pending = self.pendingRestoreSeek {
                    guard self.queueOccurrences.indices.contains(self.index),
                          self.queueOccurrences[self.index] == pending.occurrence else {
                        self.pendingRestoreSeek = nil
                        return
                    }
                    let target = pending.seconds
                    let pos = time.seconds
                    if self.player.isItemReady(self.player.currentItem),
                       abs(pos - target) > 2 {
                        // Re-issue the seek
                        let cmTime = CMTime(seconds: target, preferredTimescale: 600)
                        await self.player.seek(to: cmTime,
                                         toleranceBefore: .zero,
                                         toleranceAfter: .zero)
                    } else if abs(pos - target) <= 2 {
                        self.pendingRestoreSeek = nil
                        self.persist(reason: .restoreCommit)
                    }
                    // While pending, report target for persistence purposes
                    self.currentTime = target
                    // Restoring to a saved position is not listening to the
                    // skipped section; move the credit anchor with the seek.
                    self.seekListeningHistory(to: target)
                }

                if self.pendingRestoreSeek == nil {
                    self.updateListeningHistory(position: self.currentTime, isPlaying: self.isPlaying)
                } else {
                    self.seekListeningHistory(to: self.currentTime)
                }
                self.persistTick()
            }
        }
    }

    /// Observes the player's true playback state (Fix 1). `timeControlStatus` is
    /// the ground truth: manual `isPlaying` flips can't see buffering stalls on
    /// remote streams, which made self-advancing progress sprint ahead while
    /// audio was actually frozen. Re-subscribed after crossfade swaps
    /// the player instance.
    func observeTimeControlStatus() {
        // Combine's KVO `.publisher(for:)` needs a concrete `NSObject`-rooted keypath, so it can't
        // be called through the `any PlayerEngine` existential. Real production and every test that
        // needs genuine AVPlayer behavior always construct a real `AVPlayer`, so this cast succeeds
        // for them with no change in behavior; a fake-backed instance has no KVO to observe, and
        // nothing that uses one depends on this side effect firing.
        guard let avPlayer = player as? AVPlayer else { return }
        timeControlCancellable = avPlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.handleTimeControlChange(self.player.timeControlStatus)
                }
            }
    }

    func handleTimeControlChange(_ status: AVPlayer.TimeControlStatus) {
        guard !isAmbient, !currentIsAppleMusic else { return }
        let wasAdvancing = isAdvancing
        let wasPlaying = isPlaying
        switch status {
        case .playing:
            isPlaying = true
            isStalled = false
        case .waitingToPlayAtSpecifiedRate:
            isStalled = true
        case .paused:
            if crossfadePlayer == nil {
                isPlaying = false
            }
            isStalled = false
        @unknown default:
            break
        }
        if isAdvancing != wasAdvancing || isPlaying != wasPlaying {
            updateNowPlaying()
        }
    }

    func refreshCacheState() {
        if currentTrack?.asset?.kind == .appleMusic {
            cacheState = .none
            cachePercent = 0
            cachedFraction = 0
            return
        }
        guard let asset = currentTrack?.asset, asset.kind == .remote,
              let urlString = remoteURLString(for: asset), let remote = URL(string: urlString) else {
            if currentTrack?.asset?.kind == .remote {
                cacheState = .none
                cachePercent = 0
                cachedFraction = 0
            } else {
                cacheState = .cached
                cachePercent = 100
                cachedFraction = 1
            }
            return
        }
        let key = AudioCache.key(for: remote)
        // Real report: the "% cached" display got stuck on the PREVIOUS track's value after
        // skipping — this fires every 0.5s with no cancellation or staleness check, so a slow
        // lookup for an old track could resolve and overwrite the display after a newer track had
        // already loaded and set its own (correct) state. Capture the track this lookup is for
        // and refuse to apply a result once that track is no longer current.
        let trackId = currentTrack?.track.id
        // `[weak self]`: this fires every 0.5s while advancing and awaits the real `AudioCache`
        // actor, which can queue behind other instances' calls on a busy runner. An unweakened
        // capture here would keep `self` (and everything it owns — a real `AVPlayer`,
        // `NWPathMonitor`, etc.) alive for as long as this task sits queued, even after its test
        // has otherwise finished and every other reference to this player has gone away.
        Task { [weak self] in
            guard let self else { return }
            var state = CacheGlyphState.of(await AudioCache.shared.meta(for: key))
            // "Cached" only if the exact local artifact is playable audio (same predicate as playback).
            if state == .cached, AudioCache.playableCompleteBlobURL(for: remote) == nil { state = .none }
            let map = await AudioCache.shared.rangeMap(for: key)
            let total = await AudioCache.shared.totalBytes(for: key) ?? 0
            await MainActor.run {
                guard self.currentTrack?.track.id == trackId else { return }
                if self.cacheState != state { self.cacheState = state }
                let fraction: Double
                if state == .cached {
                    fraction = 1
                } else if total > 0 {
                    fraction = min(1, Double(map.totalBytes()) / Double(total))
                } else {
                    fraction = self.cachedFraction
                }
                let percent = Int((fraction * 100).rounded())
                if self.cachedFraction != fraction { self.cachedFraction = fraction }
                if self.cachePercent != percent { self.cachePercent = percent }
            }
        }
    }
}
#endif
