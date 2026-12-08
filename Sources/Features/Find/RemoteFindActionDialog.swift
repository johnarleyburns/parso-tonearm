import SwiftUI
import TonearmCore

/// The shared Find item action menu. Every remote result (Jamendo, archive.org,
/// or a remote-library search hit) opens this rather than playing on tap.
struct RemoteFindActionDialog: ViewModifier {
    @Binding var item: RemoteFindItem?
    @EnvironmentObject private var appState: AppState
    @State private var playlistRow: TrackRow?
    @State private var busy = false
    var onSaved: ((RemoteFindItem) -> Void)?
    var onNotInterested: ((RemoteFindItem) -> Void)?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                item?.title ?? String(localized: "Track"),
                isPresented: Binding(
                    get: { item != nil },
                    set: { if !$0 { item = nil } }),
                titleVisibility: .visible,
                presenting: item
            ) { selected in
                Button("Save to library") {
                    Task { await save(selected) }
                }
                .disabled(busy)
                .accessibilityIdentifier("find.item.save")

                Button("Add to playlist") {
                    Task { await addToPlaylist(selected) }
                }
                .disabled(busy)
                .accessibilityIdentifier("find.item.playlist")

                Button("Not interested", role: .destructive) {
                    Task {
                        await RemoteFindActions.markNotInterested(selected, appState: appState)
                        onNotInterested?(selected)
                        item = nil
                    }
                }
                .accessibilityIdentifier("find.item.notInterested")

                Button("Cancel", role: .cancel) { item = nil }
            } message: { selected in
                if let subtitle = selected.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                } else {
                    Text("Choose an action for this track.")
                }
            }
            .sheet(item: $playlistRow) { row in
                AddToPlaylistDialog(title: "Add to playlist", subtitle: nil) { target in
                    let playlist: Playlist?
                    switch target {
                    case .existing(let existing): playlist = existing
                    case .create(let name): playlist = await appState.makePlaylist(title: name)
                    }
                    if let playlist { await appState.addToPlaylist(row, playlist: playlist) }
                }
                .sheetDismissChrome()
            }
            .overlay {
                if busy {
                    ProgressView()
                        .tint(Palette.accent)
                        .padding(14)
                        .background(.ultraThinMaterial, in: Circle())
                        .accessibilityLabel(Text("Saving"))
                }
            }
    }

    private func save(_ selected: RemoteFindItem) async {
        busy = true
        defer { busy = false }
        if await RemoteFindActions.save(selected, appState: appState) != nil {
            ToastCenter.shared.success(String(localized: "Saved to library"))
            onSaved?(selected)
            item = nil
        } else {
            ToastCenter.shared.info(String(localized: "Couldn't save this track"))
        }
    }

    private func addToPlaylist(_ selected: RemoteFindItem) async {
        busy = true
        defer { busy = false }
        guard let row = await RemoteFindActions.save(selected, appState: appState) else {
            ToastCenter.shared.info(String(localized: "Couldn't save this track"))
            return
        }
        onSaved?(selected)
        item = nil
        playlistRow = row
    }
}

extension View {
    func remoteFindActionDialog(
        item: Binding<RemoteFindItem?>,
        onSaved: ((RemoteFindItem) -> Void)? = nil,
        onNotInterested: ((RemoteFindItem) -> Void)? = nil
    ) -> some View {
        modifier(RemoteFindActionDialog(
            item: item, onSaved: onSaved, onNotInterested: onNotInterested))
    }
}
