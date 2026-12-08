import Foundation
import SwiftUI
import TonearmCore
#if os(iOS)
import UIKit
#endif

/// Find's inline Jamendo scope. A selected genre or subgenre is
/// fetched through Jamendo's own `tags` filter — the same endpoint the genre
/// library browser uses — so subgenres return their real catalogue instead of
/// being filtered out of a narrow chart page. Text search uses the search
/// endpoint when it is healthy and falls back to current charts plus newest
/// releases when it returns its known zero-row success envelope.
struct CreativeCommonsFindView: View {
    let query: String
    @EnvironmentObject private var appState: AppState
    @State private var genre: JamendoGenreNode?
    @State private var nodes: [RemoteNode] = []
    @State private var existingNodeIDs: Set<String> = []
    @State private var startingNodeID: String?
    @State private var state: LoadState = .idle
    @State private var showGenrePicker = false
    @State private var usedChartFallback = false

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed(String)
    }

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
                    .accessibilityIdentifier("find.jamendo.fallback")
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
            .accessibilityLabel("Jamendo genre")
            .accessibilityValue(genre?.name ?? String(localized: "All genres"))
            .accessibilityIdentifier("find.jamendo.genre")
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
            ProgressView("Searching Jamendo…")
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
            Text("No Jamendo tracks match.")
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
            .accessibilityIdentifier("find.jamendo.results")
        }
    }

    @ViewBuilder
    private var resultButtons: some View {
        ForEach(nodes, id: \.id) { node in
            Button {
                play(node)
            } label: {
                CreativeCommonsTrackRow(node: node,
                                        isLoading: startingNodeID == node.id,
                                        isInLibrary: existingNodeIDs.contains(node.id))
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Not interested", role: .destructive) {
                    let item = RemoteFindItem(source: Self.source, node: node)
                    Task {
                        await RemoteFindActions.markNotInterested(item, appState: appState)
                        nodes.removeAll { $0.id == node.id }
                        if nodes.isEmpty { state = .empty }
                    }
                }
            }
            .accessibilityIdentifier("find.jamendo.track.\(node.id)")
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

    private func play(_ node: RemoteNode) {
        guard startingNodeID == nil else { return }
        startingNodeID = node.id
        Task {
            let started = await RemoteFindActions.play(
                RemoteFindItem(source: Self.source, node: node),
                appState: appState,
                playlistName: "Jamendo")
            if started { _ = existingNodeIDs.insert(node.id) }
            startingNodeID = nil
        }
    }

    private func reload() async {
        // The Jamendo key lives in the Keychain. Resolve it off-main so
        // opening or re-rendering this scope never does synchronous Keychain
        // work on the main actor.
        let clientID = await Self.resolvedClientID()
        guard !clientID.isEmpty else {
            state = .failed(String(localized: "Jamendo isn't configured in this build yet."))
            return
        }
        state = .loading
        usedChartFallback = false
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let api = JamendoAPI(clientID: clientID, baseURL: JamendoAppConfig.baseURL)
        var tracks: [JamendoTrack] = []

        do {
            if let genre {
                tracks = try await genreTracks(query: trimmed, genre: genre, api: api)
            } else if !trimmed.isEmpty {
                if let page = try? await api.search(query: trimmed, offset: 0, limit: 40),
                   !page.tracks.isEmpty {
                    tracks = page.tracks
                } else {
                    // Jamendo's current search endpoint returns empty success
                    // envelopes for real keys. Search the chart and newest
                    // pages locally instead, and say so in the caption above.
                    usedChartFallback = true
                    tracks = await fallbackMatches(query: trimmed, api: api)
                }
            } else {
                tracks = try await api.chartTracks(limit: 40)
            }
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed((error as? LocalizedError)?.errorDescription
                ?? String(localized: "Couldn't load Jamendo tracks."))
            return
        }

        guard !Task.isCancelled else { return }
        let excluded = (try? await appState.store.excludedRemoteNodeIDs(
            sourceKind: .jamendoGenre)) ?? []
        nodes = JamendoGenreProvider.nodes(from: tracks).filter { !excluded.contains($0.id) }
        existingNodeIDs = (try? await appState.store.remoteNodeIDsInLibrary(
            sourceKind: .jamendoGenre, nodeIDs: nodes.map(\.id))) ?? []
        state = nodes.isEmpty ? .empty : .loaded
    }

    /// A selected genre is fetched with Jamendo's own `tags` filter — the
    /// same endpoint the library browser uses. The tag is the selected
    /// node's leaf (`electronic/progressivehouse` → `progressivehouse`), so
    /// subgenres return their real catalogue instead of being filtered out
    /// of a much narrower chart page.
    private func genreTracks(
        query: String, genre: JamendoGenreNode, api: JamendoAPI
    ) async throws -> [JamendoTrack] {
        if !query.isEmpty {
            // Prefer the text endpoint when it is healthy; its rows carry
            // per-track genres, so a subgenre can be matched exactly. If it
            // answers its known empty envelope, the tag page below is the
            // real catalogue for the selected genre.
            if let page = try? await api.search(query: query, offset: 0, limit: 200),
               !page.tracks.isEmpty {
                let matches = CreativeCommonsFindPolicy.matching(
                    page.tracks, query: "", genre: genre, limit: 40)
                if !matches.isEmpty { return matches }
            }
        }
        let page = try await api.tracks(tag: genre.tag, offset: 0, limit: 200)
        return CreativeCommonsFindPolicy.matching(
            page.tracks, query: query, genre: nil, limit: 40)
    }

    private func fallbackMatches(query: String, api: JamendoAPI) async -> [JamendoTrack] {
        let chart = (try? await api.chartTracks(limit: 200)) ?? []
        let recent = (try? await api.recentTracks(limit: 200)) ?? []
        return CreativeCommonsFindPolicy.matching(
            deduped(chart + recent), query: query, genre: nil, limit: 40)
    }

    private func deduped(_ tracks: [JamendoTrack]) -> [JamendoTrack] {
        var seen: Set<String> = []
        return tracks.filter { seen.insert($0.id).inserted }
    }

    private static func resolvedClientID() async -> String {
        await Task.detached(priority: .userInitiated) {
            JamendoAppConfig.clientID
        }.value
    }

    private static let source = Source(
        id: nil,
        kind: .jamendoGenre,
        iaIdentifier: JamendoImportPolicy.sourceIdentifier,
        originalURL: nil,
        title: JamendoImportPolicy.sourceTitle,
        addedAt: Date(),
        lastResolvedAt: nil,
        followUpdates: false,
        licenseText: "Creative Commons — attribution kept",
        memberCapHit: false)
}

private struct CreativeCommonsTrackRow: View {
    let node: RemoteNode
    let isLoading: Bool
    var isInLibrary = false

    var body: some View {
        HStack(spacing: 9) {
            if let artwork = node.metadata?.artwork {
                RemoteArtworkImageView(artwork: artwork, seed: node.title, cornerRadius: 6)
                    .frame(width: 32, height: 32)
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
                    .accessibilityLabel("Starting track")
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
            "\(node.title), \(node.metadata?.artist ?? String(localized: "Unknown Artist"))\(isInLibrary ? String(localized: ", Already in library") : "")"))
        .accessibilityHint(Text("Plays this track and adds it to your Jamendo playlist"))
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
                .accessibilityIdentifier("find.jamendo.genre.all")
                genreRows(JamendoGenreTree.roots)
            }
            .navigationTitle("Jamendo genre")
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
                    BackChevronButton { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func genreRows(_ nodes: [JamendoGenreNode], parent: JamendoGenreNode? = nil) -> some View {
        if let parent {
            Button("All \(parent.name)") { select(parent) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("find.jamendo.genre.\(parent.path)")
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
            .accessibilityIdentifier("find.jamendo.genre.\(node.path)")

            if !node.children.isEmpty {
                // `NavigationLink` in a List already draws the disclosure
                // chevron; a manual chevron here produced the double "> >"
                // seen in the Jamendo genre sheet.
                NavigationLink(value: node) {
                    Text("Subgenres")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.accent)
                }
                .accessibilityIdentifier("find.jamendo.genre.\(node.path).subgenres")
            }
        }
    }
}
