import SwiftUI
import TonearmCore

/// TF6: minimal create sheet — a name field plus an optional multi-select from a
/// single long list of every track in the library.
struct CreatePlaylistSheet: View {
    var isEmbedded = false
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selected: Set<Int64> = []
    @State private var filter = ""

    private var filteredTracks: [TrackRow] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return appState.allTracks }
        return appState.allTracks.filter {
            $0.track.title.lowercased().contains(q)
                || ($0.album?.title.lowercased().contains(q) ?? false)
                || ($0.album?.artist?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text("New Playlist"))

            TextField("", text: $name, prompt: Text("Playlist name").foregroundStyle(Palette.inkTertiary))
                .font(Typography.body)
                .platformAutocapitalization(.words)
                .padding(.horizontal, Metrics.cornerMedium)
                .frame(minHeight: Metrics.fieldHeight)
                .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: Metrics.cornerMedium))
                .overlay(RoundedRectangle(cornerRadius: Metrics.cornerMedium).strokeBorder(Palette.ink.opacity(0.12)))
                .padding(.top, Metrics.spacingL)

            HStack {
                Text(selected.isEmpty ? "Add tracks (optional)" : "\(selected.count) selected")
                    .font(Typography.callout).foregroundStyle(Palette.inkSecondary)
                Spacer()
            }
            .padding(.top, 16).padding(.bottom, 8)

            SearchField(text: $filter, placeholder: "Filter Music…")
                .padding(.bottom, 10)

            List {
                ForEach(filteredTracks) { row in
                    Button { toggle(row.id) } label: {
                        HStack(spacing: Metrics.spacingS) {
                            Image(systemName: selected.contains(row.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(row.id) ? Palette.accent : Palette.inkTertiary)
                                .frame(minWidth: Metrics.minimumHitTarget, minHeight: Metrics.minimumHitTarget)
                            MediaRowText(title: row.track.title,
                                         subtitle: row.album?.artist ?? row.album?.title ?? "")
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Palette.hairline)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            Button {
                Task {
                    await appState.createPlaylist(title: name, trackIds: orderedSelection(), switchesTab: !isEmbedded)
                    dismiss()
                }
            } label: {
                Text("Create Playlist")
            }
            .buttonStyle(.primaryAction)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.top, Metrics.spacingS)
        }
        .padding(.horizontal, 20).padding(.bottom, 20)
        .foregroundStyle(Palette.ink)
        .presentationDetents([.large])
        .presentationBackground(.ultraThinMaterial)
    }

    private func toggle(_ id: Int64) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func orderedSelection() -> [Int64] {
        appState.allTracks.map { $0.id }.filter { selected.contains($0) }
    }
}
