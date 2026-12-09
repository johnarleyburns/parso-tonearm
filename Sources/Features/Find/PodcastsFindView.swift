import Foundation
import SwiftUI
import TonearmCore

/// Find's Apple Podcasts catalog scope. Apple's directory is the discovery
/// source; the audio is the publisher's public RSS enclosure and is played by
/// the same remote-track path as the rest of the app.
struct PodcastsFindView: View {
    let query: String

    @EnvironmentObject private var appState: AppState
    @State private var shows: [ApplePodcastShow] = []
    @State private var state: LoadState = .idle
    @State private var retryTick = 0

    private let api = ApplePodcastsAPI()

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed(String)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Catalog from Apple Podcasts")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                Spacer()
                if state == .loading {
                    ProgressView().tint(Palette.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)

            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: "\(trimmedQuery)|\(retryTick)") { await search() }
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            searchPrompt
        } else {
            switch state {
            case .idle, .loading:
                ProgressView("Searching Apple Podcasts…")
                    .tint(Palette.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                VStack(spacing: 10) {
                    Text(message)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        retryTick &+= 1
                    }
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            case .empty:
                Text("No podcasts match your search.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            case .loaded:
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shows) { show in
                            NavigationLink {
                                PodcastShowView(show: show)
                            } label: {
                                showRow(show)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("find.podcast.show.\(show.id)")
                            Divider().overlay(Palette.hairline)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
                .accessibilityIdentifier("find.podcasts.results")
            }
        }
    }

    private var searchPrompt: some View {
        VStack(spacing: 14) {
            Image(systemName: "mic.circle")
                .font(.system(size: 42, weight: .regular))
                .foregroundStyle(Palette.accent)
            Text("Search Apple Podcasts")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Text("Find a show by name, publisher, or topic. Episodes play from the publisher's public feed.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(["The Daily", "99% Invisible", "Radiolab"], id: \.self) { suggestion in
                    Button(suggestion) {
                        appState.searchText = suggestion
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Palette.accent.opacity(0.12), in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .accessibilityIdentifier("find.podcasts.prompt")
    }

    private func showRow(_ show: ApplePodcastShow) -> some View {
        HStack(spacing: 11) {
            if let artworkURL = show.artworkURL {
                RemoteArtworkImageView(
                    artwork: RemoteArtwork(id: show.id, url: artworkURL),
                    seed: show.title,
                    cornerRadius: 8)
                    .frame(width: 56, height: 56)
            } else {
                Image(systemName: "mic.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 56, height: 56)
                    .background(Palette.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(show.title)
                        .font(.footnote)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    if show.isExplicit {
                        Text("Explicit")
                            .font(.caption2)
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Palette.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                if let publisher = show.publisher {
                    Text(publisher)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                if let genre = show.genre {
                    Text(genre)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 64, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: show.title))
        .accessibilityHint(Text("Opens this podcast"))
    }

    private func search() async {
        guard !trimmedQuery.isEmpty else {
            shows = []
            state = .idle
            return
        }
        state = .loading
        do {
            try await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let results = try await api.searchShows(term: trimmedQuery)
            guard !Task.isCancelled else { return }
            shows = results
            state = results.isEmpty ? .empty : .loaded
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            let description = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            let recovery = (error as? LocalizedError)?.recoverySuggestion
            state = .failed([description, recovery].compactMap { $0 }.joined(separator: " "))
        }
    }
}

/// A show page shared by Find and My Music. The follow state is a persisted
/// `.podcast` source; playing an episode uses the normal remote-item path, so
/// a first play also creates the show source and its automatic playlist.
struct PodcastShowView: View {
    let show: ApplePodcastShow

    @EnvironmentObject private var appState: AppState
    @State private var episodes: [ApplePodcastEpisode] = []
    @State private var state: LoadState = .idle
    @State private var startingEpisodeID: String?
    @State private var showUnfollowConfirm = false
    @State private var retryTick = 0

    private let api = ApplePodcastsAPI()

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed(String)
    }

    private var source: Source? {
        appState.podcastSource(for: show)
    }

    private var headerArtworkURL: URL? {
        show.artworkURL ?? episodes.first?.artworkURL
    }

    private var appleURL: URL? {
        show.appleURL ?? (show.id.isEmpty ? nil
            : URL(string: "https://podcasts.apple.com/podcast/id\(show.id)"))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                episodeSection
                credit
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .background(Palette.libraryBackground.ignoresSafeArea())
        .navigationTitle(show.title)
        .compactNavigationTitle()
        .task(id: "\(show.id)|\(retryTick)") { await loadEpisodes() }
        .confirmationDialog(
            "Unfollow \(show.title)?",
            isPresented: $showUnfollowConfirm,
            titleVisibility: .visible
        ) {
            Button("Unfollow", role: .destructive) {
                guard let source else { return }
                Task { await appState.unfollowPodcast(source) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the show and its saved episodes from My Music.")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            if let artworkURL = headerArtworkURL {
                RemoteArtworkImageView(
                    artwork: RemoteArtwork(id: show.id, url: artworkURL),
                    seed: show.title,
                    cornerRadius: 12)
                    .frame(width: 104, height: 104)
            } else {
                Image(systemName: "mic.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 104, height: 104)
                    .background(Palette.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(show.title)
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let publisher = show.publisher {
                    Text(publisher)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                }
                if let genre = show.genre {
                    Text(genre)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                }
                HStack(spacing: 8) {
                    followButton
                    if let appleURL {
                        Link(destination: appleURL) {
                            Label("Listen on Apple Podcasts", systemImage: "arrow.up.right.square")
                                .font(Typography.caption)
                                .foregroundStyle(Palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var followButton: some View {
        if source == nil {
            Button {
                Task { _ = await appState.followPodcast(show) }
            } label: {
                Label("Follow", systemImage: "plus")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accentOnFill)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Palette.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("podcast.follow")
        } else {
            Button {
                showUnfollowConfirm = true
            } label: {
                Label("Following", systemImage: "checkmark")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Palette.accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("podcast.following")
        }
    }

    @ViewBuilder
    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Latest Episodes")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                if state == .loading {
                    ProgressView().tint(Palette.accent)
                }
            }
            if let count = show.episodeCount, count > episodes.count, !episodes.isEmpty {
                Text("Showing the latest \(episodes.count) of \(count) episodes.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            switch state {
            case .idle, .loading:
                ProgressView("Loading episodes…")
                    .tint(Palette.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            case .failed(let message):
                VStack(spacing: 8) {
                    Text(message)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") { retryTick &+= 1 }
                        .font(Typography.callout)
                        .foregroundStyle(Palette.accent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            case .empty:
                Text("No playable episodes are available right now.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            case .loaded:
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                        Button {
                            play(episode, index: index)
                        } label: {
                            episodeRow(episode, isStarting: startingEpisodeID == episode.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("podcast.episode.\(episode.id)")
                        Divider().overlay(Palette.hairline)
                    }
                }
                .accessibilityIdentifier("podcast.episodes")
            }
        }
    }

    private func episodeRow(_ episode: ApplePodcastEpisode, isStarting: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isStarting ? "waveform" : "play.circle.fill")
                .font(Typography.headline)
                .foregroundStyle(Palette.accent)
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(episode.title)
                        .font(.footnote)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    if episode.isExplicit {
                        Text("Explicit")
                            .font(.caption2)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                HStack(spacing: 6) {
                    if let date = episode.publishedAt {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let duration = episode.durationSec {
                        Text(TimeFmt.mmss(duration))
                    }
                }
                .font(.caption2)
                .foregroundStyle(Palette.inkTertiary)
                if let notes = episode.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(2)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: episode.title))
        .accessibilityHint(Text("Plays this episode and adds it to your podcast playlist"))
    }

    private var credit: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Catalog from Apple Podcasts. Episode audio is streamed from the publisher's public feed.")
            Text("Apple and Apple Podcasts are trademarks of Apple Inc., registered in the U.S. and other countries.")
        }
        .font(.caption2)
        .foregroundStyle(Palette.inkTertiary)
        .padding(.top, 8)
    }

    private func play(_ episode: ApplePodcastEpisode, index: Int) {
        guard startingEpisodeID == nil else { return }
        startingEpisodeID = episode.id
        let item = appState.podcastFindItem(show: show, episode: episode, index: index)
        Task {
            await RemoteFindActions.play(
                item, appState: appState, playlistName: show.title)
            startingEpisodeID = nil
        }
    }

    private func loadEpisodes() async {
        guard !show.id.isEmpty else {
            state = .failed(String(localized: "This show is missing its Apple Podcasts ID."))
            return
        }
        state = .loading
        do {
            let loaded = try await api.episodes(showID: show.id)
            guard !Task.isCancelled else { return }
            episodes = loaded
            state = loaded.isEmpty ? .empty : .loaded
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            let description = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            let recovery = (error as? LocalizedError)?.recoverySuggestion
            state = .failed([description, recovery].compactMap { $0 }.joined(separator: " "))
        }
    }
}

/// My Music's followed-podcast scopes. This is an app-local library: it never
/// claims to read the user's Apple Podcasts follows.
struct PodcastsLibraryView: View {
    @EnvironmentObject private var appState: AppState
    @State private var unfollowTarget: Source?

    private var sources: [Source] {
        appState.followedPodcastSources.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    private var recentRows: [TrackRow] {
        Array(appState.recentlyPlayed
            .filter { $0.source?.kind == .podcast }
            .prefix(20))
    }

    private var episodeCounts: [Int64: Int] {
        Dictionary(grouping: appState.allTracks, by: { $0.source?.id ?? -1 })
            .mapValues(\.count)
    }

    private var unfollowBinding: Binding<Bool> {
        Binding(
            get: { unfollowTarget != nil },
            set: { if !$0 { unfollowTarget = nil } })
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if sources.isEmpty {
                    emptyState
                } else {
                    sectionHeader("Shows")
                    ForEach(sources) { source in
                        NavigationLink {
                            PodcastShowView(show: appState.podcastShow(from: source))
                        } label: {
                            sourceRow(source)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mymusic.podcast.show.\(source.iaIdentifier ?? "")")
                        .contextMenu {
                            Button("Unfollow", role: .destructive) {
                                unfollowTarget = source
                            }
                        }
                        Divider().overlay(Palette.hairline)
                    }
                }

                if !recentRows.isEmpty {
                    sectionHeader("Recently Played")
                    ForEach(Array(recentRows.enumerated()), id: \.element.id) { index, row in
                        Button {
                            playRecent(index)
                        } label: {
                            recentRow(row)
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .accessibilityIdentifier("mymusic.podcasts")
        .confirmationDialog(
            "Unfollow this podcast?",
            isPresented: unfollowBinding,
            titleVisibility: .visible
        ) {
            Button("Unfollow", role: .destructive) {
                guard let unfollowTarget else { return }
                Task { await appState.unfollowPodcast(unfollowTarget) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the show and its saved episodes from My Music.")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "mic.circle")
                .font(.system(size: 42))
                .foregroundStyle(Palette.accent)
            Text("No podcasts followed yet")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Text("Search Apple Podcasts in Find to follow a show. Playing an episode also adds its show here.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button("Find podcasts") {
                appState.pendingFindPodcasts = true
                appState.tab = .find
            }
            .font(Typography.callout)
            .foregroundStyle(Palette.accent)
            .accessibilityIdentifier("mymusic.podcasts.find")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Typography.headline)
            .foregroundStyle(Palette.ink)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func sourceRow(_ source: Source) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "mic.circle.fill")
                .font(.system(size: 38))
                .foregroundStyle(Palette.accent)
                .frame(width: 48, height: 48)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(source.title)
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                let count = episodeCounts[source.id ?? -1] ?? 0
                Text("Episodes: \(count)")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: source.title))
    }

    private func recentRow(_ row: TrackRow) -> some View {
        HStack(spacing: 10) {
            ArtworkView(trackRow: row,
                        seed: row.album?.title ?? row.track.title,
                        cornerRadius: 6,
                        thumbnailMaxDimension: 40)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.track.title)
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(row.album?.title ?? row.source?.title ?? String(localized: "Podcast"))
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "play.circle.fill")
                .font(Typography.headline)
                .foregroundStyle(Palette.accent)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: row.track.title))
        .accessibilityHint(Text("Plays this episode"))
    }

    private func playRecent(_ index: Int) {
        guard recentRows.indices.contains(index) else { return }
        let source = recentRows[index].source
        Task {
            let fresh = await appState.freshenedQueueStart(recentRows, startAt: index)
            AudioPlayer.shared.play(
                tracks: fresh,
                startAt: index,
                source: source.map { QueueSource.source($0) } ?? .library)
        }
    }
}
