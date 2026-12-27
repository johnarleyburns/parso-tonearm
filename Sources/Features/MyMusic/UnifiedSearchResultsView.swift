import SwiftUI
import TonearmCore
#if os(iOS)
import UIKit
#endif

enum UnifiedSearchRemoteTap {
    /// Find shows the shared detail sheet and never starts playback on tap.
    case details
    /// My Music keeps its existing immediate-play behavior.
    case play
}

/// One flat list for local songs/artists/albums and provider search hits. Each
/// row's subtitle starts with its kind, so mixed results stay understandable.
struct UnifiedSearchResultsView: View {
    let query: String
    let results: [UnifiedSearchResult]
    let isSearching: Bool
    let remoteFailures: [RemoteSearchFailure]
    var remoteTap: UnifiedSearchRemoteTap = .details
    var identifier = "unifiedSearch"

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayer
    @State private var selectedDetail: TrackDetail?

    private var usesTwoColumns: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PageHeaderSlot()
                if isSearching {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(Palette.accent)
                        Text("Searching your libraries…")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    .padding(.vertical, 8)
                }
                ForEach(appState.remoteSignedInAgain, id: \.self) { title in
                    Text("Signed in to \(title) again.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .padding(.vertical, 4)
                        .accessibilityIdentifier("\(identifier).signedInAgain")
                }
                if !remoteFailures.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(remoteFailures.count == 1
                             ? "Connected, but one remote library couldn't be searched."
                             : "Connected, but \(remoteFailures.count) remote libraries couldn't be searched.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                        ForEach(remoteFailures) { failure in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(failure.sourceTitle): \(failure.message)")
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.ink)
                                Text(failure.recovery)
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.inkTertiary)
                            }
                            .padding(.leading, 2)
                        }
                        Button("Retry search") {
                            Task { await appState.runUnifiedSearch() }
                        }
                        .font(Typography.caption)
                        .foregroundStyle(Palette.accent)
                        .accessibilityIdentifier("\(identifier).remoteFailure.retry")
                    }
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("\(identifier).remoteFailure")
                }

                if results.isEmpty, !isSearching {
                    ContentUnavailableView.search(text: query)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                        .accessibilityIdentifier("\(identifier).noResults")
                } else if usesTwoColumns {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                        ],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(results) { result in
                            row(result)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .background(Palette.surface.opacity(0.55),
                                            in: RoundedRectangle(cornerRadius: Metrics.cornerSmall))
                        }
                    }
                } else {
                    ForEach(results) { result in
                        row(result)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 160)
        }
        .accessibilityIdentifier(identifier)
        .trackDetailSheet(for: $selectedDetail)
    }

    @ViewBuilder
    private func row(_ result: UnifiedSearchResult) -> some View {
        switch result.kind {
        case .song:
            if result.remoteHit != nil {
                Button {
                    switch remoteTap {
                    case .details:
                        if let item = remoteItem(result) {
                            selectedDetail = FindTrackDetails.remote(
                                item,
                                appState: appState,
                                playlistName: result.remoteSource?.title)
                        }
                    case .play:
                        Task { await playRemote(result) }
                    }
                } label: {
                    rowLabel(result)
                }
                .buttonStyle(.plain)
            } else if let row = result.localEntry?.rows.first {
                Button {
                    switch remoteTap {
                    case .details:
                        selectedDetail = TrackDetail(row: row)
                    case .play:
                        Task { await playLocal(row) }
                    }
                } label: {
                    rowLabel(result)
                }
                .buttonStyle(.plain)
            } else {
                rowLabel(result)
            }
        case .artist, .album:
            if result.remoteHit != nil, let source = result.remoteSource,
               let hit = result.remoteHit {
                NavigationLink(value: RemoteBrowseRoute(source: source, path: hit.node.path)) {
                    rowLabel(result)
                }
                .buttonStyle(.plain)
            } else if let entry = result.localEntry {
                NavigationLink(value: LocalBrowseRoute(entry: entry)) {
                    rowLabel(result)
                }
                .buttonStyle(.plain)
            } else {
                rowLabel(result)
            }
        }
    }

    private func rowLabel(_ result: UnifiedSearchResult) -> some View {
        HStack(spacing: Metrics.spacingS) {
            artwork(result)
            MediaRowText(
                title: result.title,
                subtitle: result.subtitle,
                detail: result.isInLibrary && result.remoteHit != nil
                    ? String(localized: "Already in library") : nil,
                detailColor: Palette.accent,
                detailAccessibilityIdentifier: result.isInLibrary && result.remoteHit != nil
                    ? "\(identifier).alreadyInLibrary.\(result.id)" : nil)
            Spacer(minLength: Metrics.spacingS)
            Image(systemName: trailingIcon(result))
                .font(Typography.caption)
                .foregroundStyle(
                    result.kind == .song && remoteTap == .play
                        ? Palette.accent : Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Metrics.rowVerticalPadding)
        .frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("\(identifier).result.\(result.id)")
        .accessibilityLabel(Text(verbatim: "\(result.title), \(result.subtitle)"))
        .accessibilityHint(Text(remoteHint(result)))
    }

    @ViewBuilder
    private func artwork(_ result: UnifiedSearchResult) -> some View {
        if let remote = result.remoteHit, let artwork = remote.artwork {
            RemoteArtworkImageView(artwork: artwork, seed: result.title,
                                   cornerRadius: Metrics.cornerTiny)
                .frame(width: Metrics.artworkSmall, height: Metrics.artworkSmall)
        } else if let row = result.localEntry?.rows.first {
            TrackRowThumbnail(trackRow: row, seed: result.title)
        } else {
            Image(systemName: result.kind == .artist ? "person.fill" : "square.stack")
                .font(Typography.callout)
                .foregroundStyle(Palette.accent)
                .frame(width: Metrics.artworkSmall, height: Metrics.artworkSmall)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: Metrics.cornerTiny))
                .accessibilityHidden(true)
        }
    }

    private func remoteHint(_ result: UnifiedSearchResult) -> String {
        if result.remoteHit != nil {
            switch result.kind {
            case .song:
                switch remoteTap {
                case .details:
                    return String(localized: "Opens track details")
                case .play:
                    return String(localized: "Plays this remote track")
                }
            case .artist: return String(localized: "Opens this artist")
            case .album: return String(localized: "Opens this album")
            }
        }
        switch result.kind {
        case .song:
            return remoteTap == .details
                ? String(localized: "Opens track details")
                : String(localized: "Plays this track")
        case .artist: return String(localized: "Opens this artist")
        case .album: return String(localized: "Opens this album")
        }
    }

    private func trailingIcon(_ result: UnifiedSearchResult) -> String {
        if result.kind == .song {
            return remoteTap == .details ? "chevron.right" : "play.circle.fill"
        }
        return "chevron.right"
    }

    private func remoteItem(_ result: UnifiedSearchResult) -> RemoteFindItem? {
        guard let source = result.remoteSource, let hit = result.remoteHit else { return nil }
        return RemoteFindItem(source: source, node: hit.node)
    }

    private func playLocal(_ row: TrackRow) async {
        let fresh = await appState.freshenedQueueStart([row], startAt: 0)
        player.play(tracks: fresh, startAt: 0, source: .library)
    }

    private func playRemote(_ result: UnifiedSearchResult) async {
        guard let source = result.remoteSource, let hit = result.remoteHit,
              let provider = try? appState.remoteProvider(for: source),
              let resolved = try? await provider.resolve(node: hit.node) else { return }
        var row = RemoteTrackRowFactory.row(
            source: source, node: hit.node, resolved: resolved, index: 0)
        // Same reason as browsing a remote library: a transient negative id
        // can't record play history or favorites. Persist the DB row without
        // waiting for the full download.
        if let persisted = await appState.persistRemoteTrack(row, prefetchBytes: false) {
            row = persisted
        }
        // Find/tap-to-play contract: the item lands in My Music under a
        // playlist named after the source library so a search hit is also a
        // way to grow a collection, not just a one-off stream.
        if row.id > 0 {
            await appState.addToAutomaticSourcePlaylist(row, sourceName: source.title)
        }
        let fresh = await appState.freshenedForPlayback(row)
        player.play(tracks: [fresh], startAt: 0, source: .source(source))
    }
}
