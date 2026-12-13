#if !os(watchOS)
import Foundation
import AVFoundation
import Combine
import OSLog

private let appleMusicLog = Logger(subsystem: "guru.parso.tonearm", category: "AppleMusic")

extension AudioPlayer {
    // MARK: - Loading

    /// Starts or prepares an Apple Music queue item. `autoplay == false` is the
    /// restore path: it never contacts MusicKit, so an unavailable saved track
    /// is only reported when the user actually presses play or skips to it.
    func startAppleMusicLoad(
        row: TrackRow,
        occurrence: QueueOccurrenceID?,
        generation: Int,
        autoplay: Bool
    ) {
        playbackNotice = nil
        cancelCrossfade(resetVolume: true)
        shutdownLoaders()
        stallWatchTask?.cancel()
        stallWatchTask = nil
        appleMusicLoadTask?.cancel()
        appleMusicLoadTask = nil
        // Advancing from one Apple Music item to another must silence the old
        // MusicKit song before the new one is resolved. Otherwise a failed
        // preflight for the new item leaves the previous song audibly playing
        // while the queue/UI says playback did not start.
        appleMusicEngine?.stopAppleMusic()
        if let obs = itemEndObserver {
            NotificationCenter.default.removeObserver(obs)
            itemEndObserver = nil
        }
        itemStatusCancellable = nil
        localReadinessTask?.cancel()
        localReadinessTask = nil
        player.pause()
        (player.currentItem as? LocalPlayerItem)?.releaseLease()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        isStalled = false
        cacheState = .none
        cachePercent = 0
        cachedFraction = 0
        unplayableSkipCount = 0

        let startAt = max(
            0,
            pendingRestoreSeek?.seconds ?? (appleMusicNeedsLoad ? currentTime : 0))
        currentTime = startAt
        duration = row.track.durationSec ?? 0
        appleMusicLoadedSongID = nil
        appleMusicNeedsLoad = true

        guard let reference = row.appleMusicReference else {
            failAppleMusicPlayback(AppleMusicPlaybackError.trackUnavailable, row: row)
            return
        }
        guard let engine = appleMusicEngine else {
            failAppleMusicPlayback(
                AppleMusicPlaybackError.playbackFailed(String(localized: "Apple Music playback isn't available in this build.", bundle: .module)),
                row: row)
            return
        }

        if !autoplay {
            isLoadingCurrentTrack = false
            updateNowPlaying()
            persist(reason: .transportEvent)
            return
        }

        isLoadingCurrentTrack = true
        // MusicKit takes the Now Playing/remote slot before it starts so a
        // stale local payload never races the first Apple Music frame.
        bridge.setExternalPlaybackActive(true)
        appleMusicLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await engine.playAppleMusic(reference, startAt: startAt)
                guard !Task.isCancelled,
                      self.isCurrentAppleMusicOccurrence(occurrence, generation: generation) else {
                    return
                }
                self.appleMusicNeedsLoad = false
                self.appleMusicLoadedSongID = reference.songID
                self.isLoadingCurrentTrack = false
                self.duration = reference.duration ?? self.duration
                self.currentTime = startAt
                if !self.isPlaying {
                    self.isPlaying = true
                    self.notePlaybackStarted()
                }
                self.pendingRestoreSeek = nil
                self.updateNowPlaying()
                self.persist(reason: .transportEvent)
            } catch {
                guard !Task.isCancelled,
                      self.isCurrentAppleMusicOccurrence(occurrence, generation: generation) else {
                    return
                }
                self.failAppleMusicPlayback(error, row: row)
            }
        }
    }

    /// True only while the exact queue occurrence and load generation that
    /// requested MusicKit work are still current.
    func isCurrentAppleMusicOccurrence(
        _ occurrence: QueueOccurrenceID?,
        generation: Int
    ) -> Bool {
        guard catalogPlaybackLoadGeneration == generation,
              queueOccurrences.indices.contains(index),
              queueOccurrences[index] == occurrence,
              let current = currentTrack,
              current.isAppleMusic
        else { return false }
        return true
    }

    // MARK: - Transport

    func pauseAppleMusicPlayback() {
        guard currentIsAppleMusic else { return }
        if isLoadingCurrentTrack {
            // A pause during preparation must not let a late MusicKit start
            // begin audible playback after the user already paused.
            appleMusicLoadTask?.cancel()
            appleMusicLoadTask = nil
            appleMusicNeedsLoad = true
            appleMusicLoadedSongID = nil
            isLoadingCurrentTrack = false
            appleMusicEngine?.stopAppleMusic()
            bridge.setExternalPlaybackActive(false)
        } else {
            appleMusicEngine?.pauseAppleMusic()
        }
        isPlaying = false
        updateNowPlaying()
        persist(reason: .transportEvent)
    }

    func resumeAppleMusicPlayback() {
        guard currentIsAppleMusic else { return }
        playbackNotice = nil
        guard let row = currentTrack, let reference = row.appleMusicReference else {
            failAppleMusicPlayback(AppleMusicPlaybackError.trackUnavailable, row: currentTrack ?? rowForNotice())
            return
        }
        guard let engine = appleMusicEngine else {
            failAppleMusicPlayback(
                AppleMusicPlaybackError.playbackFailed(String(localized: "Apple Music playback isn't available in this build.", bundle: .module)),
                row: row)
            return
        }

        if appleMusicLoadedSongID == reference.songID {
            isLoadingCurrentTrack = true
            bridge.setExternalPlaybackActive(true)
            appleMusicLoadTask?.cancel()
            appleMusicLoadTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await engine.resumeAppleMusic()
                    guard !Task.isCancelled, self.currentIsAppleMusic else { return }
                    self.isLoadingCurrentTrack = false
                    if !self.isPlaying {
                        self.isPlaying = true
                        self.notePlaybackStarted()
                    }
                    self.updateNowPlaying()
                    self.persist(reason: .transportEvent)
                } catch {
                    guard !Task.isCancelled, self.currentIsAppleMusic else { return }
                    self.failAppleMusicPlayback(error, row: row)
                }
            }
        } else {
            // Paused restore or a seek while paused: resolve and start at the
            // position already reflected in `currentTime`.
            loadCurrent(autoplay: true)
        }
    }

    func seekAppleMusicPlayback(to seconds: Double) {
        guard currentIsAppleMusic else { return }
        currentTime = seconds
        if appleMusicLoadedSongID != nil {
            appleMusicEngine?.seekAppleMusic(to: seconds)
        }
        updateNowPlayingTime()
    }

    func stopAppleMusicPlaybackIfNeeded() {
        guard !currentIsAppleMusic else { return }
        guard appleMusicLoadedSongID != nil || appleMusicNeedsLoad || isLoadingCurrentTrack else { return }
        stopAppleMusicPlayback()
    }

    /// Stops MusicKit and returns the system Now Playing/remote slot to
    /// Tonearm. Idempotent.
    func stopAppleMusicPlayback() {
        appleMusicLoadTask?.cancel()
        appleMusicLoadTask = nil
        let hadSession = appleMusicLoadedSongID != nil || appleMusicNeedsLoad
        appleMusicLoadedSongID = nil
        appleMusicNeedsLoad = false
        isLoadingCurrentTrack = false
        isPlaying = false
        if hadSession {
            appleMusicEngine?.stopAppleMusic()
            bridge.setExternalPlaybackActive(false)
        }
    }

    // MARK: - Engine callbacks

    /// Real elapsed time from MusicKit's player. Ignored if the queue moved on
    /// or the current attempt already failed.
    public func appleMusicPlaybackProgress(time: Double, duration: Double) {
        guard currentIsAppleMusic,
              appleMusicLoadedSongID != nil || isLoadingCurrentTrack else { return }
        let clamped = time.isFinite ? max(0, time) : 0
        currentTime = clamped
        if duration.isFinite, duration > 0 {
            self.duration = duration
        }
        // Transport events (play/pause/seek) publish the elapsed/rate pair;
        // the system extrapolates from there. Updating the Now Playing payload
        // every 500 ms reset its progress animation and added needless
        // MediaPlayer IPC on each tick.
        persistTick()
    }

    /// MusicKit's actual pause/play state. This is the source of truth for
    /// buffering and interruptions, just like AVPlayer's timeControlStatus.
    /// Late callbacks from a failed or superseded attempt are ignored so the
    /// transport cannot say "playing" after the queue reported a failure.
    public func appleMusicPlaybackStateChanged(isPlaying: Bool) {
        guard currentIsAppleMusic,
              appleMusicLoadedSongID != nil || isLoadingCurrentTrack else { return }
        if isPlaying, !self.isPlaying {
            notePlaybackStarted()
        }
        self.isPlaying = isPlaying
        updateNowPlaying()
        if !isPlaying {
            persist(reason: .transportEvent)
        }
    }

    /// Natural end of the current Apple Music song. The unified queue advances
    /// exactly once; a duplicate callback from a superseded load is ignored.
    public func appleMusicPlaybackEnded() {
        guard currentIsAppleMusic, appleMusicLoadedSongID != nil else { return }
        appleMusicLoadedSongID = nil
        appleMusicNeedsLoad = false
        isPlaying = false
        appleMusicEngine?.stopAppleMusic()
        bridge.setExternalPlaybackActive(false)
        next()
    }

    /// The current Apple Music item could not be resolved or started. Never
    /// silently skips: the position stays put and the user gets an explicit
    /// notice when the attempt happened.
    public func failAppleMusicPlayback(_ error: Error, row: TrackRow) {
        let playbackError: AppleMusicPlaybackError
        if let typed = error as? AppleMusicPlaybackError {
            playbackError = typed
        } else {
            playbackError = .playbackFailed(
                (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        appleMusicLog.error(
            "Apple Music item \(row.track.id ?? -1, privacy: .public) \"\(row.track.title, privacy: .public)\" failed: \(String(describing: playbackError), privacy: .public)")

        appleMusicLoadTask?.cancel()
        appleMusicLoadTask = nil
        // A failed attempt must never leave MusicKit audio running behind a
        // blocking alert or a paused transport button.
        appleMusicEngine?.stopAppleMusic()
        appleMusicLoadedSongID = nil
        appleMusicNeedsLoad = true
        isLoadingCurrentTrack = false
        isPlaying = false
        isStalled = false
        bridge.setExternalPlaybackActive(false)
        let notice = PlaybackNotice.appleMusicFailure(title: row.track.title, error: playbackError)
        playbackNotice = notice
        networkSkipMessage = notice.message
        updateNowPlaying()
        persist(reason: .transportEvent)
    }

    private func rowForNotice() -> TrackRow {
        currentTrack ?? TrackRow(
            track: Track(
                id: -1, albumId: nil, sourceId: -1, title: "Apple Music",
                trackNo: nil, discNo: nil, durationSec: nil, codec: nil,
                sampleRate: nil, bitDepthOrBitrate: nil, sortKey: ""),
            album: nil, source: nil, asset: nil)
    }
}
#endif
