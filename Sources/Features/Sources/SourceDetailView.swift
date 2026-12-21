import SwiftUI
import TonearmCore

/// Split across files by concern: this file keeps the struct's stored state and
/// its primary layout (`body`/`content`/`localTrackList`/`remoteBrowser`/
/// `navRow`/`hero`/`badge`/`cta`); `SourceDetailView+Remote.swift` has the
/// remote-browsing logic and derived state, `SourceDetailView+ManagementSection.swift`
/// has the "Library Settings" section. Several `@State` properties and a few
/// computed properties/methods are used from those other files, so they are
/// `internal` (not `private`) here — Swift's `private` is scoped to this file.
struct SourceDetailView: View {
    /// Mutable so a reconnect/Picker merge can refresh the selected file IDs in place instead of
    /// leaving the pushed detail view browsing the source value captured at push time.
    @State var source: Source
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State var tracks: [TrackRow] = []
    @State var heroArtworkId: String?
    @State var remoteNodes: [RemoteNode] = []
    @State var remotePath = ""
    @State var remoteBackStack: [String] = []
    @State var remoteError: String?
    @State var isLoadingRemote = false
    @State var didUseInitialRemotePath = false
    @State var showRename = false
    @State var renameText = ""
    @State var showCredentialEdit = false
    @State var showReconnect = false
    @State var stats: RemoteLibraryStats?
    @State var isLoadingStats = false
    @State var statsError: String?
    @State private var showAddToPlaylist = false
    @State private var showArtworkPicker = false
    @State private var showRemoveArtworkAlert = false
    @State var showLibrarySettings = false
    @State private var showAddFolderToLibrary = false
    @State var detail: TrackDetail?
    /// When a search hit targets a specific remote artist/album node, open
    /// there rather than at the source's remembered root path.
    let initialRemotePath: String?

    init(source: Source, initialRemotePath: String? = nil) {
        _source = State(initialValue: source)
        self.initialRemotePath = initialRemotePath
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                navRow
                hero
                content
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 160)
        }
        .background(Palette.sourcesBackground.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .navigationBarBackButtonHidden()
        .trackDetailSheet(for: $detail)
        .refreshable {
            await refreshRemote()
        }
        .task {
            await load()
        }
        .task(id: source.id) {
            guard isRemoteLibrary else { return }
            await loadStats()
        }
        .onChange(of: appState.libraryRevision) { _, _ in
            // Keep a pushed local library's own [TrackRow] snapshot in sync
            // with an edit made elsewhere; remote browsing is unrelated.
            guard !isBrowseableServer else { return }
            Task { tracks = await appState.tracks(for: source) }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddRemoteTracksSheet(source: source, nodes: audioNodesInScope, scopeTitle: scopeTitle)
                .sheetDismissChrome()
        }
        .sheet(isPresented: $showAddFolderToLibrary) {
            AddFolderToLibrarySheet(source: source, path: remotePath, scopeTitle: scopeTitle)
                .sheetDismissChrome()
        }
        // Real report: Library Settings used to render inline at the bottom of the folder/
        // track list — confusing clutter on a long remote listing. Now a separate sheet,
        // reached from navRow's "…" menu (SourceDetailView+ManagementSection.swift).
        .sheet(isPresented: $showReconnect) {
            if let connector = reconnectConnector {
                AddServerSheet(fixedConnector: connector, reconnectingSource: source) { updated in
                    source = updated
                    Task { await load(); await loadStats() }
                }
                .sheetDismissChrome()
            }
        }
        .sheet(isPresented: $showLibrarySettings) {
            librarySettingsSheet.sheetDismissChrome()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isBrowseableServer {
            remoteBrowser
        } else {
            localTrackList
                Text("Streams from archive.org · played tracks stay in the cache and work offline until space is needed")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
        }
    }

    private var localTrackList: some View {
        ForEach(Array(tracks.enumerated()), id: \.element.id) { _, row in
            Button {
                detail = TrackDetail(row: row)
            } label: {
                TrackRowView(row: row, showsDetailChevron: true)
            }
            .buttonStyle(.plain)
            Divider().overlay(Palette.hairline)
        }
    }

    private var remoteBrowser: some View {
        VStack(spacing: 0) {
            if !remoteBackStack.isEmpty || !remotePath.isEmpty {
                Button {
                    Task { await goBackRemote() }
                } label: {
                    RemoteNodeRow(
                        icon: "chevron.left",
                        title: remoteBackStack.isEmpty
                            ? String(localized: "Back to library")
                            : String(localized: "Back"),
                        subtitle: nil,
                        showsDisclosure: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("source.remoteBack")
                Divider().overlay(Palette.hairline)
            }

            if isLoadingRemote {
                ProgressView().tint(Palette.accent).padding(.top, 26)
            } else if let remoteError {
                Text(remoteError)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.danger)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                Button("Try Again") { Task { await load() } }
                    .padding(.top, 12)
                if reconnectConnector != nil {
                    Button("Reconnect Library") { showReconnect = true }
                        .accessibilityIdentifier("source.reconnect")
                        .padding(.top, 12)
                }
            } else if remoteNodes.isEmpty {
                Text("No music found")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.top, 20)
            } else {
                ForEach(remoteNodes) { node in
                    Button {
                        Task { await selectRemoteNode(node) }
                    } label: {
                        RemoteNodeRow(
                            icon: icon(for: node),
                            title: node.title,
                            subtitle: subtitle(for: node),
                            artwork: node.metadata?.artwork
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("remote.node.\(node.id)")
                    Divider().overlay(Palette.hairline)
                }
            }

            Text("Streams from your server · played tracks stay in the cache and work offline until space is needed")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
        }
    }

    private var navRow: some View {
        HStack {
            BackChevronButton(identifier: "source.back") { dismiss() }
            Spacer()
            if isRemoteLibrary {
                // The header actions share one bordered group; no icon gets
                // its own circle. Remote server browses get an explicit
                // refresh because their listings are live queries (Plex,
                // Jellyfin, Emby) rather than an indexed local cache.
                HeaderIconGroup {
                    if isBrowseableServer {
                        Button {
                            Task { await refreshRemote() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(Typography.body).foregroundStyle(Palette.accent)
                                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Refresh library")
                        .accessibilityIdentifier("source.refresh")
                    }
                    Button { showAddToPlaylist = true } label: {
                        Image(systemName: "plus")
                            .font(Typography.body).foregroundStyle(Palette.accent)
                            .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add tracks to playlist")
                    .accessibilityIdentifier("source.addToPlaylist")
                    SettingsToolbarButton(identifier: "source.settings")
                    SourceOverflowMenu(
                        isRemoteLibrary: isRemoteLibrary,
                        canReconnect: reconnectConnector != nil,
                        canAddCurrentFolder: isBrowseableServer && !remotePath.isEmpty,
                        rows: tracks,
                        showReconnect: { showReconnect = true },
                        showLibrarySettings: { showLibrarySettings = true },
                        showAddFolderToLibrary: { showAddFolderToLibrary = true },
                        showArtworkPicker: { showArtworkPicker = true },
                        showRemoveArtworkAlert: { showRemoveArtworkAlert = true },
                        removeLibrary: {
                            Task {
                                await appState.deleteSource(source)
                                dismiss()
                            }
                        }
                    )
                    .equatable()
                }
            } else {
                SettingsToolbarButton(identifier: "source.settings")
                SourceOverflowMenu(
                    isRemoteLibrary: isRemoteLibrary,
                    canReconnect: reconnectConnector != nil,
                    canAddCurrentFolder: isBrowseableServer && !remotePath.isEmpty,
                    rows: tracks,
                    showReconnect: { showReconnect = true },
                    showLibrarySettings: { showLibrarySettings = true },
                    showAddFolderToLibrary: { showAddFolderToLibrary = true },
                    showArtworkPicker: { showArtworkPicker = true },
                    showRemoveArtworkAlert: { showRemoveArtworkAlert = true },
                    removeLibrary: {
                        Task {
                            await appState.deleteSource(source)
                            dismiss()
                        }
                    }
                )
                .equatable()
            }
        }
        .padding(.top, 8)
        .artworkImagePicker(isPresented: $showArtworkPicker) { data in
            guard let sourceId = source.id,
                  await appState.assignCustomArtwork(sourceId: sourceId, data: data) else { return }
            ArtworkInvalidation.shared.invalidate()
        }
        .alert("Remove Artwork", isPresented: $showRemoveArtworkAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                guard let sourceId = source.id else { return }
                Task {
                    await appState.clearCustomArtwork(sourceId: sourceId)
                    ArtworkInvalidation.shared.invalidate()
                }
            }
        } message: {
            Text("This will remove the custom artwork for this library.")
        }
    }

    private var hero: some View {
        VStack(spacing: 0) {
            Group {
                if let connector = RemoteConnectorCatalog.connector(for: source.kind) {
                    RemoteProviderIconView(connector: connector, cornerRadius: Metrics.glassCornerRadius)
                } else if let logo = ProviderLogo.assetName(for: source.kind) {
                    RemoteProviderIconView(assetName: logo,
                                           fallbackIcon: ProviderLogo.fallbackIcon(for: source.kind),
                                           cornerRadius: Metrics.glassCornerRadius)
                } else {
                    SourceArtworkView(source: source, cornerRadius: Metrics.glassCornerRadius)
                }
            }
            .frame(width: 168, height: 168)
            .shadow(color: Palette.ink.opacity(0.55), radius: 20, y: 12)
            Text(source.title)
                .font(Typography.headline)
                .multilineTextAlignment(.center)
                .padding(.top, 13)
            if let artist = tracks.first?.album?.artist {
                Text(artist).font(Typography.callout).foregroundStyle(Palette.accent).padding(.top, 3)
            }
            badge.padding(.top, 9)
            cta.padding(.top, 14)
            if isArchiveSource,
               let id = tracks.first?.album?.artworkId ?? heroArtworkId, !id.isEmpty,
               let iaURL = ShareURLBuilder.url(identifier: id) {
                Link(destination: iaURL) {
                    HStack(spacing: 5) {
                        Image(systemName: "safari")
                        Text("View on archive.org")
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                }
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 6)
    }

    private var badge: some View {
        HStack(spacing: 6) {
            Circle().fill(Palette.success).frame(width: 6, height: 6)
            Text(badgeText).font(Typography.caption).kerning(0.5)
        }
        .foregroundStyle(Palette.inkSecondary)
        .padding(.horizontal, 11).padding(.vertical, 5)
        .glassSurface(cornerRadius: Metrics.cornerCompact)
    }

    private var badgeText: String {
        if source.kind == .local { return "on device" }
        if source.kind == .jamendoGenre { return String(localized: "Jamendo · \(source.licenseText ?? "Creative Commons")") }
        if source.kind == .podcast { return String(localized: "Podcast · episodes stream from the publisher") }
        if isArchiveSource { return "archive.org · \(source.licenseText ?? "streams permitted")" }
        if isRemoteLibrary {
            // Real request: Dropbox/Google Drive (and the other cloud drives, same code path)
            // should name which account is connected right here, not just "private library" —
            // easy to lose track of which of several accounts a library belongs to otherwise.
            switch source.kind {
            case .dropbox, .googleDrive, .oneDrive, .pCloud, .box, .yandexDisk:
                if let account = appState.remoteAccountLabel(for: source), !account.isEmpty {
                    return "\(remoteProviderName) · \(account)"
                }
            default:
                break
            }
            return "\(remoteProviderName) · private library"
        }
        return "archive.org · \(source.licenseText ?? "streams permitted")"
    }

    @ViewBuilder
    private var cta: some View {
        if isBrowseableServer {
            HStack(spacing: 10) {
                Button { Task { await playVisibleRemote(startAt: 0, shuffled: false) } } label: {
                    ctaLabel(icon: "play.fill", title: "Play")
                }
                Button { Task { await playVisibleRemote(startAt: 0, shuffled: true) } } label: {
                    ctaLabel(icon: "shuffle", title: "Shuffle")
                }
            }
        } else {
            HStack(spacing: 10) {
                Button { AudioPlayer.shared.play(tracks: tracks, startAt: 0, source: .source(source)) } label: {
                    ctaLabel(icon: "play.fill", title: "Play")
                }
                Button {
                    AudioPlayer.shared.shuffle = true
                    AudioPlayer.shared.play(tracks: tracks.shuffled(), startAt: 0, source: .source(source))
                } label: {
                    ctaLabel(icon: "shuffle", title: "Shuffle")
                }
            }
        }
    }

    private func ctaLabel(icon: String, title: LocalizedStringKey) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
            Text(title)
        }
        .font(Typography.body)
        .foregroundStyle(Palette.accent)
        .frame(maxWidth: .infinity)
        .frame(minHeight: Metrics.secondaryButtonHeight)
        .glassSurface(cornerRadius: Metrics.cornerPill)
    }
}

/// The detail screen's overflow menu used to live inline in `SourceDetailView.body` while that
/// view observed `AudioPlayer` and `AppState`. Elapsed time publishes twice a second during
/// playback, so the open Liquid Glass menu flashed/redrew at that same cadence. This standalone
/// view subscribes to neither object; its actions read the stable shared singletons (the same
/// pattern as `TrackContextMenu` / `FindModeMenu`).
private struct SourceOverflowMenu: View {
    let isRemoteLibrary: Bool
    let canReconnect: Bool
    let canAddCurrentFolder: Bool
    let rows: [TrackRow]
    let showReconnect: () -> Void
    let showLibrarySettings: () -> Void
    let showAddFolderToLibrary: () -> Void
    let showArtworkPicker: () -> Void
    let showRemoveArtworkAlert: () -> Void
    let removeLibrary: () -> Void

    var body: some View {
        Menu {
            if canReconnect {
                Button("Reconnect Library", systemImage: "arrow.triangle.2.circlepath") {
                    showReconnect()
                }
            }
            if isRemoteLibrary {
                Button {
                    showLibrarySettings()
                } label: {
                    Label("Library Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("source.librarySettings")
                // Only offered while browsing into an actual folder, not at the account
                // root — scoping to a folder is exactly what keeps this from pulling in
                // audio from unrelated folders elsewhere in the same remote account.
                if canAddCurrentFolder {
                    Button {
                        showAddFolderToLibrary()
                    } label: {
                        Label("Add This Folder to My Music", systemImage: "folder.badge.plus")
                    }
                    .accessibilityIdentifier("source.addFolderToLibrary")
                }
                Divider()
            }
            Button {
                Task { await AppState.shared?.download(rows: rows) }
            } label: {
                Label("Download All", systemImage: "arrow.down.circle")
            }
            #if os(iOS)
            Button {
                Task { await AppState.shared?.downloadToWatch(rows: rows) }
            } label: {
                Label("Download All to Apple Watch", systemImage: "applewatch")
            }
            Button {
                Task { await AppState.shared?.removeFromWatch(rows: rows) }
            } label: {
                Label("Remove All from Apple Watch", systemImage: "applewatch.slash")
            }
            #endif
            Divider()
            Button {
                showArtworkPicker()
            } label: {
                Label("Change Artwork", systemImage: "photo.badge.plus")
            }
            Button(role: .destructive) {
                showRemoveArtworkAlert()
            } label: {
                Label("Remove Artwork", systemImage: "trash")
            }
            Divider()
            if isRemoteLibrary {
                Button("Disconnect Library", role: .destructive) {
                    removeLibrary()
                }
            } else {
                Button("Remove Library", role: .destructive) {
                    removeLibrary()
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(Typography.body).foregroundStyle(Palette.accent)
                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("source.overflow")
    }
}

extension SourceOverflowMenu: @MainActor Equatable {
    static func == (lhs: SourceOverflowMenu, rhs: SourceOverflowMenu) -> Bool {
        lhs.isRemoteLibrary == rhs.isRemoteLibrary &&
        lhs.canReconnect == rhs.canReconnect &&
        lhs.canAddCurrentFolder == rhs.canAddCurrentFolder &&
        lhs.rows.map(\.id) == rhs.rows.map(\.id)
    }
}
