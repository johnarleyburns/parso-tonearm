#if !os(watchOS)
import Foundation
import TonearmCore
import TonearmWatchProtocol

/// Binds the §5 playback bridge to the phone's real `AudioPlayer`.
///
/// §1.2: connected playback *is* the phone playing, with the watch as a remote. So every method
/// here is a thin forward to `AudioPlayer` on the main actor, and the authoritative answer is always
/// read back from the player's published state through `WatchPlaybackSnapshotBuilder` — the watch
/// never trusts the command's optimistic view of what happened.
///
/// Unwired, like `PhoneWatchProtocolAdapter`: Phase 6 constructs it from `AppState` and hands it to
/// the coordinator. Kept in `Sources/App/Watch` because it touches `AudioPlayer`, which is compiled
/// only by the Xcode target; it holds no protocol logic and no `[String: Any]`.
@MainActor
public final class PhoneWatchPlaybackAdapter: PhoneWatchPlaybackBridge {
    private let player: AudioPlayer
    private let downloadedProvider: @Sendable () async -> Set<WatchTrackID>
    private let artworkBindingProvider: @Sendable (String) async -> (coverArtworkID: String?, customArtworkID: String?)
    /// Resolves the opaque playlist reference carried by a watch command back to the phone's
    /// persisted playlist so the queue retains its collection identity.
    private let playlistResolver: @Sendable (String) async -> Playlist?
    private var artworkColorCache: [String: String] = [:]

    public init(player: AudioPlayer,
                downloadedProvider: @escaping @Sendable () async -> Set<WatchTrackID> = { [] },
                artworkBindingProvider: @escaping @Sendable (String) async -> (coverArtworkID: String?, customArtworkID: String?) = { _ in (nil, nil) },
                playlistResolver: @escaping @Sendable (String) async -> Playlist? = { _ in nil }) {
        self.player = player
        self.downloadedProvider = downloadedProvider
        self.artworkBindingProvider = artworkBindingProvider
        self.playlistResolver = playlistResolver
    }

    public func snapshot(revision: Int64) async -> WatchPhonePlaybackSnapshot {
        // The Watch never mirrors or controls Apple Music. When MusicKit owns
        // the current item, report no session; otherwise project the unified
        // queue down to the rows the Watch is allowed to see and remap the
        // current index to the same local/remote track.
        guard let projection = WatchPlaybackQueueProjection.project(
            queue: player.queue, index: player.index)
        else {
            return WatchPlaybackSnapshotBuilder.build(.init(
                revision: revision,
                source: .none,
                isPlaying: false,
                queue: [],
                index: 0,
                elapsedSeconds: 0,
                anchorDate: Date(),
                shuffleEnabled: player.shuffle,
                repeatMode: Self.watchRepeat(player.repeatMode),
                volume: Double(player.outputLevel)))
        }

        let downloaded = await downloadedProvider()
        var queue: [WatchTrackSummary] = []
        for row in projection.queue {
            let binding = await artworkBindingProvider(PhoneWatchID.track(row.track).rawValue)
            queue.append(PhoneWatchProjection.trackSummary(from: row, downloadedOnWatch: downloaded,
                                                           coverArtworkID: binding.coverArtworkID,
                                                           customArtworkID: binding.customArtworkID))
        }
        let input = WatchPlaybackSnapshotBuilder.Input(
            revision: revision,
            source: queue.isEmpty ? .none : .localLibrary,
            // `isAdvancing` (not the raw, optimistic `isPlaying`) so the watch never reports
            // "playing" during a buffering stall — matches the home-screen widget
            // (WidgetSnapshotPublisher.swift), which already uses this derived value.
            isPlaying: player.isAdvancing,
            queue: queue,
            index: projection.index,
            elapsedSeconds: player.currentTime,
            anchorDate: Date(),
            collection: collectionRef(for: player.queueSource),
            collectionTitle: collectionTitle(for: player.queueSource),
            shuffleEnabled: player.shuffle,
            repeatMode: Self.watchRepeat(player.repeatMode),
            volume: Double(player.outputLevel),
            artworkColorHex: await artworkColorHex())
        return WatchPlaybackSnapshotBuilder.build(input)
    }

    /// Average artwork colour for the current track as `#RRGGBB`, cached per track so a 1 Hz
    /// snapshot poll doesn't re-render artwork (watch redesign §6.2).
    private func artworkColorHex() async -> String? {
        guard player.queue.indices.contains(player.index) else { return nil }
        let row = player.queue[player.index]
        let key = PhoneWatchID.track(row.track).rawValue
        if let cached = artworkColorCache[key] { return cached }
        guard let image = await ArtworkService.shared.thumbnail(forTrackRow: row, maxDimension: 64) else {
            return nil
        }
        let hex = Self.hex(ArtworkService.dominantColor(from: image))
        if artworkColorCache.count > 64 { artworkColorCache.removeAll() }
        artworkColorCache[key] = hex
        return hex
    }

    private static func hex(_ color: PlatformColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    public func play(_ tracks: [TrackRow], startIndex: Int,
                     collection: WatchCollectionRef?, collectionTitle: String?) async {
        // Resolve the collection before starting playback. Starting with `.library` and repairing
        // the source afterward races the first now-playing snapshot and loses the playlist on the
        // watch.
        let resolvedPlaylist: Playlist?
        if let collection, collection.kind == .playlist {
            resolvedPlaylist = await playlistResolver(collection.id)
        } else {
            resolvedPlaylist = nil
        }
        player.play(tracks: tracks, startAt: startIndex,
                    source: PhoneWatchPlaybackSource.queueSource(for: collection,
                                                                 playlist: resolvedPlaylist))
    }

    public func setPlaying(_ playing: Bool) async {
        if playing { player.resumePlayback() } else { player.pausePlayback() }
    }

    public func togglePlayPause() async { player.togglePlayPause() }

    public func advance(by offset: Int) async {
        if offset >= 0 { player.next() } else { player.previous() }
    }

    public func jump(toIndex index: Int) async { player.skipToIndex(index) }

    public func seek(toSeconds seconds: Double) async { player.seek(to: seconds) }

    public func setShuffle(_ enabled: Bool) async { player.shuffle = enabled }

    public func setRepeat(_ mode: TonearmWatchProtocol.WatchRepeatMode) async {
        player.repeatMode = Self.playerRepeat(mode)
    }

    public func setVolume(_ level: Double) async { player.setOutputLevel(Float(level)) }

    // MARK: - Mapping

    private static func watchRepeat(_ mode: RepeatMode) -> TonearmWatchProtocol.WatchRepeatMode {
        switch mode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }

    private static func playerRepeat(_ mode: TonearmWatchProtocol.WatchRepeatMode) -> RepeatMode {
        switch mode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }

    private func collectionRef(for source: QueueSource) -> WatchCollectionRef? {
        guard case .playlist(let playlist) = source, playlist.id != nil else { return nil }
        return WatchCollectionRef(kind: .playlist, id: PhoneWatchID.playlist(playlist))
    }

    private func collectionTitle(for source: QueueSource) -> String? {
        switch source {
        case .playlist(let playlist): playlist.title
        case .source(let s): s.title
        default: nil
        }
    }
}
#endif
