import SwiftUI
import TonearmCore

/// "Library Settings" for remote sources — a separate sheet reached from the "…" menu in
/// `SourceDetailView`'s `navRow`, not inline content in the folder/track scroll view. Real
/// report: shown at the bottom of a long remote folder listing, it read as confusing extra
/// clutter the user had to scroll past rather than a distinct settings surface. Split out of
/// `SourceDetailView.swift`; `librarySettingsSheet` is used from `SourceDetailView.swift`'s
/// `body`/`navRow`, so it stays `internal` (not `private`) — `makeOfflineRow`/`managementRow`
/// are used only within this file and stay `private`.
extension SourceDetailView {
    var reconnectConnector: RemoteConnector? {
        switch source.kind {
        case .subsonic, .webDAV, .jellyfin, .emby, .plex, .smb,
             .dropbox, .googleDrive, .oneDrive, .pCloud, .box, .yandexDisk:
            return RemoteConnectorCatalog.connector(for: source.kind)
        default: return nil
        }
    }

    var librarySettingsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    managementRow(label: "Provider", value: remoteProviderName)
                    Divider().overlay(Palette.hairline)

                    if let url = source.originalURL, source.kind != .googleDrive {
                        managementRow(label: "URL", value: url)
                        Divider().overlay(Palette.hairline)
                    }

                    if let account = appState.remoteAccountLabel(for: source) {
                        managementRow(label: "Account", value: account)
                        Divider().overlay(Palette.hairline)
                    }

                    if let status = appState.remoteCredentialStatus(for: source) {
                        managementRow(label: "Credentials", value: status)
                        Divider().overlay(Palette.hairline)
                    }

                    Button {
                        Task { await loadStats() }
                    } label: {
                        Group {
                            if isLoadingStats {
                                HStack {
                                    Text("Stats")
                                        .font(Typography.caption)
                                        .foregroundStyle(Palette.inkTertiary)
                                    Spacer()
                                    ProgressView().tint(Palette.accent).scaleEffect(0.7)
                                }
                            } else if let _ = statsError {
                                managementRow(label: "Stats", value: "Tap to retry", chevron: false)
                            } else if let s = stats {
                                managementRow(label: "Stats", value: s.formattedSummary, chevron: false)
                            } else {
                                managementRow(label: "Stats", value: "Tap to load", chevron: false)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline)

                    makeOfflineRow
                    Divider().overlay(Palette.hairline)

                    Button {
                        renameText = source.title
                        showRename = true
                    } label: {
                        managementRow(label: "Display Name", value: source.title, chevron: true)
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline)

                    if reconnectConnector != nil {
                        Button { showCredentialEdit = true } label: {
                            managementRow(label: "Reconnect Library", value: "Sign in or renew folder access", chevron: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .glassSurface(cornerRadius: Metrics.cornerMedium)
                .padding(16)
            }
            .background(Palette.sourcesBackground.ignoresSafeArea())
            .foregroundStyle(Palette.ink)
            .navigationTitle("Library Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showLibrarySettings = false }
                }
            }
        }
        .alert("Rename Library", isPresented: $showRename) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if !renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Task { await appState.renameSource(source, title: renameText) }
                }
            }
        }
        .sheet(isPresented: $showCredentialEdit) {
            if let connector = reconnectConnector {
                AddServerSheet(fixedConnector: connector, reconnectingSource: source) { updated in
                    source = updated
                    Task { await load(); await loadStats() }
                }
                .sheetDismissChrome()
            }
        }
    }

    @ViewBuilder
    private var makeOfflineRow: some View {
        let isThisSource = source.id == appState.offlineSourceID
        let progress = appState.offlineProgress

        if let progress, isThisSource {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Make Offline")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                    Spacer()
                    if progress.isDone {
                        Text("✓ \(progress.completed) of \(progress.total)")
                            .font(Typography.caption).foregroundStyle(Palette.success)
                    } else if let msg = progress.message {
                        Text(msg)
                            .font(Typography.caption).foregroundStyle(Palette.danger)
                    } else {
                        Text("\(progress.completed) / \(progress.total)")
                            .font(Typography.caption).foregroundStyle(Palette.inkSecondary)
                            .monospacedDigit()
                    }
                }
                if !progress.isDone {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.ink.opacity(0.1))
                            Capsule().fill(Palette.accent)
                                .frame(width: geo.size.width * progress.fraction)
                        }
                    }
                    .frame(height: 5)

                    Button("Cancel") {
                        appState.cancelOffline()
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.danger)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        } else {
            Button {
                Task { await appState.makeOffline(source: source) }
            } label: {
                HStack {
                    Text("Make Offline")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                    Spacer()
                    Text("Download for offline playback")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                    Image(systemName: "arrow.down.circle")
                        .font(Typography.callout)
                        .foregroundStyle(Palette.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    private func managementRow(label: LocalizedStringKey, value: String, chevron: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
            Spacer()
            Text(value)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}
