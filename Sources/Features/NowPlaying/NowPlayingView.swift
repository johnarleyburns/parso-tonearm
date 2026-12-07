import SwiftUI
import UIKit
import TonearmCore

struct NowPlayingView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject private var invalidation = ArtworkInvalidation.shared
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false
    @State private var npArtwork: PlatformImage?
    @State private var showPhotoPicker = false
    @State private var showEQ = false
    @State private var showArtworkDeleteAlert = false
    @State private var showAddToPlaylist = false
    /// AirPlay is the one action a SwiftUI `Menu` cannot host directly (the
    /// system route picker is a `UIView`), so its menu item presents this
    /// small picker sheet.
    @State private var showAirPlayPicker = false
    @State private var phoneDownloadTarget: TrackRow?
    @State private var phoneDownloadIsRemoval = false
    @State private var showPhoneDownloadConfirmation = false
    /// Track key whose watch transfer we toasted the *start* of, so we can toast its completion
    /// when it lands in the watch manifest.
    @State private var pendingWatchToastTrackID: String?
    @State private var submittingWatchDownload = false
    @State private var watchDownloadDisplayID: String?
    @State private var watchDownloadSourceID: Int64?
    @State private var watchConfirmation: WatchTransferConfirmation?
    @State private var watchConfirmationTarget: TrackRow?
    @State private var showWatchConfirmation = false

    var body: some View {
        ZStack {
            npBackground.ignoresSafeArea()
            nowPlayingScroll {
                if horizontalSizeClass == .regular {
                    regularWidthLayout
                } else {
                    compactWidthLayout
                }
            }
            .foregroundStyle(Palette.ink)
        }
        .presentationDragIndicator(.hidden)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            // Owner report: Back belongs where every other dismissable screen
            // puts it — a "<" in the upper-left — not buried in the overflow
            // menu. Hide the system back button so there is exactly one, in
            // the app's shared glass-chevron style.
            ToolbarItem(placement: .topBarLeading) {
                BackChevronButton(identifier: "np.back") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NowPlayingActionsMenu(
                    isAmbient: player.isAmbient,
                    repeatTitle: repeatTitle,
                    repeatIcon: repeatIcon,
                    isShuffleOn: player.shuffle,
                    isFavorite: isFavorite,
                    hasCurrentTrack: player.currentTrack != nil,
                    phoneDownloadTitle: phoneDownloadTitle,
                    phoneDownloadIcon: phoneDownloadIcon,
                    watchTitle: watchTitle,
                    sleepTitle: sleepTitle,
                    sleepIcon: sleepIcon,
                    hasSleepTimer: player.sleepTimerEndsAt != nil || player.sleepAtEndOfTrack,
                    hasArtwork: npArtwork != nil,
                    shareURL: player.currentTrack.flatMap { shareURL(for: $0) },
                    showAddToPlaylist: { showAddToPlaylist = true },
                    showAirPlayPicker: { showAirPlayPicker = true },
                    requestPhoneDownload: requestPhoneDownload,
                    requestWatchTransfer: requestWatchTransfer,
                    showPhotoPicker: { showPhotoPicker = true },
                    showArtworkDeleteAlert: { showArtworkDeleteAlert = true },
                    showEQ: { showEQ = true }
                )
                .equatable()
                .sensoryFeedback(.success, trigger: appState.favoriteIds)
            }
        }
        .onAppear { LocalPlaybackDiagnostics.shared.record(.nowPlayingAppear, loadID: 0) }
        .onDisappear { LocalPlaybackDiagnostics.shared.record(.nowPlayingDisappear, loadID: 0) }
        #if DEBUG
        .onChange(of: player.currentTime) { _, time in
            guard ScreenshotAutomation.nowPlayingRequested,
                  let track = player.currentTrack,
                  track.asset?.kind != .builtIn,
                  !player.isAmbient,
                  time > 0.5 else { return }
            try? Data("ready".utf8).write(
                to: ScreenshotAutomation.nowPlayingReadyMarkerURL, options: .atomic)
        }
        #endif
        .task(id: player.currentTrack?.id) {
            guard let row = player.currentTrack else { return }
            LocalPlaybackDiagnostics.shared.record(.artworkRequest, loadID: 0)
            npArtwork = await ArtworkService.shared.artwork(forTrackRow: row)
        }
        .artworkImagePicker(isPresented: $showPhotoPicker) { data in
            guard let row = player.currentTrack,
                  await appState.assignCustomArtwork(toTrack: row, data: data) else { return }
            npArtwork = await ArtworkService.shared.artwork(forTrackRow: row)
            ArtworkInvalidation.shared.invalidate()
        }
        .sheet(isPresented: $showEQ) { EQView() }
        .sheet(isPresented: $showAirPlayPicker) {
            airPlayPickerSheet.sheetDismissChrome()
        }
        .confirmationDialog(phoneDownloadIsRemoval ? "Remove downloaded audio?" : "Download this track?",
                            isPresented: $showPhoneDownloadConfirmation, titleVisibility: .visible) {
            Button(phoneDownloadIsRemoval ? "Remove Download" : "Download",
                   role: phoneDownloadIsRemoval ? .destructive : nil) {
                guard let row = phoneDownloadTarget else { return }
                let removing = phoneDownloadIsRemoval
                Task {
                    if removing {
                        await appState.removeDownloadFromPhone(rows: [row])
                        ToastCenter.shared.info(String(localized: "Removed download"))
                    } else {
                        ToastCenter.shared.progress(String(localized: "Downloading…"), tag: "dl.phone")
                        let added = await appState.download(rows: [row])
                        ToastCenter.shared.success(added > 0 ? String(localized: "Download saved") : String(localized: "Already saved"), tag: "dl.phone")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(phoneDownloadIsRemoval ? String(localized: "Remove the local download, keeping the track in your library.") : String(localized: "Save this track for offline playback."))
        }
        .onChange(of: invalidation.version) { _, _ in
            Task {
                guard var row = player.currentTrack else { return }
                if row.id < 0, let persisted = await appState.persistRemoteTrack(row) { row = persisted }
                npArtwork = await ArtworkService.shared.artwork(forTrackRow: row)
            }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistDialog(title: "Add to playlist", subtitle: nil) { target in
                guard var row = player.currentTrack else { return }
                let playlist: Playlist?
                switch target {
                case .existing(let existing): playlist = existing
                case .create(let name): playlist = await appState.makePlaylist(title: name)
                }
                if row.id < 0 {
                    guard let persisted = await appState.persistRemoteTrack(row) else { return }
                    row = persisted
                }
                if let playlist { await appState.addToPlaylist(row, playlist: playlist) }
            }
            .sheetDismissChrome()
        }
        .alert("Remove Artwork", isPresented: $showArtworkDeleteAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { deleteArtwork() }
        } message: {
            Text("This will remove the custom artwork for this track.")
        }
        .confirmationDialog(watchConfirmation?.title ?? "Apple Watch", isPresented: $showWatchConfirmation,
                            titleVisibility: .visible) {
            Button(watchConfirmation?.confirmTitle ?? "Confirm") {
                guard let row = watchConfirmationTarget, let action = watchConfirmation else { return }
                if action == .download {
                    submittingWatchDownload = true
                    watchDownloadSourceID = row.id
                }
                Task {
                    switch action {
                    case .download:
                        let id = await appState.downloadToWatch(rows: [row])
                        pendingWatchToastTrackID = id
                        watchDownloadDisplayID = id
                        submittingWatchDownload = false
                    case .remove:
                        await appState.removeFromWatch(rows: [row])
                    }
                }
            }
            Button("No", role: .cancel) {}
        } message: {
            Text(watchConfirmation?.message ?? "")
        }
        .onChange(of: appState.watchInstalledTrackIDs) { _, installed in
            guard let pending = pendingWatchToastTrackID, installed.contains(pending) else { return }
            pendingWatchToastTrackID = nil
            ToastCenter.shared.success("On Apple Watch", icon: "applewatch", tag: "dl.watch")
        }
        .onChange(of: appState.watchFailedCount) { old, new in
            guard new > old, pendingWatchToastTrackID != nil else { return }
            pendingWatchToastTrackID = nil
            ToastCenter.shared.error("Apple Watch download failed", icon: "applewatch.slash", tag: "dl.watch")
        }
    }

    /// iPhone keeps the familiar single-column, swipe-down Now Playing sheet.
    private var compactWidthLayout: some View {
        VStack(spacing: 0) {
            // The grabber belongs to the iPhone's swipe-down screen.
            Capsule().fill(Palette.ink.opacity(0.35))
                .frame(width: 36, height: 5).padding(.top, 8)
            ArtworkView(
                image: npArtwork,
                trackRow: player.currentTrack,
                seed: player.currentTrack?.album?.title ?? "np",
                cornerRadius: 16
            )
            // Match the scrubber exactly: both live inside the same 24 pt
            // horizontal padding, so no extra width cap on the cover.
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: Palette.ink.opacity(0.55), radius: 30, y: 16)
            .padding(.top, 22)
            .overlay {
                if player.isAmbient, let channelId = player.ambientChannelId,
                   let videoURL = BuiltInContentProvider.bundledVideoURL(forChannelId: channelId) {
                    LoopingVideoView(url: videoURL, isPlaying: player.isPlaying)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .modifier(NowPlayingArtworkContextMenu(
                canEdit: !player.isAmbient && player.currentTrack != nil,
                hasArtwork: npArtwork != nil,
                showPhotoPicker: { showPhotoPicker = true },
                showRemoveArtworkAlert: { showArtworkDeleteAlert = true }
            ))
            meta.padding(.top, 22)
            if !player.isAmbient {
                scrubber.padding(.top, 20)
            }
            transport.padding(.top, 16)
            UpNextView()
                .padding(.top, 20)
        }
        .padding(.horizontal, 24)
    }

    /// iPad and other regular-width screens get the Book-style wide player:
    /// a large square cover on the left and metadata, scrubber, transport and
    /// queue on the right, instead of a phone-width column floating in the
    /// middle of the screen.
    private var regularWidthLayout: some View {
        HStack(alignment: .top, spacing: 44) {
            ArtworkView(
                image: npArtwork,
                trackRow: player.currentTrack,
                seed: player.currentTrack?.album?.title ?? "np",
                cornerRadius: 16
            )
            .frame(width: 560, height: 560)
            .shadow(color: Palette.ink.opacity(0.55), radius: 30, y: 16)
            .padding(.top, 22)
            .overlay {
                if player.isAmbient, let channelId = player.ambientChannelId,
                   let videoURL = BuiltInContentProvider.bundledVideoURL(forChannelId: channelId) {
                    LoopingVideoView(url: videoURL, isPlaying: player.isPlaying)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .modifier(NowPlayingArtworkContextMenu(
                canEdit: !player.isAmbient && player.currentTrack != nil,
                hasArtwork: npArtwork != nil,
                showPhotoPicker: { showPhotoPicker = true },
                showRemoveArtworkAlert: { showArtworkDeleteAlert = true }
            ))
            VStack(alignment: .leading, spacing: 0) {
                meta.padding(.top, 8)
                if !player.isAmbient {
                    scrubber.padding(.top, 24)
                }
                transport.padding(.top, 20)
                UpNextView()
                    .padding(.top, 28)
            }
            .frame(maxWidth: 620, alignment: .leading)
        }
        .frame(maxWidth: 1280)
        .padding(.horizontal, 44)
        .padding(.top, 28)
        .frame(maxWidth: .infinity)
    }

    /// The queue renders inline so the header and transport stay reachable however long the queue is.
    @ViewBuilder
    private func nowPlayingScroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView { content() }
    }

    private func deleteArtwork() {
        guard let row = player.currentTrack else { return }
        Task {
            await appState.clearCustomArtwork(trackId: row.id)
            npArtwork = await ArtworkService.shared.artwork(forTrackRow: row)
            ArtworkInvalidation.shared.invalidate()
        }
    }

    private var npBackground: some View {
        LinearGradient(stops: [
            .init(color: Palette.accent.opacity(0.24), location: 0),
            .init(color: Palette.accent.opacity(0.12), location: 0.34),
            .init(color: Palette.surface, location: 0.78),
            .init(color: Palette.background, location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    private var meta: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.track.title ?? String(localized: "Nothing playing"))
                    .font(Typography.headline).lineLimit(1)
                Text(player.currentTrack.flatMap { TrackArtistDisplayPolicy.artistName(for: $0) } ?? "")
                    .font(Typography.callout).foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
        }
    }

    private var scrubber: some View {
        VStack(spacing: 7) {
            GeometryReader { geo in
                let w = geo.size.width
                let playedFrac = player.duration > 0 ? min(1, player.currentTime / player.duration) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.ink.opacity(0.16))
                    Capsule().fill(Palette.ink.opacity(0.30))
                        .frame(width: w * player.cachedFraction)
                    Capsule().fill(Palette.ink.opacity(0.9))
                        .frame(width: w * (isScrubbing ? scrubValue : playedFrac))
                }
                .frame(height: 7)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            isScrubbing = true
                            scrubValue = max(0, min(1, v.location.x / w))
                        }
                        .onEnded { _ in
                            player.seek(to: scrubValue * player.duration)
                            isScrubbing = false
                        }
                )
            }
            .frame(height: 7)

            HStack {
                Text(TimeFmt.mmss(player.currentTime))
                    .accessibilityIdentifier("np.elapsed")
                Spacer()
                Text(qualityChip)
                    .font(Typography.caption).kerning(0.8)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.hairline))
                Spacer()
                Text("-" + TimeFmt.mmss(max(0, player.duration - player.currentTime)))
            }
            .font(Typography.caption)
            .foregroundStyle(Palette.inkSecondary)
            .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(TimeFmt.mmss(player.currentTime)) of \(TimeFmt.mmss(player.duration))")
        .accessibilityAdjustableAction { direction in
            let step: TimeInterval = 15
            let next: TimeInterval
            switch direction {
            case .increment:
                next = min(player.duration, player.currentTime + step)
            case .decrement:
                next = max(0, player.currentTime - step)
            @unknown default:
                return
            }
            player.seek(to: next)
        }
    }

    private var qualityChip: String {
        if player.isAmbient { return String(localized: "WAV · built-in") }
        let codec = player.currentTrack?.track.codec ?? "AUDIO"
        if player.currentTrack?.asset?.kind == .remote {
            return "\(codec) · ● \(player.cachePercent)% CACHED"
        }
        return codec
    }

    private var repeatIcon: String {
        switch player.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    private var transport: some View {
        HStack(spacing: 10) {
            if !player.isAmbient {
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").font(Typography.headline)
                        .frame(width: 52, height: 52).background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Previous Track")
                .accessibilityIdentifier("np.prev")
            }
            Button { player.togglePlayPause() } label: {
                // Matches the mini player's buffering affordance (PlayerAccessory.swift): without
                // it, this button looked falsely confident during exactly the window a tap might
                // not do anything yet (still-unconfirmed first play, `shouldIgnoreToggle`).
                if player.isStalled || player.isLoadingCurrentTrack {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Palette.ink)
                        .frame(width: 66, height: 66).background(.ultraThinMaterial, in: Circle())
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(Typography.title)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 66, height: 66).background(.ultraThinMaterial, in: Circle())
                }
            }
            .accessibilityLabel(
                player.isStalled || player.isLoadingCurrentTrack
                    ? "Buffering" : (player.isPlaying ? "Pause" : "Play"))
            .accessibilityIdentifier("np.playpause")
            .accessibilityValue(
                player.isStalled || player.isLoadingCurrentTrack
                    ? "Buffering" : (player.isPlaying ? "playing" : "paused"))
            .sensoryFeedback(.impact(weight: .light), trigger: player.isPlaying)
            if !player.isAmbient {
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(Typography.headline)
                        .frame(width: 52, height: 52).background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Next Track")
                .accessibilityIdentifier("np.next")
            }
        }
        .foregroundStyle(Palette.ink)
    }

    // MARK: - Right-side glass actions menu

    private var isFavorite: Bool {
        player.currentTrack.map { appState.isFavorite($0) } == true
    }

    private var repeatTitle: String {
        switch player.repeatMode {
        case .off: return String(localized: "Repeat Off")
        case .all: return String(localized: "Repeat All")
        case .one: return String(localized: "Repeat One")
        }
    }

    private var phoneDownloadTitle: String {
        guard let row = player.currentTrack else { return String(localized: "Download") }
        switch appState.phoneDownloadState(for: row) {
        case .notDownloaded: return String(localized: "Download")
        case .downloaded: return String(localized: "Remove Download")
        case .downloading: return String(localized: "Downloading…")
        }
    }

    private var phoneDownloadIcon: String {
        guard let row = player.currentTrack else { return "arrow.down.circle" }
        switch appState.phoneDownloadState(for: row) {
        case .downloaded: return "arrow.down.circle.fill"
        case .notDownloaded, .downloading: return "arrow.down.circle"
        }
    }

    private var watchTitle: String {
        guard let row = player.currentTrack else { return String(localized: "Add to Apple Watch") }
        switch displayedWatchState(for: row) {
        case .onWatch: return String(localized: "Remove from Apple Watch")
        case .transferring: return String(localized: "Sending to Apple Watch…")
        case .failed: return String(localized: "Retry Apple Watch Transfer")
        case .notOnWatch: return String(localized: "Add to Apple Watch")
        }
    }

    private var sleepTitle: String {
        player.sleepTimerEndsAt != nil || player.sleepAtEndOfTrack
            ? String(localized: "Sleep Timer On")
            : String(localized: "Sleep Timer")
    }

    private var sleepIcon: String {
        player.sleepTimerEndsAt != nil || player.sleepAtEndOfTrack ? "moon.zzz.fill" : "moon.zzz"
    }

    private var airPlayPickerSheet: some View {
        VStack(spacing: 16) {
            Text("AirPlay")
                .font(Typography.headline)
            AirPlayButton()
                .frame(width: 52, height: 52)
            Text("Tap the AirPlay icon to choose a device.")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button("Done") { showAirPlayPicker = false }
                .font(Typography.callout)
                .foregroundStyle(Palette.accent)
        }
        .padding(24)
        .presentationDetents([.height(220)])
        .accessibilityIdentifier("np.airplayPicker")
    }

    private func requestPhoneDownload() {
        guard let row = player.currentTrack else { return }
        switch appState.phoneDownloadState(for: row) {
        case .notDownloaded:
            phoneDownloadTarget = row
            phoneDownloadIsRemoval = false
            showPhoneDownloadConfirmation = true
        case .downloaded:
            phoneDownloadTarget = row
            phoneDownloadIsRemoval = true
            showPhoneDownloadConfirmation = true
        case .downloading:
            break
        }
    }

    private func requestWatchTransfer() {
        guard let row = player.currentTrack else { return }
        switch displayedWatchState(for: row) {
        case .notOnWatch, .failed:
            pendingWatchToastTrackID = PhoneWatchID.track(row.track).rawValue
            watchConfirmation = .download
            watchConfirmationTarget = row
            showWatchConfirmation = true
        case .onWatch:
            watchConfirmation = .remove
            watchConfirmationTarget = row
            showWatchConfirmation = true
        case .transferring:
            break
        }
    }

    private func displayedWatchState(for row: TrackRow?) -> WatchGlyphState {
        guard let row else { return .notOnWatch }
        if watchDownloadSourceID == row.id {
            if submittingWatchDownload { return .transferring(progress: nil) }
            if let id = watchDownloadDisplayID { return appState.watchGlyphState(forTrackID: id) }
        }
        return appState.watchGlyphState(for: row)
    }

    private func shareURL(for row: TrackRow) -> URL? {
        if let id = row.album?.artworkId, !id.isEmpty {
            return ShareURLBuilder.url(identifier: id)
        }
        return nil
    }
}

/// Extracted out of `NowPlayingView.body`: the sheet itself observes `AudioPlayer.currentTime`
/// (twice a second while playing), which rebuilt the open toolbar menu and its sleep submenu.
/// This view has no environment-object subscription; actions read the stable shared singletons.
private struct NowPlayingActionsMenu: View {
    let isAmbient: Bool
    let repeatTitle: String
    let repeatIcon: String
    let isShuffleOn: Bool
    let isFavorite: Bool
    let hasCurrentTrack: Bool
    let phoneDownloadTitle: String
    let phoneDownloadIcon: String
    let watchTitle: String
    let sleepTitle: String
    let sleepIcon: String
    let hasSleepTimer: Bool
    let hasArtwork: Bool
    let shareURL: URL?
    let showAddToPlaylist: () -> Void
    let showAirPlayPicker: () -> Void
    let requestPhoneDownload: () -> Void
    let requestWatchTransfer: () -> Void
    let showPhotoPicker: () -> Void
    let showArtworkDeleteAlert: () -> Void
    let showEQ: () -> Void

    var body: some View {
        Menu {
            if !isAmbient {
                Button { AudioPlayer.shared.cycleRepeatMode() } label: {
                    Label(repeatTitle, systemImage: repeatIcon)
                }
                .accessibilityIdentifier("np.repeat")

                Button { AudioPlayer.shared.shuffle.toggle() } label: {
                    Label(isShuffleOn ? String(localized: "Shuffle On") : String(localized: "Shuffle"),
                          systemImage: "shuffle")
                }
                .accessibilityIdentifier("np.shuffle")

                Button {
                    guard let row = AudioPlayer.shared.currentTrack else { return }
                    Task { await AppState.shared?.toggleFavorite(row) }
                } label: {
                    Label(isFavorite ? String(localized: "Remove from Favorites") : String(localized: "Favorite"),
                          systemImage: isFavorite ? "heart.fill" : "heart")
                }
                .disabled(!hasCurrentTrack)
                .accessibilityIdentifier("np.favorite")

                Button { showAddToPlaylist() } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                .disabled(!hasCurrentTrack)
                .accessibilityIdentifier("np.addToPlaylist")
            }

            Button { showAirPlayPicker() } label: {
                Label("AirPlay", systemImage: "airplayaudio")
            }
            .accessibilityIdentifier("np.airplay")

            if !isAmbient {
                Button { requestPhoneDownload() } label: {
                    Label(phoneDownloadTitle, systemImage: phoneDownloadIcon)
                }
                .disabled(!hasCurrentTrack)
                .accessibilityIdentifier("np.download")

                Button { requestWatchTransfer() } label: {
                    Label(watchTitle, systemImage: "applewatch")
                }
                .disabled(!hasCurrentTrack)
                .accessibilityIdentifier("np.watchDownload")
            }

            Menu {
                Button("15 minutes") { AudioPlayer.shared.applySleepTimer(.minutes(15)) }
                Button("30 minutes") { AudioPlayer.shared.applySleepTimer(.minutes(30)) }
                Button("45 minutes") { AudioPlayer.shared.applySleepTimer(.minutes(45)) }
                Button("1 hour") { AudioPlayer.shared.applySleepTimer(.minutes(60)) }
                Button("End of track") { AudioPlayer.shared.applySleepTimer(.endOfTrack) }
                if hasSleepTimer {
                    Divider()
                    Button("Cancel Timer", role: .destructive) {
                        AudioPlayer.shared.applySleepTimer(.cancel)
                    }
                }
            } label: {
                Label(sleepTitle, systemImage: sleepIcon)
            }
            .accessibilityIdentifier("np.sleep")

            if !isAmbient, hasCurrentTrack {
                Divider()
                Button { showPhotoPicker() } label: {
                    Label("Change Artwork", systemImage: "photo.badge.plus")
                }
                if hasArtwork {
                    Button(role: .destructive) { showArtworkDeleteAlert() } label: {
                        Label("Remove Artwork", systemImage: "trash")
                    }
                }
                Button { showEQ() } label: {
                    Label("Equalizer", systemImage: "slider.vertical.3")
                }
            }
            if !isAmbient, let shareURL {
                ShareLink(item: shareURL) { Label("Share Artwork", systemImage: "square.and.arrow.up") }
            }
        } label: {
            // `ellipsis.circle` drew a second ring inside the toolbar's own
            // container; HIG asks for borderless symbols on standalone items.
            Image(systemName: "ellipsis")
                .font(Typography.body)
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Now Playing Actions")
        .accessibilityIdentifier("np.actions")
    }
}

extension NowPlayingActionsMenu: @MainActor Equatable {
    static func == (lhs: NowPlayingActionsMenu, rhs: NowPlayingActionsMenu) -> Bool {
        lhs.isAmbient == rhs.isAmbient &&
        lhs.repeatTitle == rhs.repeatTitle &&
        lhs.repeatIcon == rhs.repeatIcon &&
        lhs.isShuffleOn == rhs.isShuffleOn &&
        lhs.isFavorite == rhs.isFavorite &&
        lhs.hasCurrentTrack == rhs.hasCurrentTrack &&
        lhs.phoneDownloadTitle == rhs.phoneDownloadTitle &&
        lhs.phoneDownloadIcon == rhs.phoneDownloadIcon &&
        lhs.watchTitle == rhs.watchTitle &&
        lhs.sleepTitle == rhs.sleepTitle &&
        lhs.sleepIcon == rhs.sleepIcon &&
        lhs.hasSleepTimer == rhs.hasSleepTimer &&
        lhs.hasArtwork == rhs.hasArtwork &&
        lhs.shareURL == rhs.shareURL
    }
}

/// The artwork long-press menu used to live inside `NowPlayingView.body`. Keeping its actions in a
/// non-observing modifier means playback ticks cannot rebuild it while it is open.
private struct NowPlayingArtworkContextMenu: ViewModifier {
    let canEdit: Bool
    let hasArtwork: Bool
    let showPhotoPicker: () -> Void
    let showRemoveArtworkAlert: () -> Void

    func body(content: Content) -> some View {
        content.contextMenu {
            if canEdit {
                Button { showPhotoPicker() } label: {
                    Label("Change Artwork", systemImage: "photo.badge.plus")
                }
                if hasArtwork {
                    Button(role: .destructive) { showRemoveArtworkAlert() } label: {
                        Label("Remove Artwork", systemImage: "trash")
                    }
                }
            }
        }
    }
}
