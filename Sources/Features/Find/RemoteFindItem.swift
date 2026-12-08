import Foundation
import TonearmCore

/// One remote Find row selected for the Save / Add to playlist / Not
/// interested dialog. Shared by Jamendo, archive.org collections, and remote
/// library search hits so all three behave the same way.
struct RemoteFindItem: Identifiable, Equatable, Sendable {
    var source: Source
    var node: RemoteNode
    var title: String
    var subtitle: String?
    var artworkURL: String?

    var id: String { "\(source.id ?? -1):\(node.kind.rawValue):\(node.id)" }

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
    static func save(_ item: RemoteFindItem, appState: AppState) async -> TrackRow? {
        if item.source.kind == .jamendoGenre {
            return await appState.importJamendoTrackRow(node: item.node)
        }
        guard let provider = try? appState.remoteProvider(for: item.source),
              let resolved = try? await provider.resolve(node: item.node) else { return nil }
        let transient = RemoteTrackRowFactory.row(
            source: item.source, node: item.node, resolved: resolved, index: 0)
        return await appState.persistRemoteTrack(transient)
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
