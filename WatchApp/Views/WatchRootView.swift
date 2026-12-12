import Foundation
import SwiftUI
import WatchKit
import TonearmWatchCore
import TonearmWatchProtocol

/// Home shows local Now Playing followed by Search, Playlists and Songs.
/// One layout in both scopes — with the phone away the same doors show what's on the watch. The
/// connection/sync state is a quiet, single-line status chip at the end of the list — never a
/// full-width banner above Now Playing. Reachability transitions are announced once as an
/// ephemeral toast (never a persistent "iPhone connected" row), so the home face stays about music.
struct WatchRootView: View {
    @ObservedObject private var model = WatchAppAssembly.shared.model
    @ObservedObject private var player = WatchPlayer.shared
    @ObservedObject private var syncStatus = WatchAppAssembly.shared.syncStatus
    @ObservedObject private var chrome = WatchAppAssembly.shared.chrome
    @State private var connectionToast: String?
    @State private var toastHideTask: Task<Void, Never>?

    var body: some View {
        List {
            // Its own view with its own observers so churny playback updates invalidate only the
            // hero, not the whole list (see memory: carousel List + observers).
            WatchHomeHero()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

            if model.tracks.isEmpty && model.playlists.isEmpty {
                firstRunCard
                    .listRowBackground(Color.clear)
            }

            ForEach(homeDoors) { item in
                door(item.nav, title: item.title, detail: item.detail,
                     systemImage: item.systemImage, identifier: item.identifier)
            }

            Button {
                player.navigationPath.append(WatchNav.syncStatus)
            } label: {
                statusChip
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("watch.syncStatus")

            Button {
                player.navigationPath.append(WatchNav.about)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(WatchTypography.caption)
                        .foregroundStyle(WatchPalette.accent)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text("About")
                }
                .font(WatchTypography.footnote)
                .padding(.vertical, 1)
            }
            .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
            .accessibilityIdentifier("watch.about")
        }
        .listStyle(.plain)
        .navigationTitle("Platterhead")
        .accessibilityIdentifier("watch.root")
        .overlay(alignment: .top) { connectionToastView }
        .onChange(of: chrome.disconnectPulse) { _, _ in
            showConnectionToast(String(localized: "iPhone disconnected"))
        }
        .onChange(of: chrome.reconnectPulse) { _, _ in
            showConnectionToast(String(localized: "iPhone connected"))
        }
        .task { await model.refresh() }
        .onDisappear { toastHideTask?.cancel() }
    }

    /// Ephemeral reachability announcement. The home list itself stays quiet: this is the only
    /// place a connection transition is surfaced, and it disappears on its own.
    @ViewBuilder
    private var connectionToastView: some View {
        if let connectionToast {
            HStack(spacing: 6) {
                Image(systemName: "iphone")
                    .accessibilityHidden(true)
                Text(connectionToast)
            }
            .font(WatchTypography.captionStrong)
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
            .padding(.top, 4)
            .transition(.move(edge: .top).combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityIdentifier("watch.connection.toast")
        }
    }

    private func showConnectionToast(_ text: String) {
        toastHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { connectionToast = text }
        toastHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { connectionToast = nil }
        }
    }

    private var homeDoors: [HomeDoor] {
        [
            HomeDoor(nav: .search, title: "Search", detail: nil,
                     systemImage: "magnifyingglass", identifier: "watch.search"),
            HomeDoor(nav: .playlists, title: "Playlists",
                     detail: String(localized: "\(model.playlists.count) on this watch"),
                     systemImage: "music.note.list", identifier: "watch.playlists"),
            HomeDoor(nav: .songs, title: "Songs", detail: onWatchDetail,
                     systemImage: "music.note", identifier: "watch.downloads")
        ]
    }

    /// The quiet, end-of-list sync indicator. Connection transitions are surfaced by the ephemeral
    /// toast above; when the phone is simply connected and idle this row just opens Sync Status, so
    /// it never repeats "iPhone connected" on Home.
    private var statusChip: some View {
        let status = WatchHomeStatusPolicy.status(
            banner: chrome.banner, isSyncing: syncStatus.isSyncing, syncResult: syncStatus.syncResult)
        let tone: WatchStatusChip.Tone
        switch status.tone {
        case .good: tone = .good
        case .warning: tone = .warning
        case .failure: tone = .failure
        }
        let title = status.title == String(localized: "iPhone connected")
            ? String(localized: "Sync Status") : status.title
        return WatchStatusChip(title: title, tone: tone)
    }

    private func door(_ nav: WatchNav, title: LocalizedStringKey, detail: String?,
                      systemImage: String, identifier: String) -> some View {
        Button {
            player.navigationPath.append(nav)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(WatchTypography.caption)
                    .foregroundStyle(WatchPalette.accent)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(WatchTypography.footnote)
                    if let detail {
                        Text(detail).font(WatchTypography.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 1)
        }
        .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
        .listRowBackground(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.surface))
        .accessibilityIdentifier(identifier)
    }

    private struct HomeDoor: Identifiable {
        let nav: WatchNav
        let title: LocalizedStringKey
        let detail: String?
        let systemImage: String
        let identifier: String

        var id: String { identifier }
    }

    private var onWatchDetail: String {
        let count = model.tracks.filter(\.isReady).count
        let bytes = model.storage?.readyBytes ?? 0
        if count == 0 { return String(localized: "Nothing downloaded") }
        let songs = String(localized: "\(count) songs")
        return bytes > 0 ? "\(songs) · \(WatchTimeFmt.megabytes(bytes))" : songs
    }


    /// H4 — empty states always end in an action.
    private var firstRunCard: some View {
        VStack(spacing: 6) {
            Image(systemName: "applewatch").font(WatchTypography.title).foregroundStyle(WatchPalette.accent)
            Text("Nothing on this watch yet").font(WatchTypography.headline).multilineTextAlignment(.center)
            Text("Send music from My Music on your iPhone. Manage it in On My Watch.")
                .font(WatchTypography.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.surface))
        .accessibilityIdentifier("watch.home.empty")
    }
}

/// H1 hero — the local watch player in miniature. The phone player is never a watch playback target.
struct WatchHomeHero: View {
    @ObservedObject private var player = WatchPlayer.shared

    var body: some View {
        if let hero = current {
            HStack(alignment: .top, spacing: 6) {
                Button {
                    player.navigateToNowPlaying()
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(hero.title)
                                .font(WatchTypography.bodyStrong)
                                .lineLimit(1)
                            if !hero.subtitle.isEmpty {
                                Text(hero.subtitle).font(WatchTypography.caption)
                                    .foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        WatchProgressHairline(elapsed: hero.elapsed, duration: hero.duration, showsTimes: false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.nowPlaying")
                .accessibilityLabel(Text("Now Playing, \(hero.title), on Apple Watch"))
                .accessibilityValue(hero.isPlaying ? "playing" : "paused")
                .accessibilityHint(Text("Opens Now Playing"))

                Button {
                    WKInterfaceDevice.current().play(.click)
                    hero.toggle()
                } label: {
                    Image(systemName: hero.isPlaying ? "pause.fill" : "play.fill")
                        .font(WatchTypography.captionStrong)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.22)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel((hero.isPlaying ? Text("Pause") : Text("Play")))
                .accessibilityIdentifier("watch.home.heroPlayPause")
                .handGestureShortcut(.primaryAction)
            }
            .padding(10)
            .background(
                LinearGradient(colors: [hero.tint.opacity(0.9), hero.tint.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private struct Hero {
        var title: String
        var subtitle: String
        var isPlaying: Bool
        var elapsed: Double
        var duration: Double
        var tint: Color
        var toggle: () -> Void
    }

    private var current: Hero? {
        guard let track = player.currentTrack else { return nil }
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = artist.caseInsensitiveCompare(track.title) == .orderedSame ? "" : artist
        return Hero(title: track.title, subtitle: subtitle, isPlaying: player.isPlaying,
                    elapsed: player.elapsed, duration: player.duration,
                    tint: player.artworkTint ?? WatchPalette.accent,
                    toggle: { player.togglePlayPause() })
    }
}

enum WatchNav: Hashable {
    case search
    case searchThisWatch
    case downloads
    case playlists
    case albums
    case songs
    case artists
    case genres
    case artist(String)
    case genre(String)
    case storage
    case playlist(String)
    case album(String)
    case recovery
    case about
    case syncStatus
}

struct WatchAboutView: View {
    @State private var confirmReset = false
    @AppStorage(WatchStoreBootstrap.resetPendingKey) private var resetPending = false
    private var installedBuild: String {
        WatchBuildInfo.label(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
    }

    var body: some View {
        List {
            Section {
                Label("Platterhead", systemImage: "music.note")
                Text(installedBuild)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("watch.about.build")
            }
            Section {
                Button("Reset to Default", role: .destructive) { confirmReset = true }
                    .disabled(resetPending)
                    .accessibilityIdentifier("watch.about.reset")
                if resetPending {
                    Text("Reset scheduled. Close Platterhead from the watch app switcher, then reopen it.")
                        .font(WatchTypography.caption)
                }
            }
        }
        .navigationTitle("About")
        .listStyle(.plain)
        .confirmationDialog("Reset Platterhead on this watch?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Watch", role: .destructive) { resetPending = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("On the next launch, all Platterhead watch audio, artwork, playlists, catalog, playback position, sync history, and preferences will be deleted. iPhone music is kept. Close and reopen the watch app, then use the iPhone to sync and explicitly download tracks again.")
        }
    }
}

struct WatchSyncStatusView: View {
    @ObservedObject private var model = WatchAppAssembly.shared.model
    @ObservedObject private var chrome = WatchAppAssembly.shared.chrome
    @ObservedObject private var state = WatchAppAssembly.shared.syncStatus

    var body: some View {
        List {
            Section("Phone Sync") {
                NavigationLink {
                    WatchDiagnosticsView()
                } label: {
                    Label("Diagnostics & Refresh", systemImage: "waveform.path.ecg")
                }
                .accessibilityIdentifier("watch.sync.diagnostics")
                Button {
                    Task { await WatchAppAssembly.shared.requestSyncStatus() }
                } label: {
                    Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(state.isSyncing || !state.phoneReachable)
                .accessibilityIdentifier("watch.sync.refresh")
                if !state.phoneReachable {
                    Text("Sync Now available when connected to iPhone.").font(WatchTypography.caption)
                }
                if state.isSyncing { ProgressView("Syncing with iPhone…") }
                if let result = state.syncResult {
                    Text(result.displayMessage).font(WatchTypography.caption)
                        .accessibilityIdentifier("watch.sync.result")
                }
            }
            Section("Connection") {
                Text(state.phoneReachable ? "iPhone connected" : "iPhone not connected")
                    .font(WatchTypography.caption).accessibilityIdentifier("watch.sync.connection")
                Text("This is Platterhead's live messaging status, not the watch's Bluetooth connection. Background metadata and audio use separate Apple queues.")
                    .font(WatchTypography.caption).foregroundStyle(.secondary)
            }
            Section("Sync History") {
                history("Last catalog update", date: state.lastCatalogSyncAt)
                history("Last iPhone status", date: state.lastPhoneStatusAt)
                history("Last audio installed", date: state.lastAudioInstalledAt)
                if let report = state.downloads?.lastWatchReportAt {
                    history("Last watch report", date: report)
                }
                if let requested = state.lastRequestedAt { history("Sync requested", date: requested) }
            }
            Section("Audio File Transfers") {
                if state.isDownloadStatusStale(at: Date()) {
                    Text("iPhone progress report is out of date. Percentages below are last reported, not live progress.")
                        .font(WatchTypography.caption).foregroundStyle(.orange)
                }
                count("Installed on this watch", value: model.tracks.filter(\.isReady).count)
                    .accessibilityIdentifier("watch.sync.installedCount")
                if let downloads = state.downloads {
                    let waiting = downloads.activities.filter {
                        [.queued, .waitingForDelivery, .awaitingInstallation, .awaitingChunkConfirmation].contains($0.stage)
                    }.count
                    count("Waiting", value: downloads.activities.isEmpty ? downloads.queuedCount : waiting)
                    count("Preparing", value: downloads.activities.filter { $0.stage == .preparing }.count)
                    count("Actively downloading", value: downloads.activeCount)
                    count("Waiting for Wi-Fi", value: downloads.waitingForWiFiCount)
                    count("Failed", value: downloads.failedCount)
                } else {
                    Text("No download report received from iPhone yet.")
                        .font(WatchTypography.caption).foregroundStyle(.secondary)
                }
            }
            if let downloads = state.downloads, !downloads.activities.isEmpty {
                Section("Track Activity") {
                    ForEach(downloads.activities) { activity in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(activity.title.isEmpty ? (model.track(id: activity.id)?.title ?? "Track") : activity.title)
                                .font(WatchTypography.caption).lineLimit(2)
                            Text(stageText(activity.stage)).font(WatchTypography.caption).foregroundStyle(.secondary)
                            if activity.stage == .awaitingInstallation {
                                Text("iPhone no longer lists an active transfer. Installation on this watch is unconfirmed.")
                                    .font(WatchTypography.caption).foregroundStyle(.secondary)
                            }
                            if let fraction = activity.fractionComplete, let count = activity.receivedChunkCount, let total = activity.totalChunkCount {
                                ProgressView(value: fraction)
                                Text("\(Int(fraction * 100))% saved · \(count)/\(total) chunks").font(WatchTypography.caption)
                                Text("Resumes from saved chunks").font(WatchTypography.caption).foregroundStyle(.secondary)
                            } else if activity.stage == .transferring, let fraction = activity.fractionComplete {
                                if state.isDownloadStatusStale(at: Date()) {
                                    Text("Last reported: \(Int(fraction * 100))% transferred").font(WatchTypography.caption)
                                } else {
                                    ProgressView(value: fraction)
                                    Text("\(Int(fraction * 100))% transferred").font(WatchTypography.caption)
                                }
                            }
                            if let message = activity.message {
                                Text(message).font(WatchTypography.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
            Section {
                if let requested = state.lastRequestedAt {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sync requested").font(WatchTypography.caption)
                        Text(requested.formatted(date: .omitted, time: .shortened))
                            .font(WatchTypography.caption).foregroundStyle(.secondary)
                        Text("Metadata checks do not restart audio transfers. Downloads are confirmed only after installation.")
                            .font(WatchTypography.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("watch.sync.requested")
                }
                Text("Start, retry, or remove downloads in My Music → On My Watch on your iPhone.")
                    .font(WatchTypography.caption).foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain).navigationTitle("Sync Status")
        .accessibilityIdentifier("watch.sync.screen")
        .task {
            while !Task.isCancelled {
                await WatchAppAssembly.shared.refreshSyncReachability()
                await model.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func history(_ title: LocalizedStringKey, date: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(WatchTypography.caption).foregroundStyle(.secondary)
            if let date { Text(date.formatted(date: .abbreviated, time: .shortened)).font(WatchTypography.caption) }
            else { Text("Not yet").font(WatchTypography.caption) }
        }
    }

    private func count(_ title: LocalizedStringKey, value: Int) -> some View {
        HStack { Text(title).font(WatchTypography.caption); Spacer(); Text("\(value)").font(WatchTypography.caption) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text("\(value)"))
    }

    private func stageText(_ stage: WatchDownloadActivity.Stage) -> LocalizedStringKey {
        switch stage {
        case .queued: "Transfer queued"
        case .preparing: "Preparing 128 kbps AAC"
        case .waitingForDelivery: "Queued in Apple transfer service"
        case .transferring: "Downloading to this watch"
        case .awaitingInstallation: "Transfer submitted — syncing device status"
        case .awaitingChunkConfirmation: "Waiting for chunk confirmation"
        case .waitingForWiFi: "Waiting for Wi-Fi"
        case .failed: "Download failed"
        case .paused: "Paused"
        case .stalled: "Transfer stalled"
        }
    }
}
