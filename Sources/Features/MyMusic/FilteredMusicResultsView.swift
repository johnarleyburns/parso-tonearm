import SwiftUI
import TonearmCore
import TonearmDiscovery

enum FilteredMusicTap: Equatable {
    /// Legacy immediate playback. No surface opts in any more: the shared
    /// detail sheet is the single tap contract everywhere.
    case play
    /// Opens the shared Play Now / Play Next detail sheet instead.
    case details
}

/// BPM/key/energy results. This mode always renders flat songs: grouping a
/// metadata filter into artists/albums would scatter matches across unrelated
/// groups.
struct FilteredMusicResultsView: View {
    let filter: MyMusicFilter
    let query: String
    var identifier = "filteredMusic"
    var tap: FilteredMusicTap = .details

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayer
    @State private var rows: [TrackRow] = []
    @State private var isFiltering = true
    @State private var detail: TrackDetail?

    private var token: String {
        [
            String(filter.bpmMin ?? -1),
            String(filter.bpmMax ?? -1),
            filter.key ?? "",
            String(filter.mixBPM ?? -1),
            String(filter.mixBPMRange?.lowerBound ?? -1),
            String(filter.mixBPMRange?.upperBound ?? -1),
            filter.mixKey ?? "",
            String(filter.energyRange?.lowerBound ?? -1),
            String(filter.energyRange?.upperBound ?? -1),
            String(appState.libraryRevision),
            String(appState.musicalInfoRevision),
        ].joined(separator: "|")
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PageHeaderSlot()
                if isFiltering {
                    ProgressView()
                        .tint(Palette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                } else if rows.isEmpty {
                    ContentUnavailableView(
                        "No matching tracks",
                        systemImage: "metronome",
                        description: Text("Try a different BPM range, key, or energy level."))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                        .accessibilityIdentifier("\(identifier).noResults")
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        Button {
                            switch tap {
                            case .details:
                                detail = TrackDetail(row: row)
                            case .play:
                                Task { await play(startAt: index) }
                            }
                        } label: {
                            TrackRowView(row: row, showArtwork: true,
                                         showsDetailChevron: tap == .details)
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .accessibilityIdentifier(identifier)
        .trackDetailSheet(for: $detail)
        .task(id: token) {
            await applyFilter()
        }
        .task(id: appState.searchText) {
            // The mode starts with no query, but keep an edited text query in
            // sync if the user returns to Name and back.
            await applyFilter()
        }
    }

    private func applyFilter() async {
        let rows = appState.allTracks
        let info = appState.musicalInfo
        let selected = filter
        isFiltering = true
        let result = await Task.detached(priority: .userInitiated) {
            AmbientLibraryPolicy.visibleRows(rows).filter {
                selected.matches(info[$0.id] ?? DJLoadTrackInfo())
            }
        }.value
        guard !Task.isCancelled else { return }
        self.rows = result
        isFiltering = false
    }

    private func play(startAt index: Int) async {
        guard rows.indices.contains(index) else { return }
        let fresh = await appState.freshenedQueueStart(rows, startAt: index)
        player.play(tracks: fresh, startAt: index, source: .library)
    }
}
