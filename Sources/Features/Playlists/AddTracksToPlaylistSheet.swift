import SwiftUI
import TonearmCore

struct AddTracksToPlaylistSheet: View {
    let playlist: Playlist
    let onFinished: () async -> Void
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var selected: Set<Int64> = []

    private var filteredTracks: [TrackRow] {
        let query = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return appState.allTracks }
        return appState.allTracks.filter {
            $0.track.title.lowercased().contains(query)
                || ($0.album?.title.lowercased().contains(query) ?? false)
                || ($0.album?.artist?.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text("Add to \(playlist.title)"))
            SearchField(text: $filter, placeholder: "Search all your music…")
                .padding(.horizontal, 20).padding(.bottom, Metrics.spacingM)
            List(filteredTracks) { row in
                Button { toggle(row.id) } label: {
                    HStack(spacing: Metrics.spacingS) {
                        Image(systemName: selected.contains(row.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(row.id) ? Palette.accent : Palette.inkTertiary)
                            .frame(minWidth: Metrics.minimumHitTarget, minHeight: Metrics.minimumHitTarget)
                        MediaRowText(title: row.track.title,
                                     subtitle: row.album?.artist ?? row.album?.title ?? "")
                        Spacer()
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("playlist.add.row.\(row.id)")
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            HStack {
                Text("\(selected.count) selected").font(Typography.caption).foregroundStyle(Palette.inkSecondary)
                Spacer()
                Button {
                    Task {
                        for row in appState.allTracks where selected.contains(row.id) {
                            await appState.addToPlaylist(row, playlist: playlist)
                        }
                        await onFinished()
                        dismiss()
                    }
                } label: {
                    Text(selected.isEmpty ? "Add tracks" : "Add \(selected.count) tracks")
                }
                .buttonStyle(.primaryActionCompact)
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("playlist.add.confirm")
            }.padding(20)
        }
        .foregroundStyle(Palette.ink)
        .presentationDetents([.large])
        .presentationBackground(.ultraThinMaterial)
    }

    private func toggle(_ id: Int64) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
}
