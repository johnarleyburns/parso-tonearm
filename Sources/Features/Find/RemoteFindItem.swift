import Foundation
import TonearmCore

/// One remote Find row. Shared by Jamendo, archive.org collections, radio, and
/// remote library search hits. Tapping one opens the shared detail sheet; the
/// selected action persists it and files it in the source's automatic playlist.
/// "Not interested" remains a long-press action.
struct RemoteFindItem: Identifiable, Equatable, Sendable {
    var source: Source
    var node: RemoteNode
    var title: String
    var subtitle: String?
    var artworkURL: String?

    var id: String { "\(source.id ?? -1):\(node.kind.rawValue):\(node.id)" }

    /// Artwork for the detail sheet. Prefer the provider's full artwork value
    /// (it may carry auth headers); fall back to the persisted public URL.
    var displayArtwork: RemoteArtwork? {
        if let artwork = node.metadata?.artwork, artwork.url != nil {
            return artwork
        }
        if let artworkURL, let url = URL(string: artworkURL) {
            return RemoteArtwork(url: url)
        }
        return nil
    }

    init(source: Source, node: RemoteNode, subtitle: String? = nil, artworkURL: String? = nil) {
        self.source = source
        self.node = node
        self.title = node.metadata?.title ?? node.title
        self.subtitle = subtitle ?? [node.metadata?.artist, node.metadata?.album]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        // Only persist artwork URLs that are public and durable. Subsonic's
        // cover-art URL embeds its auth token in the query string, and Plex/
        // Jellyfin URLs need transient headers; those must never be written to
        // the local blocklist database.
        if let artworkURL {
            self.artworkURL = artworkURL
        } else if source.kind == .jamendoGenre || source.kind == .iaItem {
            self.artworkURL = node.metadata?.artwork?.url?.absoluteString
        } else {
            self.artworkURL = nil
        }
    }
}

@MainActor
enum RemoteFindActions {
    /// Persist this item into the library and return the durable row. Jamendo
    /// imports go through its catalog-aware path so the same provider track
    /// can never become two library rows.
    static func save(_ item: RemoteFindItem,
                     appState: AppState,
                     prefetchBytes: Bool = true) async -> TrackRow? {
        if item.source.kind == .jamendoGenre, prefetchBytes {
            return await appState.importJamendoTrackRow(node: item.node)
        }
        guard let provider = try? appState.remoteProvider(for: item.source),
              let resolved = try? await provider.resolve(node: item.node) else { return nil }
        let transient = RemoteTrackRowFactory.row(
            source: item.source, node: item.node, resolved: resolved, index: 0)
        return await appState.persistRemoteTrack(
            transient, prefetchBytes: prefetchBytes)
    }

    /// Play Now from the shared detail sheet. Saves the remote item (so play
    /// history/favorites/queue restore have a durable row), files it in the
    /// source's automatic playlist, and starts it in the mini player without
    /// waiting for the full file to download.
    @discardableResult
    static func play(_ item: RemoteFindItem,
                     appState: AppState,
                     playlistName: String? = nil) async -> Bool {
        guard let (row, playlist) = await prepare(
            item, appState: appState, playlistName: playlistName) else { return false }
        AudioPlayer.shared.play(tracks: [row], startAt: 0, source: .source(item.source))
        if let playlist {
            ToastCenter.shared.info(
                String(localized: "Playing · added to \(playlist.title)"),
                icon: "play.circle.fill",
                tag: "find.play")
        }
        return true
    }

    /// Play Next from the shared detail sheet. The item is persisted first so
    /// the queue can restore it, but current playback is not interrupted.
    @discardableResult
    static func playNext(_ item: RemoteFindItem,
                         appState: AppState,
                         playlistName: String? = nil) async -> Bool {
        guard let (row, _) = await prepare(
            item, appState: appState, playlistName: playlistName) else { return false }
        AudioPlayer.shared.insertNext(row)
        return true
    }

    /// Add to Queue from the shared detail sheet. Appends to the existing
    /// unified queue without interrupting what is playing.
    @discardableResult
    static func addToQueue(_ item: RemoteFindItem,
                           appState: AppState,
                           playlistName: String? = nil) async -> Bool {
        guard let (row, _) = await prepare(
            item, appState: appState, playlistName: playlistName) else { return false }
        AudioPlayer.shared.appendToQueue(row)
        return true
    }

    /// Persists the remote item and files it in the source's automatic
    /// playlist. Returns the playable (freshened) row and that playlist.
    private static func prepare(
        _ item: RemoteFindItem,
        appState: AppState,
        playlistName: String?
    ) async -> (TrackRow, Playlist?)? {
        guard let row = await save(item, appState: appState, prefetchBytes: false) else {
            ToastCenter.shared.info(String(localized: "Couldn't start this track"))
            return nil
        }
        let playlist = await appState.addToAutomaticSourcePlaylist(
            row, sourceName: playlistName ?? item.source.title)
        let fresh = await appState.freshenedForPlayback(row)
        return (fresh, playlist)
    }

    static func markNotInterested(_ item: RemoteFindItem, appState: AppState) async {
        await appState.excludeFromFind(
            source: item.source,
            node: item.node,
            title: item.title,
            artist: item.node.metadata?.artist,
            album: item.node.metadata?.album,
            artworkURL: item.artworkURL)
    }
}
