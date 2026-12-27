import Foundation
import MusicKit
import SwiftUI
import TonearmCore
import UIKit

/// Find's Apple Music scope. The browser is deliberately just the user's
/// library: the explanation, subscription state, limits, and attribution live
/// behind the info button so the first thing on screen is music they can play.
///
/// Tapping any row opens the shared Listen-style detail sheet; it never starts
/// playback on tap. Play Now, Play Next, and Add to Queue all feed the standard
/// Platterhead queue and miniplayer.
struct AppleMusicFindView: View {
    /// Find browses the catalog when the shared search field has a query. My
    /// Music's Apple Music scope sets this so only the user's own library is
    /// ever shown, even if a query is left behind in the shared field.
    var libraryOnly = false
    /// Surface-specific automation hook. Find keeps its published identifier;
    /// My Music points at its own content identifier.
    var accessibilityIdentifier = "find.appleMusic"

    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var controller = AppleMusicController.shared
    @State private var scope: AppleMusicController.BrowseScope = .songs
    @State private var adding = false
    @State private var showInfo = false
    @State private var detail: TrackDetail?

    /// My Music's scope has no search field, so Find's text must not reach it.
    private var query: String { libraryOnly ? "" : appState.searchText }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                PageHeaderSlot()
                if controller.isAuthorized {
                    libraryHeader
                    if let message = controller.errorMessage {
                        errorBanner(message)
                    }
                    browser
                } else {
                    accessSection
                    if let message = controller.errorMessage {
                        errorBanner(message)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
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
        .task(id: query) {
            guard !libraryOnly else { return }
            guard controller.isAuthorized else { return }
            let query = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else {
                await controller.search("")
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await controller.search(query)
        }
        .sheet(isPresented: $showInfo) {
            AppleMusicInfoSheet(libraryOnly: libraryOnly)
                .sheetDismissChrome()
        }
        .trackDetailSheet(for: $detail)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    /// The one always-visible heading. The info button is right-justified on
    /// the same row, so the explanation never pushes the library down.
    private var libraryHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(headerTitle)
                .font(Typography.title)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
            Button {
                showInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(Typography.title)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("About Apple Music")
            .accessibilityIdentifier("applemusic.info")
        }
        .padding(.top, 8)
    }

    private var headerTitle: LocalizedStringKey {
        hasSearchQuery ? "Search Results" : "Your Apple Music Library"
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
                    Label("Connect Apple Music", systemImage: "link")
                }
                .buttonStyle(.primaryActionCompact)
                .accessibilityIdentifier("applemusic.connect")
            }
        case .denied:
            accessCard(
                title: "Apple Music access is off",
                message: "Allow Media & Apple Music access for Platterhead in Settings to browse and play songs.",
                systemImage: "hand.raised") {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: settingsURL) {
                        Label("Open Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.primaryActionCompact)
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
    private var browser: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasSearchQuery {
                if controller.isSearching {
                    HStack(spacing: 8) {
                        ProgressView().tint(Palette.accent)
                        Text("Searching Apple Music…")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                } else {
                    searchResults
                }
            } else if controller.isLoadingLibrary && !controller.didLoadLibrary {
                HStack(spacing: 8) {
                    ProgressView().tint(Palette.accent)
                    Text("Loading your Apple Music library…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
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

    private var browseDestination: AppleMusicBrowseDestination {
        AppleMusicBrowsePolicy.destination(libraryOnly: libraryOnly,
                                           query: query)
    }

    private var hasSearchQuery: Bool {
        browseDestination == .catalogSearch
    }

    private var scopePicker: some View {
        HStack(spacing: Metrics.spacingS) {
            ForEach(AppleMusicController.BrowseScope.allCases) { candidate in
                let selected = candidate == scope
                Button { scope = candidate } label: {
                    Text(scopeTitle(candidate))
                        .modifier(FilterPillLabel(selected: selected))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("applemusic.browse.\(candidate.rawValue)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("applemusic.browse.scope")
    }

    private func scopeTitle(_ scope: AppleMusicController.BrowseScope) -> LocalizedStringKey {
        switch scope {
        case .songs: "Songs"
        case .albums: "Albums"
        case .artists: "Artists"
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        if controller.catalogSongs.isEmpty
            && controller.catalogAlbums.isEmpty
            && controller.catalogArtists.isEmpty {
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
                Button {
                    showDetail(song)
                } label: {
                    songRow(song)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 7)
                Divider().overlay(Palette.hairline)
            }
        }
        .accessibilityIdentifier("applemusic.browse.songs")
    }

    private func albumList(_ albums: [MusicKit.Album]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(albums) { album in
                Button {
                    showDetail(album)
                } label: {
                    mediaRow(
                        artwork: album.artwork,
                        title: album.title,
                        subtitle: album.artistName,
                        detail: "\(album.trackCount) songs")
                }
                .buttonStyle(.plain)
                .padding(.vertical, 7)
                Divider().overlay(Palette.hairline)
            }
        }
        .accessibilityIdentifier("applemusic.browse.albums")
    }

    private func artistList(_ artists: [MusicKit.Artist]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(artists) { artist in
                Button {
                    showDetail(artist)
                } label: {
                    mediaRow(
                        artwork: artist.artwork,
                        title: artist.name,
                        subtitle: "Artist",
                        detail: nil)
                }
                .buttonStyle(.plain)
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
                cornerRadius: Metrics.cornerS)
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
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let duration = song.duration {
                Text(TimeFmt.mmss(duration))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(song.title), \(song.artistName)"))
        .accessibilityHint(Text("Opens track details"))
        .accessibilityIdentifier("applemusic.song.\(song.id.rawValue)")
    }

    private func mediaRow(
        artwork: Artwork?,
        title: String,
        subtitle: String?,
        detail: String?
    ) -> some View {
        HStack(spacing: 10) {
            AppleMusicArtworkView(artwork: artwork, size: 48, cornerRadius: Metrics.cornerS)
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
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityHint(Text("Opens track details"))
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
                .font(Typography.title)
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

    // MARK: - Detail sheet

    private func showDetail(_ song: Song) {
        dismissFindSearch()
        detail = TrackDetail(
            id: "applemusic-song-\(song.id.rawValue)",
            title: song.title,
            artist: song.artistName,
            duration: song.duration,
            location: "Apple Music",
            artwork: Self.artwork(song.artwork, id: song.id.rawValue),
            source: .actions(TrackDetailActions { action in
                switch action {
                case .playNow: await playNow(songs: [song])
                case .playNext: await playNext(songs: [song])
                case .addToQueue: await addToQueue(songs: [song])
                }
            }))
    }

    private func showDetail(_ album: MusicKit.Album) {
        dismissFindSearch()
        detail = TrackDetail(
            id: "applemusic-album-\(album.id.rawValue)",
            title: album.title,
            artist: album.artistName,
            duration: nil,
            location: "Apple Music",
            artwork: Self.artwork(album.artwork, id: album.id.rawValue),
            source: .actions(TrackDetailActions { action in
                switch action {
                case .playNow: await playAlbum(album)
                case .playNext: await playNextAlbum(album)
                case .addToQueue: await addAlbumToQueue(album)
                }
            }))
    }

    private func showDetail(_ artist: MusicKit.Artist) {
        dismissFindSearch()
        detail = TrackDetail(
            id: "applemusic-artist-\(artist.id.rawValue)",
            title: artist.name,
            artist: String(localized: "Artist"),
            duration: nil,
            location: "Apple Music",
            artwork: Self.artwork(artist.artwork, id: artist.id.rawValue),
            source: .actions(TrackDetailActions { action in
                switch action {
                case .playNow: await playArtist(artist)
                case .playNext: await playNextArtist(artist)
                case .addToQueue: await addArtistToQueue(artist)
                }
            }))
    }

    private static func artwork(_ artwork: Artwork?, id: String) -> TrackDetail.Artwork {
        guard let artwork,
              let url = artwork.url(width: 600, height: 600) else { return .none }
        return .remote(RemoteArtwork(id: id, url: url))
    }

    // MARK: - Actions

    private func playNow(songs: [Song]) async {
        dismissFindSearch()
        guard !adding else { return }
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available")
            return
        }
        adding = true
        defer { adding = false }
        let played = await controller.playNow(songs)
        if played == 0 {
            ToastCenter.shared.error("Couldn't play that Apple Music song")
        }
    }

    private func playNext(songs: [Song]) async {
        dismissFindSearch()
        guard !adding else { return }
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available")
            return
        }
        adding = true
        defer { adding = false }
        let queued = await controller.playNext(songs)
        if queued == 0 {
            ToastCenter.shared.error("Couldn't add that Apple Music song")
        }
    }

    private func addToQueue(songs: [Song]) async {
        dismissFindSearch()
        guard !adding else { return }
        guard !songs.isEmpty else { return }
        adding = true
        defer { adding = false }
        let added = await controller.addToQueue(songs)
        if added > 0 {
            let label = songs.first?.title ?? ""
            ToastCenter.shared.success(
                "Added \(label) to queue",
                icon: "list.bullet")
        } else {
            ToastCenter.shared.error("Couldn't add that Apple Music song")
        }
    }

    private func playAlbum(_ album: MusicKit.Album) async {
        dismissFindSearch()
        guard !adding else { return }
        let songs = await controller.songs(for: album)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this album")
            return
        }
        await playNow(songs: songs)
    }

    private func playNextAlbum(_ album: MusicKit.Album) async {
        dismissFindSearch()
        guard !adding else { return }
        let songs = await controller.songs(for: album)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this album")
            return
        }
        await playNext(songs: songs)
    }

    private func playArtist(_ artist: MusicKit.Artist) async {
        dismissFindSearch()
        let songs = controller.songs(for: artist)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this artist")
            return
        }
        await playNow(songs: songs)
    }

    private func playNextArtist(_ artist: MusicKit.Artist) async {
        dismissFindSearch()
        let songs = controller.songs(for: artist)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this artist")
            return
        }
        await playNext(songs: songs)
    }

    private func addAlbumToQueue(_ album: MusicKit.Album) async {
        dismissFindSearch()
        guard !adding else { return }
        let songs = await controller.songs(for: album)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this album")
            return
        }
        await addToQueue(songs: songs)
    }

    private func addArtistToQueue(_ artist: MusicKit.Artist) async {
        dismissFindSearch()
        let songs = controller.songs(for: artist)
        guard !songs.isEmpty else {
            ToastCenter.shared.info("No Apple Music songs were available for this artist")
            return
        }
        await addToQueue(songs: songs)
    }

    /// The user tapped a result: release the Find search field so the standard
    /// miniplayer is not hidden by the keyboard/focused-search chrome.
    private func dismissFindSearch() {
        appState.findQueryFocused = false
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
                    in: RoundedRectangle(cornerRadius: Metrics.cornerMedium))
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
                    in: RoundedRectangle(cornerRadius: Metrics.cornerSmall))
        .accessibilityIdentifier("applemusic.error")
    }
}
