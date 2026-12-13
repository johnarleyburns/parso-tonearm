import Foundation
import ParsoAudioStreaming
import SwiftUI
import TonearmCore

extension AppState {
    private func watchTransferState(forID id: String) -> WatchTransferState? {
        switch watchJobStates[id] {
        case "queued", "resolving", "waitingForWiFi": return .queued
        case "transferring": return .sending
        case "sent": return .sent
        case "failed": return .failed
        default: return nil
        }
    }

    func watchGlyphState(for row: TrackRow) -> WatchGlyphState {
        watchGlyphState(forTrackID: PhoneWatchID.track(row.track).rawValue)
    }

    func watchGlyphState(forTrackID id: String) -> WatchGlyphState {
        WatchGlyph.state(trackKey: id, manifest: watchInstalledTrackIDs,
                         transferState: watchTransferState(forID: id), errorText: nil,
                         sendingProgress: liveWatchTransferFraction(forID: id))
    }

    /// Sender-side byte progress for a track WatchConnectivity is transferring to the watch right
    /// now, read straight off the session so the Now Playing ring closes as it goes.
    func liveWatchTransferFraction(forID id: String) -> Double? {
        cachedWatchTransferFractions[id]
    }

    /// Refreshes the `WCSession` transfer fraction map once per watch tick.
    /// `watchGlyphState` used to enumerate `WCSession.default.outstandingFileTransfers` for every
    /// row during body evaluation; on a large My Music list that is thousands of synchronous
    /// session walks per frame. The map is non-published, so this refresh does not invalidate
    /// rows by itself — the existing watch-state change comparison still decides when to publish.
    func refreshWatchTransferFractionsCache() {
        cachedWatchTransferFractions = PhoneWatchProtocolAdapter.activeAudioTransferFractions()
    }

    func watchAggregateState(for rows: [TrackRow]) -> (WatchGlyphState, Double) {
        let ids = rows.map { PhoneWatchID.track($0.track).rawValue }
        guard !ids.isEmpty else { return (.notOnWatch, 0) }
        let states = Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            watchTransferState(forID: id).map { (id, $0) }
        })
        return WatchGlyph.aggregateState(trackKeys: ids, manifest: watchInstalledTrackIDs,
                                         transferStates: states, errorTexts: [:])
    }
}

extension AppState {
    // MARK: - Watch

    func startWatchTransferTick() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                self.refreshWatchTransferFractionsCache()
                await self.watchRuntime.tick()
            }
        }
    }

    /// The pre-cutover name, kept because `WatchSettingsView` calls it. Now a reconcile nudge;
    /// the runtime's `onChange` publishes the derived state, so calling `refreshWatchStateFromRuntime`
    /// here as well would repeat the same projection.
    func refreshWatchState() async {
        await watchRuntime.tick()
    }

    func refreshWatchStateFromRuntime() {
        refreshWatchTransferFractionsCache()
        let wasReachable = watchSessionState == .reachable
        // `@Published` emits on every assignment, equal or not. Assigning all
        // of these unconditionally made the 5 s watch tick republish AppState
        // for the whole app even while the watch was idle, which re-evaluated
        // every root/list/menu that observes it. Only publish real changes.
        if watchInstalledTrackIDs != watchRuntime.installedTrackIDs {
            watchInstalledTrackIDs = watchRuntime.installedTrackIDs
        }
        if watchJobStates != watchRuntime.jobStateByTrackID {
            watchJobStates = watchRuntime.jobStateByTrackID
        }
        if watchTransferActiveCount != watchRuntime.activeJobCount {
            watchTransferActiveCount = watchRuntime.activeJobCount
        }
        if watchFailedCount != watchRuntime.failedJobCount {
            watchFailedCount = watchRuntime.failedJobCount
        }
        if watchInstalledBytes != watchRuntime.installedBytes {
            watchInstalledBytes = watchRuntime.installedBytes
        }
        let session = watchRuntime.sessionDisplayState
        if watchSessionState != session {
            watchSessionState = session
        }
        if !wasReachable && session == .reachable {
            ToastCenter.shared.success(String(localized: "Apple Watch connected"), icon: "applewatch", tag: "watch.connection")
        }
        if watchManagement != watchRuntime.management {
            watchManagement = watchRuntime.management
        }
    }

    @discardableResult
    func downloadToWatch(rows: [TrackRow]) async -> String? {
        var savedRows: [TrackRow] = []
        for row in rows {
            if row.id < 0 {
                guard let persisted = await persistRemoteTrack(row), persisted.id >= 0 else {
                    ToastCenter.shared.error("Couldn't save this track for Apple Watch", tag: "dl.watch")
                    return nil
                }
                savedRows.append(persisted)
            } else {
                savedRows.append(row)
            }
        }
        do {
            try await watchRuntime.downloadTracks(savedRows)
        } catch {
            ToastCenter.shared.error("Couldn't queue the Apple Watch download", tag: "dl.watch")
            refreshWatchStateFromRuntime()
            return nil
        }
        refreshWatchStateFromRuntime()
        ToastCenter.shared.info("Queued for Apple Watch", tag: "dl.watch")
        return savedRows.first.map { PhoneWatchID.track($0.track).rawValue }
    }

    func removeFromWatch(rows: [TrackRow]) async {
        await watchRuntime.removeTracks(rows)
        refreshWatchStateFromRuntime()
    }

    func removeTrackFromWatch(_ id: String) async {
        await watchRuntime.removeTrackFromWatch(id)
        refreshWatchStateFromRuntime()
    }

    func downloadAllToWatch(playlistId: Int64) async {
        await watchRuntime.downloadPlaylist(id: playlistId)
        refreshWatchStateFromRuntime()
    }

    func removeAllFromWatch() async {
        await watchRuntime.removeAll()
        refreshWatchStateFromRuntime()
    }

    /// The pre-cutover "re-send catalog" action is now "ask the watch to reconcile" — the watch
    /// pulls what it needs over the §5 protocol rather than being handed a mirror.
    func resendCatalogToWatch() async {
        await watchRuntime.requestReconciliation()
        refreshWatchStateFromRuntime()
    }

    func syncWatchMetadata() async -> WatchMetadataSyncResult {
        let result = await watchRuntime.synchronizeMetadata()
        refreshWatchStateFromRuntime()
        return result
    }

    // MARK: - Watch download management (Phase 8, P3/P4)

    func pauseWatchCollection(_ rootID: String) async {
        await watchRuntime.pauseRoot(rootID)
        refreshWatchStateFromRuntime()
    }

    func resumeWatchCollection(_ rootID: String) async {
        await watchRuntime.resumeRoot(rootID)
        refreshWatchStateFromRuntime()
    }

    func removeWatchCollection(_ rootID: String) async {
        await watchRuntime.removeRoot(rootID)
        refreshWatchStateFromRuntime()
    }

    func cancelWatchJob(_ requestID: String) async {
        await watchRuntime.cancelJob(requestID)
        refreshWatchStateFromRuntime()
    }

    func retryWatchJob(_ requestID: String) async {
        await watchRuntime.retryJob(requestID)
        refreshWatchStateFromRuntime()
    }

    func watchCollectionDetail(_ rootID: String) async -> PhoneWatchManagementPresenter.CollectionDetail? {
        await watchRuntime.collectionDetail(rootID)
    }

    /// Persist phone-authored art as a derivative-backed custom binding and nudge the active watch
    /// roots so the same desired-download reconciliation schedules its bytes.
}
