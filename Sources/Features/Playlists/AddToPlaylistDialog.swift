import SwiftUI
import TonearmCore

/// HIG-style add-to-playlist sheet: a searchable list of the user's manual
/// playlists, a single "New Playlist" action, and tap-to-add. It deliberately
/// avoids a picker menu and a second confirmation step, and leaves the sheet
/// chrome to the system so iOS 26's Liquid Glass presentation is not replaced
/// by a content-layer material.
struct AddToPlaylistDialog: View {
    enum Target: Equatable { case existing(Playlist), create(String) }
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey?
    let confirm: (Target) async -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var newName = ""
    @State private var showCreate = false
    @State private var busy = false

    private var manualPlaylists: [Playlist] {
        appState.playlists
            .filter { $0.kind == .manual }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var filteredPlaylists: [Playlist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return manualPlaylists }
        return manualPlaylists.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let subtitle {
                    Text(subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                if manualPlaylists.isEmpty {
                    ContentUnavailableView {
                        Label("No Playlists Yet", systemImage: "music.note.list")
                    } description: {
                        Text("Create a playlist to add this track.")
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if filteredPlaylists.isEmpty {
                    ContentUnavailableView {
                        Label("No Playlists Found", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try a different search.")
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    Section {
                        ForEach(filteredPlaylists) { playlist in
                            Button {
                                add(.existing(playlist))
                            } label: {
                                playlistRow(playlist)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(Palette.hairline)
                            .accessibilityIdentifier("addToPlaylist.playlist")
                        }
                    } header: {
                        Text("Playlists")
                    }
                }

                Section {
                    Button {
                        newName = ""
                        showCreate = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                            .font(Typography.calloutStrong)
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("addToPlaylist.new")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .foregroundStyle(Palette.ink)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("Search playlists")
            )
        }
        .disabled(busy)
        .overlay {
            if busy {
                ProgressView()
                    .tint(Palette.accent)
                    .padding(16)
                    .background(Palette.surface, in: Circle())
                    .accessibilityLabel(Text("Adding"))
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .alert("New Playlist", isPresented: $showCreate) {
            TextField("Playlist name", text: $newName)
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                add(.create(name))
            }
            Button("Cancel", role: .cancel) { newName = "" }
        } message: {
            Text("Create a playlist and add the selected track.")
        }
        .accessibilityIdentifier("addToPlaylist")
    }

    private func playlistRow(_ playlist: Playlist) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(Typography.callout)
                .foregroundStyle(Palette.accent)
                .frame(width: 36, height: 36)
                .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Metrics.cornerIcon))
                .accessibilityHidden(true)
            Text(playlist.title)
                .font(Typography.callout)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Image(systemName: "plus.circle")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityLabel(Text(verbatim: playlist.title))
        .accessibilityHint(Text("Adds the track to this playlist"))
    }

    private func add(_ target: Target) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            await confirm(target)
            busy = false
            dismiss()
        }
    }
}
