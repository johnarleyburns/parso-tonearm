import Foundation
import TonearmCore

/// Follow/unfollow and episode persistence for Apple's public podcast
/// catalog. A show is one `.podcast` source; its episodes are ordinary remote
/// tracks, so playback, history, favorites, downloads and queue restore stay
/// on the paths the rest of the app already uses.
@MainActor
extension AppState {
    var followedPodcastSources: [Source] {
        sources.filter { $0.kind == .podcast }
    }

    func podcastSource(for show: ApplePodcastShow) -> Source? {
        followedPodcastSources.first { $0.iaIdentifier == show.id }
    }

    @discardableResult
    func followPodcast(_ show: ApplePodcastShow) async -> Source? {
        if let existing = podcastSource(for: show) { return existing }
        if let found = (try? await store.allSources())?.first(where: {
            $0.kind == .podcast && $0.iaIdentifier == show.id
        }) {
            return found
        }
        let source = Source(
            id: nil,
            kind: .podcast,
            iaIdentifier: show.id,
            originalURL: show.feedURL?.absoluteString,
            title: show.title,
            addedAt: Date(),
            lastResolvedAt: Date(),
            followUpdates: true,
            licenseText: String(localized: "Apple Podcasts catalog"),
            memberCapHit: false)
        guard let inserted = try? await store.insertSource(source) else { return nil }
        await reload()
        return inserted
    }

    func unfollowPodcast(_ source: Source) async {
        await removeLibrary(source)
    }

    /// A transient source is enough for `RemoteFindActions.play`; its persist
    /// step reuses an existing followed show or inserts this one, so playing
    /// an episode also makes the show appear in My Music > Podcasts.
    func podcastSourceForPlayback(_ show: ApplePodcastShow) -> Source {
        podcastSource(for: show) ?? Source(
            id: nil,
            kind: .podcast,
            iaIdentifier: show.id,
            originalURL: show.feedURL?.absoluteString,
            title: show.title,
            addedAt: Date(),
            lastResolvedAt: nil,
            followUpdates: true,
            licenseText: String(localized: "Apple Podcasts catalog"),
            memberCapHit: false)
    }

    func podcastNode(show: ApplePodcastShow,
                     episode: ApplePodcastEpisode,
                     index: Int) -> RemoteNode {
        let artworkURL = show.artworkURL ?? episode.artworkURL
        let year = episode.publishedAt.map { Calendar.current.component(.year, from: $0) }
        let ext = episode.audioURL.pathExtension.lowercased()
        let contentType: String?
        switch ext {
        case "m4a", "aac", "mp4": contentType = "audio/mp4"
        case "mp3", "mpga": contentType = "audio/mpeg"
        case "wav": contentType = "audio/wav"
        default: contentType = nil
        }
        return RemoteNode(
            id: episode.id,
            title: episode.title,
            path: episode.audioURL.absoluteString,
            kind: .audio,
            sizeBytes: nil,
            durationSec: episode.durationSec,
            metadata: RemoteTrackMetadata(
                title: episode.title,
                artist: show.publisher ?? episode.publisher,
                album: show.title,
                albumArtist: show.publisher,
                trackNumber: index + 1,
                durationSec: episode.durationSec,
                codec: ext.isEmpty ? nil : ext.uppercased(),
                genre: show.genre,
                year: year,
                artwork: artworkURL.map { RemoteArtwork(id: show.id, url: $0) }),
            contentType: contentType)
    }

    func podcastFindItem(show: ApplePodcastShow,
                         episode: ApplePodcastEpisode,
                         index: Int) -> RemoteFindItem {
        let node = podcastNode(show: show, episode: episode, index: index)
        let source = podcastSourceForPlayback(show)
        return RemoteFindItem(
            source: source,
            node: node,
            subtitle: [show.title, episode.publisher ?? show.publisher]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " · "),
            artworkURL: (show.artworkURL ?? episode.artworkURL)?.absoluteString)
    }

    func podcastShow(from source: Source) -> ApplePodcastShow {
        ApplePodcastShow(
            id: source.iaIdentifier ?? "",
            title: source.title,
            publisher: nil,
            artworkURL: nil,
            feedURL: source.originalURL.flatMap(URL.init(string:)),
            genre: nil,
            episodeCount: nil,
            appleURL: source.iaIdentifier.flatMap {
                URL(string: "https://podcasts.apple.com/podcast/id\($0)")
            })
    }
}
