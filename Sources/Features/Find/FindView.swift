import Foundation
import SwiftUI
import TonearmCore
import TonearmDiscovery

/// Search surface. My Music intentionally remains a browsing surface; all
/// text and BPM/key search controls live here.
struct FindView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayer
    @State private var mode: MyMusicSearchMode = .all
    @State private var browseMode: LibraryBrowseMode = FindResultScopePolicy.initialMode
    @State private var bpmPreset: MixBPMPreset?
    @State private var mixKey: String?
    @State private var queryFocused = false
    @State private var creativeCommonsActive = false
    @State private var selectedCollection: CuratedCollection?
    @State private var creativeCommonsSession = UUID()

    // Reduced from 320 — a tall header (BPM/Key's two chip rows) plus a 320pt floor could still
    // exceed a small device's available content height even once the header itself can compress
    // (see the `.fixedSize` removal below). This floor only needs to keep the empty/placeholder
    // state from looking cramped; it doesn't need to match LibraryView's own internal minimum
    // (LibraryView.contentAreaMinHeight), which lives inside LibraryView's own ScrollView and so
    // can never itself force this screen to overflow.
    static let contentMinHeight: CGFloat = 160

    private var filter: MyMusicFilter {
        guard mode == .mix else { return .init() }
        return MyMusicFilter(
            mixBPM: bpmPreset.map { ($0.range.lowerBound + $0.range.upperBound) / 2 },
            mixBPMRange: bpmPreset?.range,
            mixKey: mixKey)
    }

    private var hasSearchInput: Bool {
        switch mode {
        case .all: LibrarySearchPolicy.shouldSearch(appState.searchText)
        case .mix: bpmPreset != nil || mixKey != nil
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        MyMusicSearchControls(mode: $mode, bpmPreset: $bpmPreset,
                                              mixKey: $mixKey,
                                              isQueryFocused: $queryFocused)
                        // BPM/Key results are always flat songs (their own controls above
                        // replace this picker entirely) — grouping a filter into
                        // albums/artists would scatter them across unrelated groups. Only
                        // Name search has a meaningful type to pick.
                        if mode == .all {
                            findScopePicker
                        }
                    }

                Group {
                if let selectedCollection {
                    CuratedCollectionsFindView(collection: selectedCollection,
                                               query: appState.searchText)
                        .id(selectedCollection.id)
                        .accessibilityIdentifier("find.collection")
                } else if creativeCommonsActive {
                    CreativeCommonsFindView(query: appState.searchText)
                        .id(creativeCommonsSession)
                        .accessibilityIdentifier("find.creativeCommons")
                } else if hasSearchInput {
                LibraryView(ownsNavigationStack: false,
                            externalMode: $browseMode,
                            filter: filter,
                            showsSearchField: false,
                            showsHeader: false,
                            showsPlayAllButton: true)
                    .accessibilityIdentifier("find.results")
                } else {
                    Text("Search your music to see results.")
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("find.awaitingQuery")
                }
                }
                .frame(minHeight: Self.contentMinHeight, alignment: .top)
            }
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("Find")
            .largeNavigationTitle()
            .rootTabChrome(.find)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    modeButton(.all, systemImage: "character.cursor.ibeam", label: "Find by name")
                    modeButton(.mix, systemImage: "metronome", label: "Find by key")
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
                browseMode = .songs
                creativeCommonsActive = false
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
        .task(id: appState.pendingFindCreativeCommons) {
            guard appState.pendingFindCreativeCommons else { return }
            mode = .all
            queryFocused = false
            appState.searchText = ""
            creativeCommonsSession = UUID()
            creativeCommonsActive = true
            selectedCollection = nil
            appState.pendingFindCreativeCommons = false
        }
        #if DEBUG
        .task {
            if ScreenshotAutomation.creativeCommonsRequested {
                creativeCommonsActive = true
            }
        }
        #endif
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

    /// Genres excluded — not useful as a Find result type (My Music's own Genres browsing,
    /// `LibraryBrowseMode.genres`, is unaffected; this filters only this picker's options).
    private var findScopeOptions: [LibraryBrowseMode] {
        LibraryBrowseMode.allCases.filter { $0 != .genres }
    }

    private var findScopePicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(findScopeOptions) { candidate in
                        let selected = candidate == browseMode && !creativeCommonsActive
                        Button {
                            creativeCommonsActive = false
                            selectedCollection = nil
                            browseMode = candidate
                        } label: {
                            Text(candidate.title)
                                .font(Typography.caption)
                                .foregroundStyle(selected ? Palette.accentOnFill : Palette.inkSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selected ? Palette.accent : Palette.ink.opacity(0.07),
                                            in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .id("find.scope.\(candidate.rawValue.lowercased())")
                        .accessibilityIdentifier("find.scope.\(candidate.rawValue.lowercased())")
                        .accessibilityValue(selected ? "selected" : "not selected")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    let creativeCommonsSelected = creativeCommonsActive
                    Button {
                        selectedCollection = nil
                        creativeCommonsActive = true
                    } label: {
                        Text("Creative Commons")
                            .font(Typography.caption)
                            .foregroundStyle(creativeCommonsSelected ? Palette.accentOnFill : Palette.inkSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(creativeCommonsSelected ? Palette.accent : Palette.ink.opacity(0.07),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .id("find.scope.creativecommons")
                    .accessibilityIdentifier("find.scope.creativecommons")
                    .accessibilityValue(creativeCommonsSelected ? "selected" : "not selected")
                    .accessibilityAddTraits(creativeCommonsSelected ? .isSelected : [])
                    ForEach(CuratedCollection.all) { collection in
                        let selected = selectedCollection?.id == collection.id
                        Button {
                            creativeCommonsActive = false
                            selectedCollection = collection
                        } label: {
                            Text(collection.pillTitle)
                                .font(Typography.caption)
                                .foregroundStyle(selected ? Palette.accentOnFill : Palette.inkSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selected ? Palette.accent : Palette.ink.opacity(0.07),
                                            in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .id("find.scope.collection.\(collection.id)")
                        .accessibilityIdentifier("find.scope.collection.\(collection.id)")
                        .accessibilityValue(selected ? "selected" : "not selected")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            // The scope + collection chips are wider than a compact iPhone;
            // keep the selected chip fully visible instead of clipping it.
            .onChange(of: creativeCommonsActive) { _, active in
                guard active else { return }
                proxy.scrollTo("find.scope.creativecommons", anchor: .trailing)
            }
            .onChange(of: selectedCollection?.id) { _, id in
                guard let id else { return }
                proxy.scrollTo("find.scope.collection.\(id)", anchor: .trailing)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
        .accessibilityIdentifier("find.scope")
    }
}
