import Foundation
import SwiftUI
import TonearmCore

/// One umbrella for the four curated classical works. Owner request: the
/// Find pill rail should show a single Classical entry, with Bach/Chopin/
/// Beethoven/Goldberg as groupings underneath and their tracks below that.
struct ClassicalFindView: View {
    let query: String

    @EnvironmentObject private var appState: AppState
    @State private var groups: [LoadedClassicalGroup] = []
    @State private var startingNodeID: String?
    @State private var state: LoadState = .idle

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed
    }

    private struct LoadedClassicalGroup: Identifiable {
        let collection: CuratedCollection
        let source: Source
        let nodes: [RemoteNode]
        var id: String { collection.id }
    }

    private struct VisibleGroup: Identifiable {
        let group: LoadedClassicalGroup
        let nodes: [RemoteNode]
        var id: String { group.id }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleGroups: [VisibleGroup] {
        groups.compactMap { group in
            let nodes = matchingNodes(in: group)
            return nodes.isEmpty ? nil : VisibleGroup(group: group, nodes: nodes)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await reload() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(Typography.title)
                .foregroundStyle(Palette.accent)
                .frame(width: 54, height: 54)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Classical")
                    .font(Typography.callout)
                Text("Bach · Chopin · Beethoven · Goldbergs · public domain")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle, .loading:
            VStack(spacing: 10) {
                ProgressView().tint(Palette.accent)
                Text("Loading the classical collection…")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            VStack(spacing: 10) {
                Text("Couldn't load the classical collection.")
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
            Text(trimmedQuery.isEmpty
                 ? "No tracks in this collection."
                 : "No classical tracks match your search.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        case .loaded:
            if visibleGroups.isEmpty {
                Text("No classical tracks match your search.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(visibleGroups) { visible in
                            groupHeader(visible.group)
                            ForEach(visible.nodes, id: \.id) { node in
                                Button {
                                    play(group: visible.group, node: node)
                                } label: {
                                    CuratedCollectionTrackRow(
                                        node: node,
                                        artworkAsset: visible.group.collection.artworkAsset,
                                        isLoading: startingNodeID == node.id,
                                        isInLibrary: false)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier(
                                    "find.classical.\(visible.group.collection.id).track.\(node.id)")
                                Divider().overlay(Palette.hairline)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
                .accessibilityIdentifier("find.classical.results")
            }
        }
    }

    private func groupHeader(_ group: LoadedClassicalGroup) -> some View {
        HStack(spacing: 8) {
            Text(group.collection.collectionTitle)
                .font(Typography.callout)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(group.collection.collectionSubtitle)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .lineLimit(1)
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    private func matchingNodes(in group: LoadedClassicalGroup) -> [RemoteNode] {
        guard !trimmedQuery.isEmpty else { return group.nodes }
        return group.nodes.filter { node in
            node.title.localizedCaseInsensitiveContains(trimmedQuery)
                || (node.metadata?.artist?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
                || (node.metadata?.album?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
                || group.collection.collectionTitle.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private func play(group: LoadedClassicalGroup, node: RemoteNode) {
        guard startingNodeID == nil else { return }
        startingNodeID = node.id
        Task {
            _ = await RemoteFindActions.play(
                RemoteFindItem(source: group.source, node: node),
                appState: appState,
                playlistName: group.collection.collectionTitle)
            startingNodeID = nil
        }
    }

    private func reload() async {
        state = .loading
        groups = []
        for collection in CuratedCollection.all {
            guard let group = await load(collection) else { continue }
            groups.append(group)
        }
        state = groups.isEmpty ? .empty : .loaded
    }

    private func load(_ collection: CuratedCollection) async -> LoadedClassicalGroup? {
        guard let preview = try? await SourceService(preferFLAC: false)
            .preview(from: collection.url),
            let item = preview.resolvedItem, !item.tracks.isEmpty
        else { return nil }

        let artwork = RemoteArtwork(
            id: collection.identifier,
            url: URL(string: collection.artworkURL))
        let source = Source(
            id: nil, kind: .iaItem, iaIdentifier: collection.identifier,
            originalURL: collection.url, title: item.title,
            addedAt: Date(), lastResolvedAt: Date(), followUpdates: false,
            licenseText: preview.licenseText, memberCapHit: false)
        var nodes = item.tracks.map { track in
            RemoteNode(
                id: track.remoteURL.absoluteString,
                title: track.title,
                path: track.remoteURL.absoluteString,
                kind: .audio,
                sizeBytes: track.sizeBytes,
                durationSec: track.durationSec,
                metadata: RemoteTrackMetadata(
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
                    artwork: artwork))
        }
        let excluded = (try? await appState.store.excludedRemoteNodeIDs(
            sourceKind: .iaItem)) ?? []
        nodes.removeAll { excluded.contains($0.id) }
        guard !nodes.isEmpty else { return nil }
        return LoadedClassicalGroup(collection: collection, source: source, nodes: nodes)
    }
}
