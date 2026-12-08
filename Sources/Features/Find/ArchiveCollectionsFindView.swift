import SwiftUI
import TonearmCore

/// A curated archive.org *collection* shown as a Find pill. Members are
/// enumerated by the existing collection resolver (never a free-form archive
/// search box) and sorted by downloads so the most-listened uploads lead.
struct ArchiveCollection: Identifiable, Equatable, Sendable {
    let id: String
    let pillTitle: String
    let title: String
    let subtitle: String
    let collectionIdentifier: String
    let query: String
    let systemImage: String
    let mediatype: String
    let rights: ArchiveRightsPolicy

    var url: String { "https://archive.org/details/\(collectionIdentifier)" }

    /// The concert-tape shelf is gone. The 78 RPM shelf stays, but only with
    /// recordings we can actually stand behind: US published sound
    /// recordings through 1925 (public domain as of 2026), or an explicit
    /// public-domain/CC0 tag. Great 78 research scans and the Unlocked
    /// Recordings settlement pool are excluded server-side too.
    static let all: [ArchiveCollection] = [
        .init(id: "78rpm",
              pillTitle: "78 RPM",
              title: "78 RPM Records",
              subtitle: "Pre-1926 or public domain / CC0",
              collectionIdentifier: "78rpm",
              query: "collection:78rpm AND mediatype:audio"
                  + " AND NOT collection:georgeblood"
                  + " AND NOT collection:unlockedrecordings"
                  + " AND (date:[* TO 1925-12-31] OR year:[* TO 1925]"
                  + " OR licenseurl:*publicdomain* OR licenseurl:*cc0*)",
              systemImage: "opticaldisc",
              mediatype: "audio",
              rights: .publicDomainOrPre1926),
    ]
}

struct ArchiveCollectionFindView: View {
    let collection: ArchiveCollection
    let query: String

    @State private var members: [IAMember] = []
    @State private var state: LoadState = .idle

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleMembers: [IAMember] {
        guard !trimmedQuery.isEmpty else { return members }
        return members.filter { member in
            (member.title?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
                || (member.creator?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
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
            Image(systemName: collection.systemImage)
                .font(Typography.title)
                .foregroundStyle(Palette.accent)
                .frame(width: 54, height: 54)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.title)
                    .font(Typography.callout)
                    .lineLimit(2)
                Text(collection.subtitle)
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
            ProgressView("Loading collection…")
                .tint(Palette.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            VStack(spacing: 10) {
                Text("Couldn't load this archive.org collection.")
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
            Text("No recordings in this collection.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        case .loaded:
            if visibleMembers.isEmpty {
                Text(trimmedQuery.isEmpty
                     ? "No recordings in this collection."
                     : "No recordings match your search.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(visibleMembers, id: \.identifier) { member in
                            NavigationLink {
                                ArchiveItemFindView(identifier: member.identifier,
                                                    itemTitle: member.title,
                                                    query: query,
                                                    playlistName: collection.title)
                            } label: {
                                row(member)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("find.collection.\(collection.id).item.\(member.identifier)")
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

    private func row(_ member: IAMember) -> some View {
        HStack(spacing: 10) {
            RemoteArtworkImageView(
                artwork: RemoteArtwork(
                    id: member.identifier,
                    url: URL(string: "https://archive.org/services/img/\(member.identifier)")),
                seed: member.title ?? member.identifier,
                cornerRadius: 6)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.title ?? member.identifier)
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text([member.creator, member.year]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim:
            "\(member.title ?? member.identifier), \(member.creator ?? "")"))
    }

    private func reload() async {
        state = .loading
        do {
            let page = try await CollectionResolver().resolvePopular(
                query: collection.query,
                limit: 100,
                rights: collection.rights)
            members = page.members
            state = members.isEmpty ? .empty : .loaded
        } catch {
            guard !Task.isCancelled else { return }
            members = []
            state = .failed
        }
    }
}

/// One archive.org item opened from a collection pill. Tapping a track plays
/// it immediately and files it under the collection's automatic playlist;
/// long-press still offers "Not interested".
struct ArchiveItemFindView: View {
    let identifier: String
    let itemTitle: String?
    let query: String
    var playlistName: String? = nil

    @EnvironmentObject private var appState: AppState
    @State private var source: Source?
    @State private var nodes: [RemoteNode] = []
    @State private var existingNodeIDs: Set<String> = []
    @State private var state: LoadState = .idle
    @State private var startingNodeID: String?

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
        .navigationTitle(itemTitle ?? SourceService.prettify(identifier))
        .compactNavigationTitle()
        .task { await reload() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RemoteArtworkImageView(
                artwork: RemoteArtwork(
                    id: identifier,
                    url: URL(string: "https://archive.org/services/img/\(identifier)")),
                seed: itemTitle ?? identifier,
                cornerRadius: 10)
                .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text(itemTitle ?? SourceService.prettify(identifier))
                    .font(Typography.callout)
                    .lineLimit(2)
                Text("archive.org · pre-1926 or public domain / CC0")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            Spacer(minLength: 8)
            Link(destination: URL(string: "https://archive.org/details/\(identifier)")!) {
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
            ProgressView("Loading tracks…")
                .tint(Palette.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            VStack(spacing: 10) {
                Text("Couldn't load this archive.org item.")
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
            Text("No audio tracks in this item.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        case .loaded:
            if visibleNodes.isEmpty {
                Text("No tracks match your search.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(visibleNodes, id: \.id) { node in
                            Button {
                                guard let source else { return }
                                play(RemoteFindItem(source: source, node: node))
                            } label: {
                                row(node, isStarting: startingNodeID == node.id)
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
                            .accessibilityIdentifier("find.archiveItem.track.\(node.id)")
                            Divider().overlay(Palette.hairline)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
                .accessibilityIdentifier("find.archiveItem.results")
            }
        }
    }

    private func play(_ item: RemoteFindItem) {
        guard startingNodeID == nil else { return }
        startingNodeID = item.node.id
        Task {
            let started = await RemoteFindActions.play(
                item, appState: appState, playlistName: playlistName ?? item.source.title)
            if started { _ = existingNodeIDs.insert(item.node.id) }
            startingNodeID = nil
        }
    }

    private func row(_ node: RemoteNode, isStarting: Bool) -> some View {
        HStack(spacing: 10) {
            if let artwork = node.metadata?.artwork {
                RemoteArtworkImageView(artwork: artwork, seed: node.title, cornerRadius: 6)
                    .frame(width: 36, height: 36)
            } else {
                Image(systemName: "waveform")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(Palette.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title)
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(node.metadata?.artist ?? String(localized: "Unknown Artist"))
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
                if existingNodeIDs.contains(node.id) {
                    Text("Already in library")
                        .font(.caption2)
                        .foregroundStyle(Palette.accent)
                }
            }
            Spacer(minLength: 8)
            if isStarting {
                ProgressView()
                    .controlSize(.small)
                    .tint(Palette.accent)
                    .accessibilityLabel(Text("Starting track"))
            } else {
                Image(systemName: "play.circle.fill")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim:
            "\(node.title), \(node.metadata?.artist ?? String(localized: "Unknown Artist"))"))
        .accessibilityHint(Text("Plays this track and adds it to \(playlistName ?? "your library")"))
    }

    private func reload() async {
        state = .loading
        do {
            let preview = try await SourceService(preferFLAC: false)
                .preview(from: "https://archive.org/details/\(identifier)")
            guard let item = preview.resolvedItem, !item.tracks.isEmpty else {
                nodes = []
                state = .empty
                return
            }
            let artwork = RemoteArtwork(
                id: identifier,
                url: URL(string: "https://archive.org/services/img/\(identifier)"))
            let source = Source(
                id: nil, kind: .iaItem, iaIdentifier: identifier,
                originalURL: "https://archive.org/details/\(identifier)", title: item.title,
                addedAt: Date(), lastResolvedAt: Date(), followUpdates: false,
                licenseText: preview.licenseText, memberCapHit: false)
            let excluded = (try? await appState.store.excludedRemoteNodeIDs(
                sourceKind: .iaItem)) ?? []
            let built = item.tracks.map { track in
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
            }.filter { !excluded.contains($0.id) }
            self.source = source
            nodes = built
            state = nodes.isEmpty ? .empty : .loaded
            existingNodeIDs = (try? await appState.store.remoteNodeIDsInLibrary(
                sourceKind: .iaItem, nodeIDs: nodes.map(\.id))) ?? []
        } catch {
            guard !Task.isCancelled else { return }
            nodes = []
            state = .failed
        }
    }
}
