import SwiftUI
import TonearmCore

/// A hand-picked, built-in archive.org collection shown as its own Find pill.
/// These are the public-domain / CC0 collections Platterhead has curated for
/// discovery; selecting one streams it directly without adding a persisted
/// library.
struct CuratedCollection: Identifiable, Equatable, Sendable {
    let id: String
    /// Short enough to fit in the horizontal Find pill rail.
    let pillTitle: String
    let collectionTitle: String
    let collectionSubtitle: String
    let identifier: String
    let artworkAsset: String
    /// A stable image used by playback surfaces (the album/Now Playing art).
    /// Three of these are archive.org's own item covers; the Musopen Chopin
    /// item only publishes a generated waveform, so it uses the public-domain
    /// Bisson portrait of Chopin from Wikimedia Commons instead.
    let artworkURL: String

    var url: String { "https://archive.org/details/\(identifier)" }

    static let all: [CuratedCollection] = [
        .init(id: "bach-wtc",
              pillTitle: "Bach: WTC",
              collectionTitle: "Bach: Well-Tempered Clavier, Book 1",
              collectionSubtitle: "Kimiko Ishizaka · public domain",
              identifier: "bach-well-tempered-clavier-book-1",
              artworkAsset: "CollectionBachWTC",
              artworkURL: "https://archive.org/download/bach-well-tempered-clavier-book-1/cover.jpg"),
        .init(id: "chopin",
              pillTitle: "Chopin",
              collectionTitle: "Chopin: Complete Collection",
              collectionSubtitle: "Musopen · public domain",
              identifier: "musopen-chopin",
              artworkAsset: "CollectionChopin",
              artworkURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/3/36/Fr%C3%A9d%C3%A9ric_Chopin_by_Bisson%2C_1849.png/1280px-Fr%C3%A9d%C3%A9ric_Chopin_by_Bisson%2C_1849.png"),
        .init(id: "beethoven",
              pillTitle: "Beethoven",
              collectionTitle: "Beethoven: Complete Piano Sonatas",
              collectionSubtitle: "Artur Schnabel · public domain",
              identifier: "lp_the-complete-piano-sonatas-on-thirteen-dis_ludwig-van-beethoven-artur-schnabel_0",
              artworkAsset: "CollectionBeethoven",
              artworkURL: "https://archive.org/download/lp_the-complete-piano-sonatas-on-thirteen-dis_ludwig-van-beethoven-artur-schnabel_0/lp_the-complete-piano-sonatas-on-thirteen-dis_ludwig-van-beethoven-artur-schnabel_0_itemimage.png"),
        .init(id: "goldberg",
              pillTitle: "Goldbergs",
              collectionTitle: "Bach: Open Goldberg Variations",
              collectionSubtitle: "Kimiko Ishizaka · CC0",
              identifier: "The_Open_Goldberg_Variations-11823",
              artworkAsset: "CollectionGoldberg",
              artworkURL: "https://archive.org/download/The_Open_Goldberg_Variations-11823/The_Open_Goldberg_Variations-11823.jpg"),
    ]
}

struct CuratedCollectionsFindView: View {
    let collection: CuratedCollection
    let query: String

    @EnvironmentObject private var appState: AppState
    @State private var nodes: [RemoteNode] = []
    @State private var source: Source?
    @State private var existingNodeIDs: Set<String> = []
    @State private var startingNodeID: String?
    @State private var state: LoadState = .idle

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleNodes: [RemoteNode] {
        guard !trimmedQuery.isEmpty else { return nodes }
        return nodes.filter { node in
            node.title.localizedCaseInsensitiveContains(trimmedQuery)
                || (node.metadata?.artist?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: collection.id) { await reload() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(collection.artworkAsset)
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.collectionTitle)
                    .font(Typography.callout)
                    .lineLimit(2)
                Text(collection.collectionSubtitle)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Link(destination: URL(string: collection.url)!) {
                Image(systemName: "safari")
                    .font(Typography.body)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("View on archive.org"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle, .loading:
            ProgressView()
                .tint(Palette.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(Text("Loading…"))
        case .failed:
            VStack(spacing: 10) {
                Text("Couldn't load this collection.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                Button("Retry") { Task { await reload() } }
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        case .empty:
            Text("No tracks in this collection.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        case .loaded:
            if visibleNodes.isEmpty {
                Text("No tracks in this collection.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(visibleNodes.enumerated()), id: \.element.id) { _, node in
                            Button {
                                guard let source else { return }
                                play(RemoteFindItem(source: source, node: node), nodeID: node.id)
                            } label: {
                                CuratedCollectionTrackRow(
                                    node: node,
                                    artworkAsset: collection.artworkAsset,
                                    isLoading: startingNodeID == node.id,
                                    isInLibrary: existingNodeIDs.contains(node.id))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Not interested", role: .destructive) {
                                    guard let source else { return }
                                    let item = RemoteFindItem(source: source, node: node)
                                    Task {
                                        await RemoteFindActions.markNotInterested(item, appState: appState)
                                        nodes.removeAll { $0.id == node.id }
                                        if nodes.isEmpty { state = .empty }
                                    }
                                }
                            }
                            .accessibilityIdentifier("find.collection.\(collection.id).track.\(node.id)")
                            Divider().overlay(Palette.hairline)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
                .accessibilityIdentifier("find.collection.\(collection.id).results")
            }
        }
    }

    private func play(_ item: RemoteFindItem, nodeID: String) {
        guard startingNodeID == nil else { return }
        startingNodeID = nodeID
        Task {
            let started = await RemoteFindActions.play(
                item, appState: appState, playlistName: collection.collectionTitle)
            if started { _ = existingNodeIDs.insert(nodeID) }
            startingNodeID = nil
        }
    }

    private func reload() async {
        state = .loading
        do {
            let preview = try await SourceService(preferFLAC: false).preview(from: collection.url)
            guard let item = preview.resolvedItem, !item.tracks.isEmpty else {
                nodes = []
                state = .empty
                return
            }
            let artwork = RemoteArtwork(
                id: collection.identifier,
                url: URL(string: collection.artworkURL))
            let source = Source(
                id: nil, kind: .iaItem, iaIdentifier: collection.identifier,
                originalURL: collection.url, title: item.title,
                addedAt: Date(), lastResolvedAt: Date(), followUpdates: false,
                licenseText: preview.licenseText, memberCapHit: false)
            nodes = item.tracks.map { track in
                let metadata = RemoteTrackMetadata(
                    title: track.title,
                    artist: track.artist ?? item.artist,
                    album: track.albumTitle ?? item.title,
                    albumArtist: track.albumArtist ?? item.artist,
                    trackNumber: track.trackNo,
                    discNumber: track.discNo,
                    durationSec: track.durationSec,
                    codec: track.codec,
                    sampleRate: track.sampleRate,
                    genre: track.genre,
                    year: track.year ?? item.year,
                    artwork: artwork)
                return RemoteNode(
                    id: track.remoteURL.absoluteString,
                    title: track.title,
                    path: track.remoteURL.absoluteString,
                    kind: .audio,
                    sizeBytes: track.sizeBytes,
                    durationSec: track.durationSec,
                    metadata: metadata)
            }
            let excluded = (try? await appState.store.excludedRemoteNodeIDs(
                sourceKind: .iaItem)) ?? []
            nodes.removeAll { excluded.contains($0.id) }
            existingNodeIDs = (try? await appState.store.remoteNodeIDsInLibrary(
                sourceKind: .iaItem, nodeIDs: nodes.map(\.id))) ?? []
            self.source = source
            state = nodes.isEmpty ? .empty : .loaded
        } catch {
            guard !Task.isCancelled else { return }
            nodes = []
            state = .failed
        }
    }
}

struct CuratedCollectionTrackRow: View {
    let node: RemoteNode
    let artworkAsset: String
    let isLoading: Bool
    var isInLibrary = false

    var body: some View {
        HStack(spacing: 9) {
            Image(artworkAsset)
                .resizable()
                .scaledToFill()
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title)
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(node.metadata?.artist ?? String(localized: "Unknown Artist"))
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
                if isInLibrary {
                    Text("Already in library")
                        .font(.caption2)
                        .foregroundStyle(Palette.accent)
                }
            }
            Spacer(minLength: 8)
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(Palette.accent)
                    .accessibilityLabel(Text("Starting track"))
            } else {
                Image(systemName: "ellipsis.circle")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim:
            "\(node.title), \(node.metadata?.artist ?? String(localized: "Unknown Artist"))\(isInLibrary ? String(localized: ", Already in library") : "")"))
        .accessibilityHint(Text("Plays this track and adds it to your Classical playlist"))
    }
}
