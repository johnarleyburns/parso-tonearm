import SwiftUI
import TonearmCore
import UniformTypeIdentifiers

/// Read-only on-device diagnostics for the local library database. Added after
/// a report that My Music looked empty after an update: the counts distinguish
/// "rows were deleted" from "the UI failed to load rows", and the export lets a
/// tester send the actual SQLite file without a Mac.
struct LibraryDiagnosticsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var counts: LibraryDatabaseCounts?
    @State private var latestBackup: URL?
    @State private var exportURL: URL?
    @State private var errorText: String?
    @State private var isPreparingExport = false
    @State private var showRecoveryImporter = false
    @State private var recoveryReport: RecoveredPlayHistoryReport?
    @State private var recoveryError: String?

    var body: some View {
        List {
            Section("Library") {
                if let counts {
                    row("Libraries", counts.libraries)
                    row("Tracks", counts.tracks)
                    row("Albums", counts.albums)
                    row("Artists", counts.artists)
                    row("Plays", counts.plays)
                    row("Favorites", counts.favorites)
                    row("Playlists", counts.playlists)
                } else if let errorText {
                    Text(errorText)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.danger)
                } else {
                    ProgressView()
                }
            }

            if let loadError = appState.libraryLoadError {
                Section("Load error") {
                    Text(loadError)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.danger)
                    Button("Retry") {
                        Task { await appState.reload(); await refresh() }
                    }
                }
            }

            Section {
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Export Library Database", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        Task { await prepareExport() }
                    } label: {
                        HStack {
                            Label("Export Library Database", systemImage: "square.and.arrow.up")
                            if isPreparingExport {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isPreparingExport)
                }
                if let latestBackup {
                    ShareLink(item: latestBackup) {
                        Text("Share Latest Backup")
                    }
                }
                Text("Includes your library metadata only; credentials stay in Keychain.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }

            Section("Recovery") {
                Button {
                    showRecoveryImporter = true
                } label: {
                    Label("Import Recovered Play History", systemImage: "clock.arrow.circlepath")
                }
                if let recoveryReport {
                    row("Plays added", recoveryReport.inserted)
                    row("Already present", recoveryReport.alreadyPresent)
                    row("Missing tracks", recoveryReport.missingTracks)
                    if recoveryReport.invalidRows > 0 {
                        row("Invalid rows", recoveryReport.invalidRows)
                    }
                }
                if let recoveryError {
                    Text(recoveryError)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.danger)
                }
            }

            if errorText != nil {
                Section {
                    Button("Retry") {
                        Task { await refresh() }
                    }
                }
            }
        }
        .navigationTitle("Library Diagnostics")
        .compactNavigationTitle()
        .backChevronToolbar()
        .task { await refresh() }
        .fileImporter(
            isPresented: $showRecoveryImporter,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                Task { await importRecovery(from: url) }
            case .failure:
                recoveryError = String(localized: "Couldn't read that recovery file.")
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(value)")
                .foregroundStyle(Palette.inkTertiary)
                .monospacedDigit()
        }
        .font(Typography.callout)
    }

    private func refresh() async {
        do {
            counts = try await appState.store.databaseCounts()
            latestBackup = await appState.store.latestBackupURL()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func importRecovery(from url: URL) async {
        do {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let rows = try JSONDecoder().decode([RecoveredPlayHistoryRow].self, from: data)
            recoveryReport = try await appState.store.importRecoveredPlayHistory(rows)
            recoveryError = nil
            await appState.reload()
            await refresh()
        } catch {
            recoveryError = String(localized: "Couldn't read that recovery file.")
        }
    }

    private func prepareExport() async {
        isPreparingExport = true
        defer { isPreparingExport = false }
        guard let databaseURL = await appState.store.databaseFileURL(),
              FileManager.default.fileExists(atPath: databaseURL.path) else {
            errorText = String(localized: "No database file")
            return
        }
        do {
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("Platterhead-Library-\(Int(Date().timeIntervalSince1970)).sqlite")
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: databaseURL, to: destination)
            exportURL = destination
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
