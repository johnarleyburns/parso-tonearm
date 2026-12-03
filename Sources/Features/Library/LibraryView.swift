import SwiftUI
import TonearmCore
import TonearmDiscovery
#if os(iOS)
import UIKit
#endif

struct LibraryView: View {
    static let contentAreaMinHeight: CGFloat = 320
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var player: AudioPlayer
    @State private var internalMode: LibraryBrowseMode = .artists
    /// The DJ entry route already owns a NavigationStack. Embedding another
    /// stack there makes the first push unstable on iPhone (and can crash when
    /// SwiftUI reconciles the two navigation paths). Keep the standalone Music
    /// tab's stack, but let feature-owned routes reuse their parent stack.
    private let ownsNavigationStack: Bool
    /// When supplied, `MyMusicView` drives the browse mode from its own
    /// unified scope bar (docs/plans/ui-simplification-plan.md item 4) —
    /// this view's own segmented picker is hidden and `mode` reads/writes
    /// through this binding instead of `internalMode`.
    private let externalMode: Binding<LibraryBrowseMode>?
    private let filter: MyMusicFilter
    private let searchRows: [TrackRow]?
    private let searchRowsRevision: Int
    private let showsSearchField: Bool
    private let showsHeader: Bool
    /// Find-only (My Music's own browsing use of this view never opts in): a "Play All" action
    /// above the results, replacing the queue with every currently-rendered row and starting
    /// playback — the same "directly play all these results" request this view already answers
    /// one group at a time via `LibraryGroupDetailView`'s own Play button.
    private let showsPlayAllButton: Bool
    @State private var renderedSections: [LibraryBrowse.Section] = []
    @State private var renderedPlaybackRows: [TrackRow] = []
    @State private var isRendering = true

    init(ownsNavigationStack: Bool = true, externalMode: Binding<LibraryBrowseMode>? = nil,
         filter: MyMusicFilter = .init(), searchRows: [TrackRow]? = nil,
         searchRowsRevision: Int = 0, showsSearchField: Bool = true,
         showsHeader: Bool = true, showsPlayAllButton: Bool = false) {
        self.ownsNavigationStack = ownsNavigationStack
        self.externalMode = externalMode
        self.filter = filter
        self.searchRows = searchRows
        self.searchRowsRevision = searchRowsRevision
        self.showsSearchField = showsSearchField
        self.showsHeader = showsHeader
        self.showsPlayAllButton = showsPlayAllButton
    }

    private var mode: LibraryBrowseMode {
        get { externalMode?.wrappedValue ?? internalMode }
        nonmutating set {
            if let externalMode { externalMode.wrappedValue = newValue } else { internalMode = newValue }
        }
    }

    /// Owner request: iPad gets two columns for Songs/Albums/Artists (and
    /// Find's local results) regardless of split-view width.
    private var usesTwoColumns: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private var renderToken: LibraryRenderToken {
        LibraryRenderToken(
            mode: mode,
            query: appState.searchText,
            libraryRevision: appState.libraryRevision,
            searchRowsRevision: searchRowsRevision,
            musicalInfoRevision: appState.musicalInfoRevision,
            filter: filter)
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
        ScrollViewReader { proxy in
                ZStack(alignment: .trailing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if showsHeader {
                                ScreenHeader(title: "Music")
                            }
                            if showsSearchField {
                                SearchField(text: $appState.searchText, placeholder: "Search all your music…")
                                    .padding(.top, 12)
                                    .padding(.bottom, 12)
                            }

                            if externalMode == nil {
                                Picker("Music View", selection: Binding(get: { mode }, set: { mode = $0 })) {
                                    ForEach(LibraryBrowseMode.allCases) { mode in
                                        Text(mode.title).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .padding(.bottom, 16)
                            }

                            if showsPlayAllButton, !renderedPlaybackRows.isEmpty {
                                playAllButton
                            }

                            if renderedPlaybackRows.isEmpty, isRendering || !appState.didLoadLibraryOnce {
                                // Real report: "My Music says I have no
                                // music, then a few seconds later loads it
                                // all in" — show a real loading state until
                                // the first reload() actually finishes,
                                // never the empty state prematurely.
                                VStack(spacing: 14) {
                                    ProgressView().tint(Palette.accent)
                                    Text("Loading your music…")
                                        .font(Typography.callout)
                                        .foregroundStyle(Palette.inkTertiary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 6)
                            } else if renderedPlaybackRows.isEmpty {
                                // Real report: Find's BPM/Key mode showed "Your music is
                                // empty" (with the add-a-library CTA) for a search that simply
                                // matched nothing — `appState.searchText` is often empty there
                                // too, since the query came from a BPM/Key filter,
                                // not the text field. `LibraryEmptyStatePolicy` distinguishes a
                                // genuinely empty library from a search/filter with no matches.
                                let isUnfilteredBrowsing = LibraryEmptyStatePolicy.isUnfilteredBrowsing(
                                    searchText: appState.searchText, searchRows: searchRows, filter: filter)
                                if isUnfilteredBrowsing {
                                    VStack(spacing: 14) {
                                        EmptyStateView(icon: "music.note",
                                                       title: "Your music is empty",
                                                       message: "Add an archive.org library, remote library, or local folder to fill Music.")
                                        AddRemoteLibraryButton(compact: true)
                                            .padding(.horizontal, 2)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 6)
                                } else {
                                    // Find's standard, glass-style "no results" state
                                    // (search text is empty for a BPM/Key query).
                                    ContentUnavailableView.search(text: appState.searchText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.top, 6)
                                        .accessibilityIdentifier("library.noResults")
                                }
                            } else {
                                ForEach(renderedSections) { section in
                                    SectionHeader(verbatim: section.indexTitle,
                                                  trailing: "\(section.entries.count)")
                                        .id(section.indexTitle)
                                        .padding(.top, 6)
                                    if usesTwoColumns {
                                        LazyVGrid(
                                            columns: [
                                                GridItem(.flexible(), spacing: 12),
                                                GridItem(.flexible(), spacing: 12),
                                            ],
                                            alignment: .leading,
                                            spacing: 6
                                        ) {
                                            ForEach(section.entries) { entry in
                                                entryRow(entry, playbackRows: renderedPlaybackRows)
                                                    .padding(.vertical, 4)
                                                    .padding(.horizontal, 6)
                                                    .background(
                                                        Palette.surface.opacity(0.55),
                                                        in: RoundedRectangle(cornerRadius: 10))
                                            }
                                        }
                                        .padding(.bottom, 4)
                                    } else {
                                        ForEach(section.entries) { entry in
                                            entryRow(entry, playbackRows: renderedPlaybackRows)
                                            Divider().overlay(Palette.hairline)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(minHeight: Self.contentAreaMinHeight, alignment: .top)
                        .padding(.horizontal, 18)
                        .padding(.trailing, renderedSections.count > 1 ? 22 : 0)
                        .padding(.bottom, 160)
                    }
                    indexRail(proxy, sections: renderedSections)
                }
            }
            .navigationDestination(for: LibraryBrowse.Entry.self) { entry in
                LibraryGroupDetailView(entry: entry)
            }
        .foregroundStyle(Palette.ink)
        .task(id: appState.searchText) {
            guard LibrarySearchPolicy.shouldSearch(appState.searchText) else {
                await appState.runSearch()
                return
            }
            try? await Task.sleep(for: LibrarySearchPolicy.debounce)
            guard !Task.isCancelled else { return }
            await appState.runSearch()
        }
        .task(id: renderToken) {
            let source = AmbientLibraryPolicy.visibleRows(
                searchRows ?? (appState.searchText.isEmpty ? appState.allTracks : appState.searchResults))
            let info = appState.musicalInfo
            let selectedMode = mode
            let selectedFilter = filter
            isRendering = true
            let result = await Task.detached(priority: .userInitiated) {
                let filtered = selectedFilter.isEmpty
                    ? source
                    : source.filter { selectedFilter.matches(info[$0.id] ?? DJLoadTrackInfo()) }
                var sections = LibraryBrowse.sections(for: selectedMode, rows: filtered)
                if selectedMode == .albums {
                    sections = sections.map { section in
                        LibraryBrowse.Section(
                            indexTitle: section.indexTitle,
                            entries: section.entries.map { entry in
                                var entry = entry
                                let values = entry.rows.compactMap { info[$0.id]?.bpm }
                                    .filter { $0.isFinite && $0 > 0 }
                                entry.averageBPM = values.isEmpty
                                    ? nil
                                    : values.reduce(0, +) / Double(values.count)
                                return entry
                            })
                    }
                }
                return (filtered, sections)
            }.value
            guard !Task.isCancelled else { return }
            renderedPlaybackRows = result.0
            renderedSections = result.1
            isRendering = false
        }
    }

    private var playAllButton: some View {
        Button {
            let rows = renderedPlaybackRows
            Task {
                let fresh = await appState.freshenedQueueStart(rows, startAt: 0)
                player.play(tracks: fresh, startAt: 0, source: .library)
            }
        } label: {
            Label("Play All", systemImage: "play.fill")
                .font(Typography.callout)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(Palette.accentOnFill)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("library.playAll")
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func entryRow(_ entry: LibraryBrowse.Entry, playbackRows: [TrackRow]) -> some View {
        if entry.kind == .song, let row = entry.rows.first {
            Button {
                if let idx = playbackRows.firstIndex(where: { $0.id == row.id }) {
                    Task {
                        let fresh = await appState.freshenedQueueStart(playbackRows, startAt: idx)
                        player.playLibraryResult(fresh, startAt: idx) { text in
                            ToastCenter.shared.info(text, tag: AudioPlayer.queueReplacedToastTag)
                        }
                    }
                }
            } label: {
                TrackRowView(row: row, showArtwork: true)
            }
            .buttonStyle(.plain)
            .trackContextMenu(row)
        } else {
            NavigationLink(value: entry) {
                LibraryBrowseEntryRow(entry: entry)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func indexRail(_ proxy: ScrollViewProxy,
                           sections: [LibraryBrowse.Section]) -> some View {
        if sections.count > 1 {
            VStack(spacing: 2) {
                ForEach(sections.map(\.indexTitle), id: \.self) { index in
                    Button {
                        Motion.perform(Motion.emphasized) {
                            proxy.scrollTo(index, anchor: .top)
                        }
                    } label: {
                        Text(index)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.accent)
                            .frame(width: 18, height: 16)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, 4)
        }
    }
}

private struct LibraryRenderToken: Equatable {
    let mode: LibraryBrowseMode
    let query: String
    let libraryRevision: Int
    let searchRowsRevision: Int
    let musicalInfoRevision: Int
    let filter: MyMusicFilter
}

private struct LibraryBrowseEntryRow: View {
    let entry: LibraryBrowse.Entry

    var body: some View {
        HStack(spacing: 11) {
            // Albums/Artists/Genres previously always showed a generic SF
            // Symbol here — real artwork only ever appeared in the Songs
            // browse mode (TrackRowView), which read as a real bug once
            // Songs got its own artwork icon ("I see a lot of artwork [in
            // Songs], but if I browse by Albums or Artists I see zero
            // artwork"). A representative track's art (the group's first
            // row) is a real, meaningful thumbnail for an album or artist;
            // falls back to the same icon as before when there's no art to
            // find.
            ArtworkView(trackRow: entry.rows.first, seed: entry.title,
                        cornerRadius: 8, fallbackIcon: icon, thumbnailMaxDimension: 28)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                ViewThatFits(in: .horizontal) {
                    Text(entry.title)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(entry.title)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                }
                if let subtitle = entry.subtitle {
                    Text(subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                if let averageBPM = entry.averageBPM {
                    Text("AVG \(String(format: "%.1f", averageBPM)) BPM")
                        .font(Typography.monoStrong)
                        .foregroundStyle(Palette.accent)
                }
            }
            Spacer(minLength: 8)
            Text("\(entry.rows.count)")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch entry.kind {
        case .artist: return "music.mic"
        case .album: return "square.stack"
        case .song: return "music.note"
        case .genre: return "tag"
        }
    }

}

/// Album-detail overflow menu. Kept separate and non-observing so the parent screen's playback
/// and library updates cannot rebuild it while it is open.
private struct LibraryAlbumActionsMenu: View {
    let showArtworkPicker: () -> Void
    let showRemoveArtworkAlert: () -> Void

    var body: some View {
        Menu {
            Button { showArtworkPicker() } label: {
                Label("Change Artwork", systemImage: "photo.badge.plus")
            }
            Button(role: .destructive) { showRemoveArtworkAlert() } label: {
                Label("Remove Artwork", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(Typography.body)
                .foregroundStyle(Palette.accent)
                .frame(width: 33, height: 33)
                .glassSurface(cornerRadius: 16.5)
        }
        .accessibilityLabel("Album actions")
    }
}

extension LibraryAlbumActionsMenu: @MainActor Equatable {
    static func == (lhs: LibraryAlbumActionsMenu, rhs: LibraryAlbumActionsMenu) -> Bool {
        true
    }
}

private struct LibraryGroupDetailView: View {
    @State private var entry: LibraryBrowse.Entry
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showArtworkPicker = false
    @State private var showRemoveArtworkAlert = false

    init(entry: LibraryBrowse.Entry) {
        _entry = State(initialValue: entry)
    }

    private var mode: LibraryBrowseMode {
        switch entry.kind {
        case .artist: .artists
        case .album: .albums
        case .song: .songs
        case .genre: .genres
        }
    }

    private var albumId: Int64? {
        guard entry.kind == .album else { return nil }
        return entry.rows.first?.album?.id
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                navRow
                Text(entry.title)
                    .font(Typography.title)
                    .lineLimit(3)
                    .padding(.top, 10)
                if let subtitle = entry.subtitle {
                    Text(subtitle)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.accent)
                        .padding(.top, 4)
                }
                if entry.kind == .album, let averageBPM {
                    Text("Average \(averageBPM, format: .number.precision(.fractionLength(1))) BPM")
                        .font(Typography.monoStrong)
                        .foregroundStyle(Palette.accent)
                        .padding(.top, 3)
                }
                cta.padding(.top, 14).padding(.bottom, 12)
                if usesTwoColumns {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                        ],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(Array(entry.rows.enumerated()), id: \.element.id) { idx, row in
                            detailTrackButton(row, index: idx)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .background(
                                    Palette.surface.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                } else {
                    ForEach(Array(entry.rows.enumerated()), id: \.element.id) { idx, row in
                        detailTrackButton(row, index: idx)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 160)
        }
        .background(Palette.libraryBackground.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .navigationBarBackButtonHidden()
        .task(id: appState.libraryRevision) {
            // This screen owns a value snapshot from navigation. After a
            // metadata edit, resolve the same group id against the fresh
            // library so the pushed detail cannot keep showing old rows (or
            // keep a track that moved to another album/artist/genre).
            let rows = appState.allTracks
            let mode = mode
            let entryID = entry.id
            let fresh = await Task.detached(priority: .userInitiated) {
                LibraryBrowse.sections(for: mode, rows: rows)
                    .lazy.flatMap(\.entries)
                    .first { $0.id == entryID }
            }.value
            guard !Task.isCancelled else { return }
            if let fresh {
                entry = fresh
            } else {
                // The edited track was the last member of this group.
                dismiss()
            }
        }
    }

    private func detailTrackButton(_ row: TrackRow, index: Int) -> some View {
        Button {
            Task {
                let fresh = await appState.freshenedQueueStart(entry.rows, startAt: index)
                AudioPlayer.shared.play(tracks: fresh, startAt: index, source: .library)
            }
        } label: {
            TrackRowView(row: row, showArtwork: true)
        }
        .buttonStyle(.plain)
        .trackContextMenu(row)
    }

    private var usesTwoColumns: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private var navRow: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(Typography.body)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 33, height: 33)
                    .glassSurface(cornerRadius: 16.5)
            }
            .accessibilityLabel("Back")
            Spacer()
            if let albumId {
                LibraryAlbumActionsMenu(
                    showArtworkPicker: { showArtworkPicker = true },
                    showRemoveArtworkAlert: { showRemoveArtworkAlert = true }
                )
                .equatable()
                .artworkImagePicker(isPresented: $showArtworkPicker) { data in
                    guard await appState.assignCustomArtwork(albumId: albumId, data: data) else { return }
                    ArtworkInvalidation.shared.invalidate()
                }
                .alert("Remove Artwork", isPresented: $showRemoveArtworkAlert) {
                    Button("Cancel", role: .cancel) {}
                    Button("Remove", role: .destructive) {
                        Task {
                            await appState.clearCustomArtwork(albumId: albumId)
                            ArtworkInvalidation.shared.invalidate()
                        }
                    }
                } message: {
                    Text("This will remove the custom artwork for this album.")
                }
            }
        }
        .padding(.top, 8)
    }

    private var cta: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    let fresh = await appState.freshenedQueueStart(entry.rows, startAt: 0)
                    AudioPlayer.shared.play(tracks: fresh, startAt: 0, source: .library)
                }
            } label: {
                ctaLabel(icon: "play.fill", title: "Play")
            }
            Button {
                AudioPlayer.shared.shuffle = true
                let shuffled = entry.rows.shuffled()
                Task {
                    let fresh = await appState.freshenedQueueStart(shuffled, startAt: 0)
                    AudioPlayer.shared.play(tracks: fresh, startAt: 0, source: .library)
                }
            } label: {
                ctaLabel(icon: "shuffle", title: "Shuffle")
            }
        }
    }

    private var averageBPM: Double? {
        let values = entry.rows.compactMap { appState.musicalInfo[$0.id]?.bpm }
            .filter { $0.isFinite && $0 > 0 }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func ctaLabel(icon: String, title: LocalizedStringKey) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
            Text(title)
        }
        .font(Typography.body)
        .foregroundStyle(Palette.accent)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .glassSurface(cornerRadius: 21)
    }
}

struct SectionHeader: View {
    let title: Text
    var trailing: Text?

    init(title: LocalizedStringKey, trailing: LocalizedStringKey? = nil) {
        self.title = Text(title)
        self.trailing = trailing.map { Text($0) }
    }

    /// Dynamic content (an index letter, a count) that must not be looked up
    /// in the string catalog.
    init(verbatim title: String, trailing: String? = nil) {
        self.title = Text(verbatim: title)
        self.trailing = trailing.map { Text(verbatim: $0) }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            title.font(Typography.headline)
            Spacer()
            if let trailing {
                trailing.font(Typography.callout).foregroundStyle(Palette.accent)
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 10)
    }
}
