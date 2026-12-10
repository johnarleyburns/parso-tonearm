import Foundation
import TonearmCore

/// Builds the shared detail sheet for a remote Find hit. The item is persisted
/// only when the user chooses Play Now, Play Next, or Add to Queue; opening the
/// sheet itself never starts playback or downloads the file.
@MainActor
enum FindTrackDetails {
    static func remote(
        _ item: RemoteFindItem,
        appState: AppState,
        playlistName: String? = nil,
        location: String? = nil
    ) -> TrackDetail {
        let artwork: TrackDetail.Artwork
        if let remoteArtwork = item.displayArtwork, remoteArtwork.url != nil {
            artwork = .remote(remoteArtwork)
        } else {
            artwork = .none
        }

        return TrackDetail(
            id: item.id,
            title: item.title,
            artist: item.node.metadata?.artist ?? item.subtitle,
            duration: item.node.metadata?.durationSec ?? item.node.durationSec,
            location: location ?? PlaybackDisplayPolicy.providerName(for: item.source),
            artwork: artwork,
            source: .actions(TrackDetailActions { action in
                switch action {
                case .playNow:
                    _ = await RemoteFindActions.play(
                        item, appState: appState, playlistName: playlistName)
                case .playNext:
                    _ = await RemoteFindActions.playNext(
                        item, appState: appState, playlistName: playlistName)
                case .addToQueue:
                    _ = await RemoteFindActions.addToQueue(
                        item, appState: appState, playlistName: playlistName)
                }
            }))
    }
}
