import SwiftUI
import TonearmCore

/// "Add This Folder to My Music" — recursively collects every audio track under the folder
/// currently being browsed (and its subfolders) and imports them directly into the library, not
/// a playlist (contrast `AddRemoteTracksSheet`, which is current-folder-only and playlist-
/// targeted). Scoping to a folder is the whole point: a personal Drive can have audio scattered
/// in folders that aren't music at all (school projects, presentations) — this lets the real
/// music folder be imported in one action without either hand-tapping every track or risking
/// pulling in everything else in the account.
struct AddFolderToLibrarySheet: View {
    let source: Source
    let path: String
    let scopeTitle: String
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .scanning
    @State private var foldersVisited = 0
    @State private var tracksFound = 0
    @State private var collectedNodes: [RemoteNode] = []
    @State private var cancelled = false
    @State private var resultText: String?

    @State private var tagsRead = 0
    @State private var tagsTotal = 0
    @State private var tagTask: Task<CloudTagImport.Result, Never>?

    private enum Phase: Equatable { case scanning, confirming, importing, readingTags, done }

    var body: some View {
        VStack(spacing: Metrics.cornerMedium) {
            SheetHeader(title: Text("Add Folder to My Music"), subtitle: Text(scopeTitle))

            switch phase {
            case .scanning:
                ProgressView(scanningLabel)
                    .accessibilityIdentifier("addFolder.scanning")
            case .confirming:
                Text(tracksFound == 0
                     ? String(localized: "No tracks found in this folder.")
                     : String(localized: "Add ^[\(tracksFound) track](inflect: true) to My Music?"))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("addFolder.confirmText")
            case .importing:
                ProgressView(String(localized: "Adding \(tracksFound) tracks to My Music…"))
                    .accessibilityIdentifier("addFolder.importing")
            case .readingTags:
                VStack(spacing: 8) {
                    ProgressView(value: Double(tagsRead), total: Double(max(1, tagsTotal))) {
                        Text("Reading artists and albums… \(tagsRead) of \(tagsTotal)")
                    }
                    Text("The songs are already in My Music. You can stop and add this folder again later to finish.")
                        .font(Typography.caption).foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityIdentifier("addFolder.readingTags")
            case .done:
                if let resultText {
                    Text(resultText).font(Typography.caption).foregroundStyle(Palette.inkSecondary)
                        .accessibilityIdentifier("addFolder.result")
                }
            }

            Spacer()
            HStack {
                if phase == .readingTags {
                    Button("Stop") { tagTask?.cancel() }
                        .buttonStyle(.secondaryActionCompact)
                        .accessibilityIdentifier("addFolder.stopTags")
                } else {
                    Button(phase == .scanning ? "Cancel" : "Close") {
                        if phase == .scanning { cancelled = true } else { dismiss() }
                    }
                    .buttonStyle(.secondaryActionCompact)
                    .accessibilityIdentifier("addFolder.cancel")
                }
                Spacer()
                if phase == .confirming, tracksFound > 0 {
                    Button("Add") { Task { await addAll() } }
                        .buttonStyle(.primaryActionCompact)
                        .accessibilityIdentifier("addFolder.confirm")
                }
            }
        }
        .padding(20).foregroundStyle(Palette.ink)
        .presentationDetents([.medium]).presentationBackground(.ultraThinMaterial)
        .task { await scan() }
        // Never keep reading where nobody can see or stop it.
        .onDisappear { tagTask?.cancel() }
    }

    private var scanningLabel: String {
        String(localized: "Scanning… ^[\(tracksFound) track](inflect: true) found in ^[\(foldersVisited) folder](inflect: true)")
    }

    private func scan() async {
        guard let provider = try? RemoteLibraryProviderFactory.provider(for: source) else {
            resultText = String(localized: "Couldn't reach \(source.title).")
            phase = .done
            return
        }
        let nodes = await RemoteScopePlayback.allAudioNodes(in: provider, path: path) { folders, tracks in
            foldersVisited = folders
            tracksFound = tracks
        }
        guard !cancelled, !Task.isCancelled else {
            dismiss()
            return
        }
        collectedNodes = nodes
        phase = .confirming
    }

    private func addAll() async {
        phase = .importing
        guard let provider = try? RemoteLibraryProviderFactory.provider(for: source) else {
            resultText = String(localized: "Couldn't reach \(source.title).")
            phase = .done
            return
        }
        let result = await RemotePlaylistIngest.persist(
            nodes: collectedNodes, resolve: { try await provider.resolve(node: $0) },
            source: source, store: appState.store)
        await appState.reload()
        resultText = result.skipped > 0
            ? String(localized: "\(result.trackIDs.count) added · \(result.skipped) unavailable")
            : String(localized: "\(result.trackIDs.count) added to My Music")
        await readTags(result.trackIDs, provider: provider)
        phase = .done
    }

    /// The songs are playable already; this only fills in who they are by.
    private func readTags(_ trackIDs: [Int64], provider: any RemoteLibraryProvider) async {
        guard CloudTagImport.covers(source.kind), !trackIDs.isEmpty else { return }
        phase = .readingTags
        let source = source, store = appState.store
        let task = Task {
            await CloudTagImport.fillMissingTags(
                trackIDs: trackIDs, source: source, store: store,
                resolve: { try await provider.resolve(node: $0) },
                progress: { done, total in await showTagProgress(done, total) })
        }
        tagTask = task
        let tags = await task.value
        tagTask = nil
        if tags.updated > 0 { await appState.reload() }
        if tags.failed > 0 {
            resultText = [resultText, String(localized: "\(tags.failed) files couldn’t be read for artist and album. Add the folder again to retry.")]
                .compactMap { $0 }.joined(separator: "\n")
        }
    }

    private func showTagProgress(_ done: Int, _ total: Int) {
        tagsRead = done
        tagsTotal = total
    }
}
