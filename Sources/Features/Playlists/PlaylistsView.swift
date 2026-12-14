import SwiftUI
import TonearmCore

struct PlaylistsView: View {
    @EnvironmentObject var appState: AppState
    /// My Music already owns a `NavigationStack` when embedding this view as
    /// a scope — a second nested stack there makes the first push unstable
    /// (same reasoning as `LibraryView.ownsNavigationStack`).
    private let ownsNavigationStack: Bool
    @State private var playlistToRename: Playlist?
    @State private var playlistToDelete: Playlist?
    @State private var renameTitle = ""
    @State private var pinnedIds: Set<Int64> = PinnedPlaylistsStore.pinnedIds()

    init(ownsNavigationStack: Bool = true) {
        self.ownsNavigationStack = ownsNavigationStack
    }

    /// Pinned playlists first (stable otherwise — Swift's `sorted` has been
    /// guaranteed stable since Swift 5), so pinning surfaces what you
    /// actually use without otherwise reordering the list.
    private var sortedPlaylists: [Playlist] {
        appState.playlists.sorted { a, b in
            let aPinned = pinnedIds.contains(a.id ?? -1)
            let bPinned = pinnedIds.contains(b.id ?? -1)
            return aPinned && !bPinned
        }
    }

    private func togglePin(_ playlist: Playlist) {
        pinnedIds = PinnedPlaylistsStore.togglePin(playlist.id)
    }

    var body: some View {
        Group {
            if ownsNavigationStack {
                NavigationStack { content }
            } else {
                content
            }
        }
    }

    @ViewBuilder
    private var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                List {
                    PageHeaderSlot()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    // NavigationRow already draws its own trailing chevron
                    // for this app's custom row styling — wrapping it
                    // directly in `NavigationLink(value:) { ... }` also gets
                    // SwiftUI's OWN built-in disclosure chevron in a `List`,
                    // producing two ">" glyphs (real regression report: "I'm
                    // seeing the 'double >' again"). Fix: an invisible
                    // NavigationLink drives navigation while `NavigationRow`
                    // stays plain content — same tap target, only one
                    // visible chevron. A `.background(...)`-attached
                    // NavigationLink plus `.accessibilityHidden(true)` was
                    // tried first but still left TWO accessibility elements
                    // (the NavigationLink's own Button trait survives
                    // `accessibilityHidden` inside a `List` row in practice).
                    // Putting both views in a `ZStack` and combining at THAT
                    // level merges everything, NavigationLink's Button trait
                    // included, into one accessibility element with one
                    // identifier — which is what XCUITest's single-match
                    // identifier lookup needs.
                    ForEach(sortedPlaylists) { playlist in
                        ZStack(alignment: .leading) {
                            NavigationLink(value: playlist) { EmptyView() }.opacity(0)
                            PlaylistNavigationRow(playlist: playlist, isPinned: pinnedIds.contains(playlist.id ?? -1))
                        }
                            .accessibilityElement(children: .combine)
                            .modifier(PlaylistRowContextMenu(
                                playlist: playlist,
                                isPinned: pinnedIds.contains(playlist.id ?? -1),
                                togglePin: { togglePin(playlist) },
                                rename: { beginRename(playlist) },
                                delete: { playlistToDelete = playlist }
                            ))
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    playlistToDelete = playlist
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18))
                    .listRowBackground(Color.clear)

                    if appState.playlists.isEmpty && !appState.didLoadLibraryOnce {
                        ProgressView("Loading playlists…")
                            .frame(maxWidth: .infinity).padding(.vertical, 24)
                            .accessibilityIdentifier("playlists.loading")
                    } else if appState.playlists.isEmpty {
                        EmptyStateView(icon: "music.note.list",
                                       title: "Create a playlist",
                                       message: "Tap + to create a playlist from Music, or add a local folder.")
                            .padding(.top, 24)
                            .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18))
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .foregroundStyle(Palette.ink)
            .background(Palette.libraryBackground.ignoresSafeArea())
            // Real gap found auditing: PlaylistDetailView holds its own
            // separate `pinnedIds` @State — pinning/unpinning there never
            // reached this list's copy, so returning from the detail view
            // showed a stale pin order/glyph until the whole view was torn
            // down and rebuilt. Resync on every reappearance (NavigationStack
            // pop triggers this) rather than only reading once at init.
            .onAppear { pinnedIds = PinnedPlaylistsStore.pinnedIds() }
            .navigationDestination(for: Playlist.self) { playlist in
                PlaylistDetailView(playlist: playlist)
            }
            .hiddenNavigationBar(when: ownsNavigationStack)
            .renamePlaylistAlert(
                playlist: $playlistToRename,
                title: $renameTitle,
                submit: { playlist, title in
                    Task { await appState.renamePlaylist(playlist, title: title) }
                })
            .alert("Delete Playlist?", isPresented: Binding(
                get: { playlistToDelete != nil },
                set: { if !$0 { playlistToDelete = nil } }
            )) {
                Button("Cancel", role: .cancel) { playlistToDelete = nil }
                Button("Delete", role: .destructive) {
                    guard let playlist = playlistToDelete else { return }
                    playlistToDelete = nil
                    Task { await appState.deletePlaylist(playlist) }
                }
            } message: {
                Text("This removes the playlist but does not delete its tracks from Music.")
            }
    }

    private func beginRename(_ playlist: Playlist) {
        playlistToRename = playlist
        renameTitle = playlist.title
    }
}

struct PlaylistDetailView: View {
    let playlist: Playlist
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.editMode) private var editMode
    #endif
    @State private var tracks: [PlaylistTrackRow] = []
    @State private var hasAnalyzedBPM = false
    @State private var playlistToRename: Playlist?
    @State private var renameTitle = ""
    @State private var showAddTracks = false
    @State private var pinnedIds: Set<Int64> = PinnedPlaylistsStore.pinnedIds()
    @State private var detail: TrackDetail?

    private var currentPlaylist: Playlist {
        guard let id = playlist.id else { return playlist }
        return appState.playlists.first(where: { $0.id == id }) ?? playlist
    }

    private var trackRows: [TrackRow] {
        tracks.map(\.row)
    }

    /// iPhone reveals reorder/delete/sort behind Edit; a Mac list reorders by
    /// drag and deletes with the Delete key at any time, so the sort action
    /// is always offered there.
    private var isEditingTracks: Bool {
        #if os(iOS)
        editMode?.wrappedValue == .active
        #else
        true
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                BackChevronButton(identifier: "playlist.back") { dismiss() }
                Spacer()
                Button { playAll() } label: {
                    Image(systemName: "play.fill")
                        .font(Typography.callout)
                        .foregroundStyle(Palette.accentOnFill)
                        .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                        .background(Palette.accent, in: Circle())
                }
                .accessibilityLabel("Play Playlist")
                .accessibilityHint("Starts this playlist from the beginning")
                .accessibilityIdentifier("playlist.play")
                .disabled(tracks.isEmpty)
                #if os(iOS)
                EditButton()
                    .font(Typography.callout)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("playlist.edit")
                #endif
                if isEditingTracks {
                    Button {
                        Task {
                            await appState.sortPlaylistByBPM(currentPlaylist)
                            await loadTracks()
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(Typography.callout)
                            .foregroundStyle(Palette.accent)
                            .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                    }
                    .accessibilityLabel("Sort by BPM order")
                    .accessibilityHint("Requires at least one analyzed BPM")
                    .accessibilityIdentifier("playlist.sortByBPM")
                    .disabled(!hasAnalyzedBPM)
                }
                HeaderIconGroup {
                    Button { showAddTracks = true } label: {
                        Image(systemName: "plus")
                            .font(Typography.body).foregroundStyle(Palette.accent)
                            .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add tracks")
                    .accessibilityIdentifier("playlist.add")
                    PlaylistOverflowMenu(
                        isPinned: pinnedIds.contains(currentPlaylist.id ?? -1),
                        hasAnalyzedBPM: hasAnalyzedBPM,
                        togglePin: {
                            pinnedIds = PinnedPlaylistsStore.togglePin(currentPlaylist.id)
                        },
                        rename: { beginRename(currentPlaylist) },
                        sortByBPM: {
                            Task {
                                await appState.sortPlaylistByBPM(currentPlaylist)
                                await loadTracks()
                            }
                        },
                        downloadAll: {
                            Task { await appState.download(rows: trackRows) }
                        },
                        downloadAllToWatch: {
                            Task { await appState.downloadAllToWatch(playlistId: currentPlaylist.id ?? -1) }
                        },
                        removeAllFromWatch: {
                            Task { await appState.removeAllFromWatch() }
                        }
                    )
                    .equatable()
                }
            }
            .padding(.top, 8)
            .padding(.horizontal, 18)

            Text(currentPlaylist.title)
                .font(Typography.title).kerning(-0.5)
                .padding(.top, 12)
                .padding(.horizontal, 18)
            Text("\(tracks.count) tracks")
                .font(Typography.callout).foregroundStyle(Palette.inkTertiary)
                .padding(.top, 2).padding(.bottom, 8)
                .padding(.horizontal, 18)

            List {
                ForEach(tracks) { item in
                    Button {
                        detail = TrackDetail(row: item.row)
                    } label: {
                        TrackRowView(row: item.row, showArtwork: true,
                                     showsDetailChevron: true)
                    }
                    .buttonStyle(.plain)
                    .trackContextMenu(item.row)
                    .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18))
                    .listRowBackground(Color.clear)
                }
                .onMove(perform: moveTracks)
                .onDelete(perform: deleteTracks)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.libraryBackground.ignoresSafeArea())
        .navigationBarBackButtonHidden()
        .trackDetailSheet(for: $detail)
        .task(id: currentPlaylist.id) {
            await loadTracks()
        }
        .onChange(of: appState.libraryRevision) { _, _ in
            // The open playlist owns its own PlaylistTrackRow snapshot; an
            // edit made from its long-press menu must not leave old
            // title/artist/album text in this list.
            Task { await loadTracks() }
        }
        .sheet(isPresented: $showAddTracks) {
            AddTracksToPlaylistSheet(playlist: currentPlaylist) { await loadTracks() }
                .sheetDismissChrome()
        }
        .renamePlaylistAlert(
            playlist: $playlistToRename,
            title: $renameTitle,
            submit: { playlist, title in
                Task { await appState.renamePlaylist(playlist, title: title) }
            })
    }

    private func playAll() {
        guard !tracks.isEmpty else { return }
        AudioPlayer.shared.play(tracks: trackRows, startAt: 0, source: .playlist(currentPlaylist))
    }

    private func moveTracks(from source: IndexSet, to destination: Int) {
        tracks = rows(for: PlaylistEditor.move(tracks.map(\.item), fromOffsets: source, toOffset: destination))
        Task {
            await appState.reorderPlaylist(currentPlaylist, fromOffsets: source, toOffset: destination)
            await loadTracks()
        }
    }

    private func deleteTracks(at offsets: IndexSet) {
        tracks = rows(for: PlaylistEditor.remove(tracks.map(\.item), atOffsets: offsets))
        Task {
            await appState.removeFromPlaylist(currentPlaylist, atOffsets: offsets)
            await loadTracks()
        }
    }

    private func rows(for items: [PlaylistItem]) -> [PlaylistTrackRow] {
        items.compactMap { item in
            tracks.first(where: { $0.item.id == item.id }).map { existing in
                PlaylistTrackRow(item: item, row: existing.row)
            }
        }
    }

    private func loadTracks() async {
        guard let id = currentPlaylist.id else { return }
        tracks = (try? await appState.store.playlistTrackRows(playlistId: id)) ?? []
        hasAnalyzedBPM = (try? await appState.store.playlistHasAnalyzedBPM(id: id)) ?? false
    }

    private func beginRename(_ playlist: Playlist) {
        playlistToRename = playlist
        renameTitle = playlist.title
    }
}

private extension View {
    func renamePlaylistAlert(
        playlist: Binding<Playlist?>,
        title: Binding<String>,
        submit: @escaping (Playlist, String) -> Void
    ) -> some View {
        alert("Rename Playlist", isPresented: Binding(
            get: { playlist.wrappedValue != nil },
            set: { if !$0 { playlist.wrappedValue = nil } }
        )) {
            TextField("Name", text: title)
            Button("Cancel", role: .cancel) {
                playlist.wrappedValue = nil
            }
            Button("Save") {
                if let playlist = playlist.wrappedValue {
                    submit(playlist, title.wrappedValue)
                }
                playlist.wrappedValue = nil
            }
        }
    }
}

/// Playlist-detail overflow menu, extracted so `AudioPlayer`/`AppState` ticks cannot rebuild it
/// while open. Actions stay closures because pin/rename/sort all update the presenting screen.
private struct PlaylistOverflowMenu: View {
    let isPinned: Bool
    let hasAnalyzedBPM: Bool
    let togglePin: () -> Void
    let rename: () -> Void
    let sortByBPM: () -> Void
    let downloadAll: () -> Void
    let downloadAllToWatch: () -> Void
    let removeAllFromWatch: () -> Void

    var body: some View {
        Menu {
            Button { togglePin() } label: {
                if isPinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            Button { rename() } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button { sortByBPM() } label: {
                Label("Sort by BPM order", systemImage: "arrow.up.arrow.down")
            }
            .disabled(!hasAnalyzedBPM)
            Button { downloadAll() } label: {
                Label("Download All", systemImage: "arrow.down.circle")
            }
            #if os(iOS)
            Menu {
                Button { downloadAllToWatch() } label: {
                    Label("Download All to Apple Watch", systemImage: "applewatch")
                }
                Button { removeAllFromWatch() } label: {
                    Label("Remove All from Apple Watch", systemImage: "applewatch.slash")
                }
            } label: {
                Label("Apple Watch", systemImage: "applewatch")
            }
            #endif
        } label: {
            Image(systemName: "ellipsis")
                .font(Typography.callout).foregroundStyle(Palette.accent)
                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("playlist.overflow")
    }
}

extension PlaylistOverflowMenu: @MainActor Equatable {
    static func == (lhs: PlaylistOverflowMenu, rhs: PlaylistOverflowMenu) -> Bool {
        lhs.isPinned == rhs.isPinned && lhs.hasAnalyzedBPM == rhs.hasAnalyzedBPM
    }
}

/// Playlist-list context menu, kept non-observing so the app's watch/library ticks cannot rebuild
/// an open menu.
private struct PlaylistRowContextMenu: ViewModifier {
    let playlist: Playlist
    let isPinned: Bool
    let togglePin: () -> Void
    let rename: () -> Void
    let delete: () -> Void

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { togglePin() } label: {
                if isPinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            Button { rename() } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) { delete() } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

/// A playlist row that shows real artwork from its first track (real request: "I want each
/// playlist to have artwork from its underlying tracks") instead of one generic icon shared by
/// every playlist. Its own tiny view so it can hold the fetched track in `@State` without
/// touching `NavigationRow`'s existing (icon-only) callers — the same lazy-per-row `.task` pattern
/// `ArtworkView`/`TrackRowView` already use for lists that can hold many rows.
private struct PlaylistNavigationRow: View {
    let playlist: Playlist
    var isPinned: Bool = false
    @State private var firstTrack: TrackRow?

    var body: some View {
        NavigationRow(
            icon: playlist.kind == .folder ? "folder.fill" : "music.note.list",
            title: playlist.title,
            subtitle: playlist.kind == .folder ? String(localized: "Folder playlist") : String(localized: "Manual playlist"),
            leadingArtwork: firstTrack,
            isPinned: isPinned)
            .task(id: playlist.id) {
                guard let id = playlist.id, let appState = AppState.shared else { return }
                firstTrack = (try? await appState.store.playlistItems(playlistId: id))?.first
            }
    }
}

struct NavigationRow: View {
    let icon: String
    let title: String
    let subtitle: String
    /// When set, a real track's artwork (or its deterministic color-identity gradient, from
    /// `ArtworkView`) replaces the plain SF Symbol tile — used for playlist rows so each playlist
    /// reads by its own music, not one generic icon shared by every playlist in the list.
    var leadingArtwork: TrackRow? = nil
    /// A pinned playlist (docs/plans/carplay-and-competitor-gaps-plan.md
    /// item 2) shows a small pin glyph so pinning is visibly discoverable,
    /// not just a silent sort-order change.
    var isPinned: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            if let leadingArtwork {
                ArtworkView(trackRow: leadingArtwork, seed: title, cornerRadius: Metrics.cornerSmall,
                            fallbackIcon: icon, thumbnailMaxDimension: Metrics.artworkPlaylist)
                    .frame(width: 42, height: 42)
            } else {
                Image(systemName: icon)
                    .font(Typography.body)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 42, height: 42)
                    .glassSurface(cornerRadius: Metrics.cornerSmall)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typography.callout)
                Text(subtitle).font(Typography.caption).foregroundStyle(Palette.inkTertiary)
            }
            Spacer()
            if isPinned {
                Image(systemName: "pin.fill")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
            }
            Image(systemName: "chevron.right").font(Typography.callout).foregroundStyle(Palette.inkTertiary)
        }
        .padding(.vertical, 8)
        // Now that this is plain content (not wrapped directly in
        // NavigationLink — see the chevron fix above), it must explicitly
        // collapse into ONE accessibility element itself; without this each
        // child (icon/title/subtitle/chevron) exposes its own element, all
        // carrying whatever `.accessibilityIdentifier` the caller applies to
        // the row as a whole — which broke the UI smoke test ("Multiple
        // matching elements found for a caller-applied row identifier).
        .accessibilityElement(children: .combine)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(Typography.display)
                .foregroundStyle(Palette.inkTertiary)
            Text(title).font(Typography.headline)
            Text(message)
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 30)
    }
}
