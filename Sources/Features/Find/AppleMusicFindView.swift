import Foundation
import MusicKit
import SwiftUI
import TonearmCore
import UIKit

/// Find's Apple Music scope. This is an inline MusicKit browser, not a system
/// picker sheet: authorized users immediately see their songs, albums, and
/// artists. Tapping any item resolves it and appends the matching Apple Music
/// rows to Platterhead's one unified queue.
struct AppleMusicFindView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayer
    @ObservedObject private var controller = AppleMusicController.shared
    @State private var scope: AppleMusicController.BrowseScope = .songs
    @State private var pendingPlaylistSongs: [Song] = []
    @State private var showAddToPlaylist = false
    @State private var adding = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header
                if let message = controller.errorMessage {
                    errorBanner(message)
                }
                accessSection
                if controller.isAuthorized {
                    subscriptionSection
                    queueSummary
                    browser
                    restrictionsSection
                }
                AppleMusicCredit()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            await controller.refresh()
            await controller.loadLibraryIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await controller.refresh()
                await controller.loadLibraryIfNeeded()
            }
        }
        .task(id: appState.searchText) {
            guard controller.isAuthorized else { return }
            let query = appState.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else {
                await controller.search("")
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await controller.search(query)
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistDialog(
                title: "Add to playlist",
                subtitle: pendingPlaylistSongs.count == 1
                    ? "The Apple Music song will join this explicit playlist."
                    : "The Apple Music songs will join this explicit playlist."
            ) { target in
                let playlist: Playlist?
                switch target {
                case .existing(let existing):
                    playlist = existing
                case .create(let name):
                    playlist = await appState.makePlaylist(title: name)
                }
                guard let playlist else { return }
                let added = await controller.addToPlaylist(pendingPlaylistSongs, playlist: playlist)
                ToastCenter.shared.success(
                    added == 1 ? "Added to playlist" : "Added \(added) to playlist",
                    icon: "text.badge.plus")
                pendingPlaylistSongs = []
            }
            .sheetDismissChrome()
        }
        .accessibilityIdentifier("find.appleMusic")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.title2)
                .foregroundStyle(Palette.accent)
                .frame(width: 44, height: 44)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Music")
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)
                Text("Browse Apple Music and add songs to the same Platterhead queue and playlists as everything else.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Search above also searches the Apple Music catalog while this tab is open.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var accessSection: some View {
        switch controller.authorizationStatus {
        case .notDetermined:
            accessCard(
                title: "Connect Apple Music",
                message: "Platterhead will ask for access to Apple Music. Playback stays inside Platterhead.",
                systemImage: "person.badge.key") {
                Button {
                    Task {
                        await controller.connect()
                        await controller.loadLibrary()
                    }
                } label: {
                    primaryActionLabel("Connect Apple Music", systemImage: "link")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("applemusic.connect")
            }
        case .denied:
            accessCard(
                title: "Apple Music access is off",
                message: "Allow Media & Apple Music access for Platterhead in Settings to browse and play songs.",
                systemImage: "hand.raised") {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: settingsURL) {
                        primaryActionLabel("Open Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("applemusic.settings")
                }
            }
        case .restricted:
            accessCard(
                title: "Apple Music is restricted on this device",
                message: "Screen Time or device management is blocking Apple Music access. Platterhead can't override that restriction.",
                systemImage: "nosign") { EmptyView() }
        case .authorized:
            EmptyView()
        @unknown default:
            accessCard(
                title: "Apple Music isn't available on this device",
                message: "MusicKit isn't available here, so Apple Music playback can't start.",
                systemImage: "questionmark.circle") { EmptyView() }
        }
    }

    @ViewBuilder
    private var subscriptionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.isRefreshingSubscription && !controller.didCheckSubscription {
                HStack(spacing: 8) {
                    ProgressView().tint(Palette.accent)
                    Text("Checking your Apple Music subscription…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityIdentifier("applemusic.subscription.checking")
            } else if let subscriptionError = controller.subscriptionError {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Couldn't check your Apple Music subscription.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                    Text(verbatim: subscriptionError)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                    Button("Retry") {
                        Task { await controller.refreshSubscription() }
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                }
                .accessibilityIdentifier("applemusic.subscription.error")
            } else if !controller.canPlayCatalogContent {
                Text("Catalog playback needs an active Apple Music subscription. Music already in your library can still play.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("applemusic.subscription.limited")
            } else {
                Label("Apple Music subscription ready.", systemImage: "checkmark.circle")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .accessibilityIdentifier("applemusic.subscription.ready")
            }

            if controller.didCheckSubscription && !controller.hasCloudLibraryEnabled {
                Text("iCloud Music Library is off. Only music already on this device may be available.")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var queueSummary: some View {
        if let current = player.currentTrack {
            HStack(spacing: 11) {
                ArtworkView(trackRow: current,
                            seed: current.album?.title ?? current.track.title,
                            cornerRadius: Metrics.cornerSmall)
                    .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("In your queue")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.accent)
                    Text(verbatim: current.track.title)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(verbatim: current.isAppleMusic ? "Apple Music" : (current.album?.title ?? ""))
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("Open") { appState.showNowPlaying = true }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("applemusic.queue.open")
            }
            .padding(11)
            .background(Palette.ink.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("applemusic.queue.summary")
        }
    }

    @ViewBuilder
    private var browser: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isSearching ? "Search Results" : "Your Apple Music Library")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)

            if isSearching {
                HStack(spacing: 8) {
                    ProgressView().tint(Palette.accent)
                    Text("Searching Apple Music…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
            } else if controller.isLoadingLibrary && !controller.didLoadLibrary {
                HStack(spacing: 8) {
                    ProgressView().tint(Palette.accent)
                    Text("Loading your Apple Music library…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
            } else if hasSearchQuery {
                searchResults
            } else {
                scopePicker
                switch scope {
                case .songs:
                    songList(controller.librarySongs)
                case .albums:
                    albumList(controller.libraryAlbums)
                case .artists:
                    artistList(controller.libraryArtists)
                }
            }
        }
        .accessibilityIdentifier("applemusic.browse")
    }

    private var hasSearchQuery: Bool {
        !appState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var scopePicker: some View {
        Picker("Browse Apple Music", selection: $scope) {
            Text("Songs").tag(AppleMusicController.BrowseScope.songs)
            Text("Albums").tag(AppleMusicController.BrowseScope.albums)
            Text("Artists").tag(AppleMusicController.BrowseScope.artists)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("applemusic.browse.scope")
    }

    @ViewBuilder
    private var searchResults: some View {
        if controller.catalogSongs.isEmpty
            && controller.catalogAlbums.isEmpty
            && controller.catalogArtists.isEmpty
            && !isSearching {
            emptyBrowser(
                title: "No Apple Music matches",
                message: "Try another title or artist name.")
        } else {
            if !controller.catalogSongs.isEmpty {
                sectionLabel("Songs")
                songList(controller.catalogSongs)
            }
            if !controller.catalogAlbums.isEmpty {
                sectionLabel("Albums")
                albumList(controller.catalogAlbums)
            }
            if !controller.catalogArtists.isEmpty {
                sectionLabel("Artists")
                artistList(controller.catalogArtists)
            }
        }
    }

    private func songList(_ songs: [Song]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(songs) { song in
                HStack(spacing: 10) {
                    Button {
                        Task { await queue(songs: [song], label: song.title) }
                    } label: {
                        songRow(song)
                    }
                    .buttonStyle(.plain)
                    playlistMenu(songs: [song])
                }
                .padding(.vertical, 7)
                Divider().overlay(Palette.hairline)
            }
        }
        .accessibilityIdentifier("applemusic.browse.songs")
    }

    private func albumList(_ albums: [Album]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(albums) { album in
                HStack(spacing: 10) {
                    Button {
                        Task { await queueAlbum(album) }
                    } label: {
                        mediaRow(
                            artwork: album.artwork,
                            title: album.title,
                            subtitle: album.artistName,
                            detail: album.trackCount.map { "\($0) songs" })
                    }
                    .buttonStyle(.plain)
                    playlistMenu(songs: controller.songs(for: album))
                }
                .padding(.vertical, 7)
                Divider().overlay(Palette.hairline)
            }
        }
        .accessibilityIdentifier("applemusic.browse.albums")
    }

    private func artistList(_ artists: [Artist]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(artists) { artist in
                HStack(spacing: 10) {
                    Button {
                        Task { await queueArtist(artist) }
                    } label: {
                        mediaRow(
                            artwork: artist.artwork,
                            title: artist.name,
                            subtitle: "Artist",
                            detail: nil)
                    }
                    .buttonStyle(.plain)
                    playlistMenu(songs: controller.songs(for: artist))
                }
                .padding(.vertical, 7)
                Divider().overlay(Palette.hairline)
            }
        }
        .accessibilityIdentifier("applemusic.browse.artists")
    }

    private func songRow(_ song: Song) -> some View {
        HStack(spacing: 10) {
            AppleMusicArtworkView(
                artwork: song.artwork,
                size: 48,
                cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: song.title)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text(verbatim: song.artistName)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                if let album = song.albumTitle, !album.isEmpty {
                    Text(verbatim: album)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let duration = song.duration {
                Text(TimeFmt.mmss(duration))
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
            }
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(song.title), \(song.artistName)"))
        .accessibilityHint(Text("Adds this Apple Music song to your queue"))
        .accessibilityIdentifier("applemusic.song.\(song.id.rawValue)")
    }

    private func mediaRow(
        artwork: Artwork?,
        title: String,
        subtitle: String?,
        detail: String?
    ) -> some View {
        HStack(spacing: 10) {
            AppleMusicArtworkView(artwork: artwork, size: 48, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
            Spacer(minLength: 6)
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityHint(Text("Adds these Apple Music songs to your queue"))
    }

    private func playlistMenu(songs: [Song]) -> some View {
        Menu {
            Button {
                pendingPlaylistSongs = songs
                showAddToPlaylist = true
            } label: {
                Label("Add to Playlist", systemImage: "text.badge.plus")
            }
            .disabled(songs.isEmpty)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("applemusic.playlist")
    }

    private func sectionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Typography.caption)
            .textCase(.uppercase)
            .kerning(0.3)
            .foregroundStyle(Palette.accent.opacity(0.85))
            .padding(.top, 6)
    }

    private func emptyBrowser(title: LocalizedStringKey, message: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note")
                .font(.title2)
                .foregroundStyle(Palette.accent)
            Text(title)
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Text(message)
                .font(Typography.callout)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityIdentifier("applemusic.browse.empty")
    }

    private var restrictionsSection: some View {
        AppleMusicRestrictionsSection()
    }

    // MARK: - Actions

    private func queue(songs: [Song], label: String) async {
        guard !adding else { return }
        adding = true
        defer { adding = false }
        let added = await controller.addToQueue(songs)
        if added > 0 {
            ToastCenter.shared.success(
                added == 1 ? "Added \(label) to queue" : "Added \(added) songs to queue",
                icon: "text.badge.plus")
        } else {
            ToastCenter.shared.error("Couldn't add that Apple Music song")
        }
    }

    private func queueAlbum(_ album: Album) async {
        let songs = controller.songs(for: album)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this album")
            return
        }
        await queue(songs: songs, label: album.title)
    }

    private func queueArtist(_ artist: Artist) async {
        let songs = controller.songs(for: artist)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this artist")
            return
        }
        await queue(songs: songs, label: artist.name)
    }

    // MARK: - Shared cards

    private func accessCard<Actions: View>(
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(title)
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(Palette.accent)
            }
            Text(message)
                .font(Typography.callout)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .padding(14)
        .background(Palette.ink.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private func primaryActionLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(Typography.calloutStrong)
            .foregroundStyle(Palette.accentOnFill)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Palette.accent, in: Capsule())
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.danger)
            Text(verbatim: message)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(Palette.danger.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("applemusic.error")
    }
}

struct AppleMusicRestrictionsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Why Apple Music works differently")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)

            AppleMusicRestrictionRow(
                icon: "waveform.path.ecg",
                title: "BPM, key, and energy analysis",
                message: "Apple Music doesn't give apps the audio file, so Platterhead can't analyze these tracks or include them in BPM and sound searches.")
            AppleMusicRestrictionRow(
                icon: "applewatch",
                title: "Apple Watch transfers and downloads",
                message: "MusicKit owns Apple Music playback. Tracks can't be transferred to your watch or saved for offline listening in Platterhead.")
            AppleMusicRestrictionRow(
                icon: "slider.horizontal.3",
                title: "Platterhead EQ, crossfade, and ReplayGain",
                message: "Apple Music plays through MusicKit's player, so Platterhead's audio effects, transitions, and level matching don't apply.")
            AppleMusicRestrictionRow(
                icon: "text.badge.plus",
                title: "Queue and playlists, not My Music",
                message: "Apple Music items join your queue and explicit playlists. They are not added to My Music or used for recommendations, Mixes, or Keep Playing.")
            AppleMusicRestrictionRow(
                icon: "arrow.triangle.swap",
                title: "One queue, two engines",
                message: "Platterhead switches between MusicKit and its own audio engine automatically while keeping one queue and one player UI.")
            AppleMusicRestrictionRow(
                icon: "iphone",
                title: "In-app only",
                message: "Apple Music is controlled inside Platterhead. It isn't part of Platterhead's CarPlay, Watch, widget, or Siri controls, which keep using your Platterhead library.")
            AppleMusicRestrictionRow(
                icon: "wifi",
                title: "Apple Music subscription and connection",
                message: "Catalog songs need an active Apple Music subscription and a connection. Music already in your library may play without a subscription.")
        }
        .padding(.top, 4)
        .accessibilityIdentifier("applemusic.restrictions")
    }
}

struct AppleMusicCredit: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Music and artwork come from Apple Music. Playback is provided by MusicKit.")
            Text("Apple Music is a trademark of Apple Inc., registered in the U.S. and other countries.")
        }
        .font(.caption2)
        .foregroundStyle(Palette.inkTertiary)
        .padding(.top, 8)
        .accessibilityIdentifier("applemusic.credit")
    }
}

struct AppleMusicRestrictionRow: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
                .frame(width: 24, height: 24)
                .background(Palette.accent.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.ink)
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
