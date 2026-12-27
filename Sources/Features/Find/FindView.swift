import Foundation
import SwiftUI
import TonearmCore
import TonearmDiscovery

/// Search and discovery surface. Name search is unified across the local
/// catalog and every remote library with a search API; BPM/key/energy narrows
/// the same name to songs the Sound Index has analyzed. The pill rail switches to Jamendo or a curated
/// archive.org collection.
struct FindView: View {
    @EnvironmentObject private var appState: AppState
    @State private var mode: MyMusicSearchMode = .all
    @State private var bpmPreset: MixBPMPreset?
    @State private var mixKey: String?
    @State private var energyPreset: MixEnergyPreset?
    @FocusState private var queryFocused: Bool
    @State private var jamendoActive = false
    @State private var podcastActive = false
    @State private var appleMusicActive = false
    @State private var radioTalkActive = false
    @State private var classicalActive = false
    @State private var selectedArchiveCollection: ArchiveCollection?
    @State private var selectedCollection: CuratedCollection?
    @State private var jamendoSession = UUID()

    static let contentMinHeight: CGFloat = 160

    private var filter: MyMusicFilter {
        guard mode == .mix else { return .init() }
        return MyMusicFilter(
            mixBPM: bpmPreset.map { ($0.range.lowerBound + $0.range.upperBound) / 2 },
            mixBPMRange: bpmPreset?.range,
            mixKey: mixKey,
            energyRange: energyPreset?.range)
    }

    private var hasSearchInput: Bool {
        switch mode {
        case .all: LibrarySearchPolicy.shouldSearch(appState.searchText)
        case .mix: !filter.isEmpty || LibrarySearchPolicy.shouldSearch(appState.searchText)
        }
    }

    private var isBrowsingDiscoveryPill: Bool {
        jamendoActive || podcastActive || appleMusicActive || radioTalkActive || classicalActive
            || selectedArchiveCollection != nil || selectedCollection != nil
    }

    private var searchTaskKey: String {
        "\(mode.rawValue)|\(appState.searchText)|\(jamendoActive)|\(podcastActive)|\(appleMusicActive)|\(radioTalkActive)|\(classicalActive)|\(selectedArchiveCollection?.id ?? "")|\(selectedCollection?.id ?? "")|\(appState.libraryRevision)"
    }

    var body: some View {
        NavigationStack {
            Group {
                    if podcastActive {
                        PodcastsFindView(query: appState.searchText)
                            .accessibilityIdentifier("find.podcasts")
                    } else if appleMusicActive {
                        appleMusicSurface
                    } else if let selectedArchiveCollection {
                        ArchiveCollectionFindView(
                            collection: selectedArchiveCollection,
                            query: appState.searchText)
                            .id(selectedArchiveCollection.id)
                            .accessibilityIdentifier("find.archiveCollection")
                    } else if radioTalkActive {
                        RadioTalkFindView(query: appState.searchText)
                            .accessibilityIdentifier("find.radioTalk")
                    } else if classicalActive {
                        ClassicalFindView(query: appState.searchText)
                            .accessibilityIdentifier("find.classical")
                    } else if let selectedCollection {
                        CuratedCollectionsFindView(
                            collection: selectedCollection,
                            query: appState.searchText)
                            .id(selectedCollection.id)
                            .accessibilityIdentifier("find.collection")
                    } else if jamendoActive {
                        CreativeCommonsFindView(query: appState.searchText)
                            .id(jamendoSession)
                            .accessibilityIdentifier("find.jamendo")
                    } else if hasSearchInput {
                        if mode == .mix {
                            FilteredMusicResultsView(
                                filter: filter,
                                query: appState.searchText,
                                identifier: "find.results",
                                tap: .details)
                        } else {
                            UnifiedSearchResultsView(
                                query: appState.searchText,
                                results: appState.unifiedSearchResults,
                                isSearching: appState.isUnifiedSearching,
                                report: appState.remoteSearchReport,
                                remoteTap: .details,
                                identifier: "find.results")
                        }
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                PageHeaderSlot()
                                Text(mode == .all
                                     ? "Search your music to see results."
                                     : "Type a name, choose a BPM, key, or energy level, or combine them.")
                                    .font(Typography.callout)
                                    .foregroundStyle(Palette.inkSecondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(24)
                                    .accessibilityIdentifier("find.awaitingQuery")
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 160)
                        }
                    }
                }
                .frame(minHeight: Self.contentMinHeight, alignment: .top)
                // The visible surface contributes this header to its own lazy
                // scroll content, so Find's search field and discovery rail
                // scroll away with the results instead of staying pinned.
                .environment(\.pageHeader, PageHeaderContent(view: AnyView(pageHeader)))
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("Find")
            .largeNavigationTitle()
            .rootTabChrome(.find)
            .navigationDestination(for: LocalBrowseRoute.self) { route in
                LibraryGroupDetailView(entry: route.entry)
            }
            .navigationDestination(for: RemoteBrowseRoute.self) { route in
                SourceDetailView(source: route.source, initialRemotePath: route.path)
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    modeButton(.all, systemImage: "character.cursor.ibeam", label: "Find by name")
                    modeButton(.mix, systemImage: "metronome",
                               label: "Find by BPM, key, and energy")
                    SettingsToolbarButton(identifier: "find.settings")
                }
            }
        }
        .onChange(of: queryFocused) { _, focused in
            appState.findQueryFocused = focused
        }
        .onChange(of: appState.tab) { _, tab in
            if tab != .find { queryFocused = false }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .mix {
                jamendoActive = false
                podcastActive = false
                appleMusicActive = false
                radioTalkActive = false
                classicalActive = false
                selectedArchiveCollection = nil
                selectedCollection = nil
            }
        }
        .onChange(of: appState.showNowPlaying) { _, showing in
            if showing { queryFocused = false }
        }
        .onDisappear {
            queryFocused = false
            appState.findQueryFocused = false
        }
        .task(id: searchTaskKey) {
            guard mode == .all, !isBrowsingDiscoveryPill, hasSearchInput else { return }
            try? await Task.sleep(for: LibrarySearchPolicy.debounce)
            guard !Task.isCancelled else { return }
            await appState.runUnifiedSearch()
        }
        .task(id: appState.pendingFindCreativeCommons) {
            guard appState.pendingFindCreativeCommons else { return }
            mode = .all
            queryFocused = false
            appState.searchText = ""
            jamendoSession = UUID()
            jamendoActive = true
            podcastActive = false
            appleMusicActive = false
            radioTalkActive = false
            classicalActive = false
            selectedArchiveCollection = nil
            selectedCollection = nil
            appState.pendingFindCreativeCommons = false
        }
        .task(id: appState.pendingFindSearch) {
            guard appState.pendingFindSearch else { return }
            mode = .all
            closeDiscoveryPills()
            appState.pendingFindSearch = false
            // The field only takes focus once the tab switch has put it on screen.
            await Task.yield()
            queryFocused = true
        }
        .task(id: appState.pendingFindPodcasts) {
            guard appState.pendingFindPodcasts else { return }
            mode = .all
            queryFocused = false
            appState.searchText = ""
            jamendoActive = false
            podcastActive = true
            appleMusicActive = false
            radioTalkActive = false
            classicalActive = false
            selectedArchiveCollection = nil
            selectedCollection = nil
            appState.pendingFindPodcasts = false
        }
        #if DEBUG
        .task {
            if ScreenshotAutomation.appleMusicRequested {
                mode = .all
                appleMusicActive = true
            }
            if ScreenshotAutomation.creativeCommonsRequested {
                jamendoActive = true
            }
        }
        #endif
    }

    /// Back to searching the user's own music.
    private func closeDiscoveryPills() {
        jamendoActive = false
        podcastActive = false
        appleMusicActive = false
        radioTalkActive = false
        classicalActive = false
        selectedArchiveCollection = nil
        selectedCollection = nil
    }

    /// Live MusicKit on normal launches; a deterministic, authorization-free
    /// surface only under the screenshot flag. The capture never requests
    /// MusicKit access or starts playback.
    @ViewBuilder
    private var appleMusicSurface: some View {
        #if DEBUG
        if ScreenshotAutomation.appleMusicRequested {
            AppleMusicScreenshotView()
        } else {
            AppleMusicFindView()
        }
        #else
        AppleMusicFindView()
        #endif
    }

    /// Find's search/mode chrome and discovery pills, handed to whichever
    /// result list is visible so they live inside its scroll content.
    @ViewBuilder
    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            MyMusicSearchControls(
                mode: $mode,
                bpmPreset: $bpmPreset,
                mixKey: $mixKey,
                energyPreset: $energyPreset,
                focus: $queryFocused,
                placeholder: searchPlaceholder)
                .padding(.top, 8)

            if mode == .all {
                discoveryPillRail
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func modeButton(
        _ target: MyMusicSearchMode, systemImage: String, label: LocalizedStringKey
    ) -> some View {
        let selected = mode == target
        return Button {
            mode = target
        } label: {
            Image(systemName: systemImage)
                .font(Typography.captionStrong)
                .foregroundStyle(selected ? Palette.accentOnFill : Palette.ink)
                .frame(width: 28, height: 28)
                .background(selected ? Palette.accent : Color.clear, in: Circle())
                .contentShape(Circle())
        }
        .accessibilityIdentifier(target.identifier)
        .accessibilityLabel(label)
        .accessibilityValue(selected ? "selected" : "not selected")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Jamendo, Radio & Talk, the single Classical umbrella, the
    /// rights-filtered archive collections, then Podcasts and Apple Music at
    /// the far right, matching My Music's scope order. Local
    /// Songs/Artists/Albums scopes are intentionally gone: name search is one
    /// unified list now.
    private var discoveryPillRail: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Browse collections")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .padding(.top, 4)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                    pill(
                        title: "Jamendo",
                        selected: jamendoActive,
                        identifier: "find.scope.jamendo"
                    ) {
                        let wasActive = jamendoActive
                        podcastActive = false
                        appleMusicActive = false
                        radioTalkActive = false
                        classicalActive = false
                        selectedArchiveCollection = nil
                        selectedCollection = nil
                        jamendoActive = !wasActive
                    }

                    pill(
                        title: "Radio & Talk",
                        selected: radioTalkActive,
                        identifier: "find.scope.radioTalk"
                    ) {
                        let wasActive = radioTalkActive
                        jamendoActive = false
                        podcastActive = false
                        appleMusicActive = false
                        classicalActive = false
                        selectedArchiveCollection = nil
                        selectedCollection = nil
                        radioTalkActive = !wasActive
                    }

                    pill(
                        title: "Classical",
                        selected: classicalActive,
                        identifier: "find.scope.classical"
                    ) {
                        let wasActive = classicalActive
                        jamendoActive = false
                        podcastActive = false
                        appleMusicActive = false
                        radioTalkActive = false
                        selectedArchiveCollection = nil
                        selectedCollection = nil
                        classicalActive = !wasActive
                    }

                    ForEach(ArchiveCollection.all) { collection in
                        let isSelected = selectedArchiveCollection?.id == collection.id
                        pill(
                            title: collection.pillTitle,
                            selected: isSelected,
                            identifier: "find.scope.archive.\(collection.id)"
                        ) {
                            let wasSelected = selectedArchiveCollection?.id == collection.id
                            jamendoActive = false
                            podcastActive = false
                            appleMusicActive = false
                            radioTalkActive = false
                            classicalActive = false
                            selectedCollection = nil
                            selectedArchiveCollection = wasSelected ? nil : collection
                        }
                    }

                    pill(
                        title: "Podcasts",
                        selected: podcastActive,
                        identifier: "find.scope.podcasts"
                    ) {
                        let wasActive = podcastActive
                        jamendoActive = false
                        appleMusicActive = false
                        radioTalkActive = false
                        classicalActive = false
                        selectedArchiveCollection = nil
                        selectedCollection = nil
                        podcastActive = !wasActive
                    }

                    pill(
                        title: "Apple Music",
                        selected: appleMusicActive,
                        identifier: "find.scope.appleMusic"
                    ) {
                        let wasActive = appleMusicActive
                        jamendoActive = false
                        podcastActive = false
                        radioTalkActive = false
                        classicalActive = false
                        selectedArchiveCollection = nil
                        selectedCollection = nil
                        appleMusicActive = !wasActive
                    }
                }
            }
            .onChange(of: jamendoActive) { _, active in
                guard active else { return }
                proxy.scrollTo("find.scope.jamendo", anchor: .trailing)
            }
            .onChange(of: podcastActive) { _, active in
                guard active else { return }
                proxy.scrollTo("find.scope.podcasts", anchor: .trailing)
            }
            .onChange(of: appleMusicActive) { _, active in
                guard active else { return }
                proxy.scrollTo("find.scope.appleMusic", anchor: .trailing)
            }
            .onChange(of: radioTalkActive) { _, active in
                guard active else { return }
                proxy.scrollTo("find.scope.radioTalk", anchor: .trailing)
            }
            .onChange(of: classicalActive) { _, active in
                guard active else { return }
                proxy.scrollTo("find.scope.classical", anchor: .trailing)
            }
            .onChange(of: selectedArchiveCollection?.id) { _, id in
                guard let id else { return }
                proxy.scrollTo("find.scope.archive.\(id)", anchor: .trailing)
            }
            .onChange(of: selectedCollection?.id) { _, id in
                guard let id else { return }
                proxy.scrollTo("find.scope.collection.\(id)", anchor: .trailing)
            }
            }
            if let activeDiscoveryName {
                HStack(spacing: 5) {
                    Image(systemName: "square.stack.3d.up.fill")
                    Text("Browsing \(activeDiscoveryName)")
                }
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("find.browsingScope")
            }
        }
        .padding(.bottom, 8)
        .accessibilityIdentifier("find.scope")
    }

    /// Name shown in the "Browsing …" caption and in the search field while a
    /// discovery collection replaces the normal unified library search.
    private var activeDiscoveryName: String? {
        if jamendoActive { return String(localized: "Jamendo") }
        if radioTalkActive { return String(localized: "Radio & Talk") }
        if classicalActive { return String(localized: "Classical") }
        if let selectedArchiveCollection { return selectedArchiveCollection.title }
        if let selectedCollection { return selectedCollection.pillTitle }
        if podcastActive { return String(localized: "Apple Podcasts") }
        if appleMusicActive { return String(localized: "Apple Music") }
        return nil
    }

    private var searchPlaceholder: LocalizedStringKey {
        guard let activeDiscoveryName else { return "Search all your music…" }
        return "Search \(activeDiscoveryName)"
    }

    private func pill(title: String,
                      selected: Bool,
                      identifier: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .modifier(FilterPillLabel(selected: selected))
        }
        .buttonStyle(.plain)
        .id(identifier)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(selected ? "selected" : "not selected")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
