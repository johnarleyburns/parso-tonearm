import Foundation
import SwiftUI
import TonearmCore
#if os(iOS)
import UIKit
#endif

/// Find's inline Creative Commons scope. It searches Jamendo's catalogue when
/// the text-search endpoint is healthy, and falls back to the current chart
/// plus newest releases when Jamendo's search/tag filters return their known
/// zero-row success envelopes. An optional genre/subgenre narrows the local
/// matcher without leaving Find.
struct CreativeCommonsFindView: View {
    let query: String
    @EnvironmentObject private var player: AudioPlayer
    @State private var genre: JamendoGenreNode?
    @State private var nodes: [RemoteNode] = []
    @State private var state: LoadState = .idle
    @State private var showGenrePicker = false
    @State private var usedChartFallback = false

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed(String)
    }

    private let api = JamendoAPI(clientID: JamendoAppConfig.clientID)

    private var reloadKey: String {
        "\(query)|\(genre?.path ?? "all")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            genreSelector
            if usedChartFallback {
                Text("Jamendo text search is unavailable; showing matches from current charts and new releases.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 16)
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: reloadKey) { await reload() }
        .sheet(isPresented: $showGenrePicker) {
            CreativeCommonsGenrePicker(selected: genre) { picked in
                genre = picked
                showGenrePicker = false
            }
        }
    }

    private var genreSelector: some View {
        HStack {
            Button { showGenrePicker = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                    Text(genre?.name ?? String(localized: "All genres"))
                    Image(systemName: "chevron.down").font(Typography.caption)
                }
                .font(Typography.callout)
                .foregroundStyle(Palette.accent)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .glassSurface(cornerRadius: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Creative Commons genre")
            .accessibilityValue(genre?.name ?? String(localized: "All genres"))
            .accessibilityIdentifier("find.creativeCommons.genre")
            Spacer()
            if state == .loading {
                ProgressView().tint(Palette.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle, .loading:
            ProgressView("Searching Creative Commons…")
                .tint(Palette.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 10) {
                Text(message)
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
            Text("No Creative Commons tracks match.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        case .loaded:
            ScrollView {
                if usesTwoColumns {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                        ],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        resultButtons
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        resultButtons
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
            }
            .accessibilityIdentifier("find.creativeCommons.results")
        }
    }

    @ViewBuilder
    private var resultButtons: some View {
        ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
            let isLoading = player.isLoadingCurrentTrack
                && player.currentTrack?.asset?.remoteNodeID == node.id
            Button { Task { await play(at: index) } } label: {
                CreativeCommonsTrackRow(node: node, isLoading: isLoading)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("find.creativeCommons.track.\(node.id)")
            if !usesTwoColumns {
                Divider().overlay(Palette.hairline)
            }
        }
    }

    private var usesTwoColumns: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private func reload() async {
        guard !api.clientID.isEmpty else {
            state = .failed(String(localized: "Jamendo isn't configured in this build yet."))
            return
        }
        state = .loading
        usedChartFallback = false
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var tracks: [JamendoTrack] = []

        if !trimmed.isEmpty {
            var searchResults: [JamendoTrack] = []
            if let page = try? await api.search(query: trimmed, offset: 0, limit: 40),
               !page.tracks.isEmpty {
                searchResults = page.tracks
            }
            if !searchResults.isEmpty {
                if let genre {
                    let artistTags = (try? await api.artistGenres(
                        ids: searchResults.compactMap(\.artistID))) ?? [:]
                    tracks = CreativeCommonsFindPolicy.matching(
                        searchResults, query: "", genre: genre,
                        artistGenres: artistTags, limit: 40)
                } else {
                    tracks = searchResults
                }
            } else {
                // Jamendo's current search endpoint returns empty success
                // envelopes for real keys. Search the chart and newest pages
                // locally instead, and say so in the caption above.
                usedChartFallback = true
                tracks = await fallbackMatches(query: trimmed)
            }
        } else if let genre {
            tracks = await matchesInGenre(query: "", genre: genre)
        } else {
            do {
                tracks = try await api.chartTracks(limit: 40)
            } catch {
                state = .failed((error as? LocalizedError)?.errorDescription
                    ?? String(localized: "Couldn't load Creative Commons tracks."))
                return
            }
        }

        guard !Task.isCancelled else { return }
        nodes = JamendoGenreProvider.nodes(from: tracks)
        state = nodes.isEmpty ? .empty : .loaded
    }

    private func fallbackMatches(query: String) async -> [JamendoTrack] {
        if let genre {
            return await matchesInGenre(query: query, genre: genre)
        }
        let chart = (try? await api.chartTracks(limit: 200)) ?? []
        let recent = (try? await api.recentTracks(limit: 200)) ?? []
        return CreativeCommonsFindPolicy.matching(
            deduped(chart + recent), query: query, genre: nil, limit: 40)
    }

    /// A chart request scoped by a supported top-level tag is already
    /// genre-correct at the API, so those rows only need the text matcher.
    /// Newest releases are not scoped, and subgenres (or roots Jamendo's
    /// chart has no tag for) need the local tag matcher on both pages.
    private func matchesInGenre(
        query: String, genre: JamendoGenreNode
    ) async -> [JamendoTrack] {
        let rootTag = CreativeCommonsFindPolicy.chartTag(for: genre)
        let chart = (try? await api.chartTracks(limit: 200, tag: rootTag)) ?? []
        let recent = (try? await api.recentTracks(limit: 200)) ?? []

        let chartIsScopedByAPI = rootTag != nil && !genre.path.contains("/")
        if chartIsScopedByAPI {
            let chartMatches = CreativeCommonsFindPolicy.matching(
                chart, query: query, genre: nil, limit: 40)
            guard chartMatches.count < 40 else { return chartMatches }
            let combinedRecent = deduped(recent)
            let artistTags = (try? await api.artistGenres(
                ids: combinedRecent.compactMap(\.artistID))) ?? [:]
            let recentMatches = CreativeCommonsFindPolicy.matching(
                combinedRecent, query: query, genre: genre,
                artistGenres: artistTags, limit: 40)
            return Array(deduped(chartMatches + recentMatches).prefix(40))
        }

        let combined = deduped(chart + recent)
        let artistTags = (try? await api.artistGenres(
            ids: combined.compactMap(\.artistID))) ?? [:]
        return CreativeCommonsFindPolicy.matching(
            combined, query: query, genre: genre,
            artistGenres: artistTags, limit: 40)
    }

    private func deduped(_ tracks: [JamendoTrack]) -> [JamendoTrack] {
        var seen: Set<String> = []
        return tracks.filter { seen.insert($0.id).inserted }
    }

    private func play(at index: Int) async {
        guard nodes.indices.contains(index) else { return }
        let provider = JamendoGenreProvider(clientID: JamendoAppConfig.clientID)
        var rows: [TrackRow] = []
        rows.reserveCapacity(nodes.count)
        for (offset, node) in nodes.enumerated() {
            guard let resolved = try? await provider.resolve(node: node) else { continue }
            rows.append(RemoteTrackRowFactory.row(
                source: Self.source, node: node, resolved: resolved, index: offset))
        }
        guard !rows.isEmpty else { return }
        player.play(
            tracks: rows,
            startAt: min(index, rows.count - 1),
            source: .source(Self.source))
    }

    private static let source = Source(
        id: nil,
        kind: .jamendoGenre,
        iaIdentifier: "find-creative-commons",
        originalURL: nil,
        title: "Creative Commons",
        addedAt: Date(),
        lastResolvedAt: nil,
        followUpdates: false,
        licenseText: nil,
        memberCapHit: false)
}

private struct CreativeCommonsTrackRow: View {
    let node: RemoteNode
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let artwork = node.metadata?.artwork {
                RemoteArtworkImageView(artwork: artwork, seed: node.title, cornerRadius: 6)
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(node.metadata?.artist ?? String(localized: "Unknown Artist"))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(Palette.accent)
                    .accessibilityLabel("Starting track")
            } else {
                Image(systemName: "play.circle.fill")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim:
            "\(node.title), \(node.metadata?.artist ?? String(localized: "Unknown Artist"))"))
        .accessibilityHint(Text("Plays this track"))
    }
}

private struct CreativeCommonsGenrePicker: View {
    @Environment(\.dismiss) private var dismiss
    let selected: JamendoGenreNode?
    let select: (JamendoGenreNode?) -> Void

    var body: some View {
        NavigationStack {
            List {
                Button {
                    select(nil)
                } label: {
                    HStack {
                        Text("All genres")
                        Spacer()
                        if selected == nil { Image(systemName: "checkmark") }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("find.creativeCommons.genre.all")
                genreRows(JamendoGenreTree.roots)
            }
            .navigationTitle("Creative Commons genre")
            .compactNavigationTitle()
            .navigationDestination(for: JamendoGenreNode.self) { node in
                List {
                    genreRows(node.children, parent: node)
                }
                .navigationTitle(node.name)
                .compactNavigationTitle()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back")
                }
            }
        }
    }

    @ViewBuilder
    private func genreRows(_ nodes: [JamendoGenreNode], parent: JamendoGenreNode? = nil) -> some View {
        if let parent {
            Button("All \(parent.name)") { select(parent) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("find.creativeCommons.genre.\(parent.path)")
        }
        ForEach(nodes) { node in
            Button {
                select(node)
            } label: {
                HStack {
                    Text(node.name)
                    Spacer()
                    if selected?.path == node.path { Image(systemName: "checkmark") }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("find.creativeCommons.genre.\(node.path)")

            if !node.children.isEmpty {
                NavigationLink(value: node) {
                    HStack {
                        Text("Subgenres")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(Typography.caption)
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                }
                .accessibilityIdentifier("find.creativeCommons.genre.\(node.path).subgenres")
            }
        }
    }
}
