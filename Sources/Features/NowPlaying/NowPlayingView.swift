import SwiftUI
import UIKit
import TonearmCore

struct NowPlayingView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject private var invalidation = ArtworkInvalidation.shared
    @State private var npArtwork: PlatformImage?
    @State private var showPhotoPicker = false
    @State private var showEQ = false
    @State private var aboutTrack: TrackRow?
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
            // The top bar is a normal, equatable view rather than toolbar
            // content. A toolbar hosted inside this playback-observing screen
            // was re-collected twice a second by UIKit and visibly reset an
            // open overflow menu; a child view does not.
            .safeAreaInset(edge: .top, spacing: 0) {
                NowPlayingTopBar(
                    hasArtwork: npArtwork != nil,
                    version: nowPlayingMenuVersion,
                    showAddToPlaylist: { showAddToPlaylist = true },
                    showAirPlayPicker: { showAirPlayPicker = true },
                    requestPhoneDownload: requestPhoneDownload,
                    requestWatchTransfer: requestWatchTransfer,
                    showPhotoPicker: { showPhotoPicker = true },
                    showArtworkDeleteAlert: { showArtworkDeleteAlert = true },
                    showEQ: { showEQ = true }
                )
                .equatable()
            }
        }
        .presentationDragIndicator(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { LocalPlaybackDiagnostics.shared.record(.nowPlayingAppear, loadID: 0) }
        .onDisappear { LocalPlaybackDiagnostics.shared.record(.nowPlayingDisappear, loadID: 0) }
        #if DEBUG
        // The screenshot readiness marker observes only the playback clock, so
        // it cannot make this screen re-evaluate on every elapsed-time tick.
        .background { NowPlayingScreenshotReadyMarker() }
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
        .sheet(item: $aboutTrack) { track in
            AboutTrackView(row: track)
        }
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
            SheetGrabber()
                .padding(.top, 8)
            ArtworkView(
                image: npArtwork,
                trackRow: player.currentTrack,
                seed: player.currentTrack?.album?.title ?? "np",
                cornerRadius: Metrics.cornerCard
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
                        .clipShape(RoundedRectangle(cornerRadius: Metrics.cornerCard))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Metrics.cornerCard))
            .modifier(NowPlayingArtworkContextMenu(
                canEdit: !player.isAmbient && player.currentTrack != nil,
                hasArtwork: npArtwork != nil,
                showPhotoPicker: { showPhotoPicker = true },
                showRemoveArtworkAlert: { showArtworkDeleteAlert = true }
            ))
            meta.padding(.top, 22)
            if !player.isAmbient {
                NowPlayingProgressBar(
                    qualityChip: qualityChip,
                    cachedFraction: player.cachedFraction
                )
                .padding(.top, 20)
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
                cornerRadius: Metrics.cornerCard
            )
            .frame(width: 560, height: 560)
            .shadow(color: Palette.ink.opacity(0.55), radius: 30, y: 16)
            .padding(.top, 22)
            .overlay {
                if player.isAmbient, let channelId = player.ambientChannelId,
                   let videoURL = BuiltInContentProvider.bundledVideoURL(forChannelId: channelId) {
                    LoopingVideoView(url: videoURL, isPlaying: player.isPlaying)
                        .clipShape(RoundedRectangle(cornerRadius: Metrics.cornerCard))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Metrics.cornerCard))
            .modifier(NowPlayingArtworkContextMenu(
                canEdit: !player.isAmbient && player.currentTrack != nil,
                hasArtwork: npArtwork != nil,
                showPhotoPicker: { showPhotoPicker = true },
                showRemoveArtworkAlert: { showArtworkDeleteAlert = true }
            ))
            VStack(alignment: .leading, spacing: 0) {
                meta.padding(.top, 8)
                if !player.isAmbient {
                    NowPlayingProgressBar(
                        qualityChip: qualityChip,
                        cachedFraction: player.cachedFraction
                    )
                    .padding(.top, 24)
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

    /// Changes only when the menu could show different information (track,
    /// favorite, repeat/shuffle, sleep timer), never on a playback tick. The
    /// toolbar host uses it to refresh after real changes without rebuilding
    /// itself twice a second.
    private var nowPlayingMenuVersion: String {
        [
            "\(player.currentTrack?.id ?? -1)",
            player.currentTrack?.track.title ?? "",
            String(describing: player.repeatMode),
            player.shuffle ? "1" : "0",
            player.isAmbient ? "1" : "0",
            "\(player.sleepTimerEndsAt?.timeIntervalSince1970 ?? 0)",
            player.sleepAtEndOfTrack ? "1" : "0",
            "\(appState.favoriteIds.hashValue)",
        ].joined(separator: "|")
    }

    /// Tapping the title/artist block opens About Track. Owner request: this
    /// is the track's metadata surface (library, recording date, license,
    /// duration, album, format, source), not a playback control.
    private var meta: some View {
        Button {
            aboutTrack = player.currentTrack
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTrack?.track.title ?? String(localized: "Nothing playing"))
                        .font(Typography.headline).lineLimit(1)
                    Text(player.currentTrack.flatMap { TrackArtistDisplayPolicy.artistName(for: $0) } ?? "")
                        .font(Typography.callout).foregroundStyle(Palette.inkSecondary)
                }
                Spacer(minLength: 8)
                if player.currentTrack != nil {
                    Image(systemName: "info.circle")
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkTertiary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(player.currentTrack == nil)
        .accessibilityIdentifier("np.aboutTrack")
        .accessibilityHint(Text("Shows all known details about this track"))
    }

    private var qualityChip: String {
        if player.currentTrack?.asset?.kind == .appleMusic {
            return "Apple Music · MusicKit"
        }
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

/// The elapsed/duration strip and scrubber. This is the only part of Now
/// Playing that observes the twice-a-second clock; the surrounding screen
/// observes `AudioPlayer` for transport/queue state only. Keeping the clock
/// here is what stopped UIKit re-hosting the top bar and resetting the open
/// overflow menu at that cadence.
@MainActor
private struct NowPlayingProgressBar: View {
    let qualityChip: String
    let cachedFraction: Double

    @ObservedObject private var clock = AudioPlayer.shared.playbackClock
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geo in
                let w = geo.size.width
                let playedFrac = clock.duration > 0
                    ? min(1, clock.currentTime / clock.duration) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.ink.opacity(0.16))
                    Capsule().fill(Palette.ink.opacity(0.30))
                        .frame(width: w * cachedFraction)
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
                            AudioPlayer.shared.seek(to: scrubValue * clock.duration)
                            isScrubbing = false
                        }
                )
            }
            .frame(height: 7)

            HStack {
                Text(TimeFmt.mmss(clock.currentTime))
                    .accessibilityIdentifier("np.elapsed")
                Spacer()
                Text(qualityChip)
                    .font(Typography.caption).kerning(0.8)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: Metrics.cornerTiny).strokeBorder(Palette.hairline))
                Spacer()
                Text("-" + TimeFmt.mmss(max(0, clock.duration - clock.currentTime)))
            }
            .font(Typography.caption)
            .foregroundStyle(Palette.inkSecondary)
            .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(TimeFmt.mmss(clock.currentTime)) of \(TimeFmt.mmss(clock.duration))")
        .accessibilityAdjustableAction { direction in
            let step: TimeInterval = 15
            let next: TimeInterval
            switch direction {
            case .increment:
                next = min(clock.duration, clock.currentTime + step)
            case .decrement:
                next = max(0, clock.currentTime - step)
            @unknown default:
                return
            }
            AudioPlayer.shared.seek(to: next)
        }
    }
}

#if DEBUG
/// Writes the screenshot readiness marker from the clock, without making the
/// whole Now Playing screen subscribe to elapsed-time ticks.
@MainActor
private struct NowPlayingScreenshotReadyMarker: View {
    @ObservedObject private var clock = AudioPlayer.shared.playbackClock

    var body: some View {
        Color.clear
            .onChange(of: clock.currentTime) { _, time in
                guard ScreenshotAutomation.nowPlayingRequested,
                      let track = AudioPlayer.shared.currentTrack,
                      track.asset?.kind != .builtIn,
                      !AudioPlayer.shared.isAmbient,
                      time > 0.5 else { return }
                try? Data("ready".utf8).write(
                    to: ScreenshotAutomation.nowPlayingReadyMarkerURL, options: .atomic)
            }
    }
}
#endif

/// Owns the Now Playing top chrome. Kept as a separate equatable view rather
/// than toolbar content: an open UIKit menu is reset when its host is
/// re-collected. `version` changes only on track/favorite/repeat/sleep state,
/// never on a playback tick.
@MainActor
private struct NowPlayingTopBar: View {
    @Environment(\.dismiss) private var dismiss

    let hasArtwork: Bool
    let version: String
    let showAddToPlaylist: () -> Void
    let showAirPlayPicker: () -> Void
    let requestPhoneDownload: () -> Void
    let requestWatchTransfer: () -> Void
    let showPhotoPicker: () -> Void
    let showArtworkDeleteAlert: () -> Void
    let showEQ: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            BackChevronButton(identifier: "np.back") { dismiss() }
            Spacer(minLength: 0)
            NowPlayingActionsMenu(
                hasArtwork: hasArtwork,
                version: version,
                showAddToPlaylist: showAddToPlaylist,
                showAirPlayPicker: showAirPlayPicker,
                requestPhoneDownload: requestPhoneDownload,
                requestWatchTransfer: requestWatchTransfer,
                showPhotoPicker: showPhotoPicker,
                showArtworkDeleteAlert: showArtworkDeleteAlert,
                showEQ: showEQ
            )
            .equatable()
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

extension NowPlayingTopBar: @MainActor Equatable {
    static func == (lhs: NowPlayingTopBar, rhs: NowPlayingTopBar) -> Bool {
        lhs.hasArtwork == rhs.hasArtwork && lhs.version == rhs.version
    }
}

@MainActor
private struct NowPlayingActionsMenu: View {
    let hasArtwork: Bool
    let version: String
    let showAddToPlaylist: () -> Void
    let showAirPlayPicker: () -> Void
    let requestPhoneDownload: () -> Void
    let requestWatchTransfer: () -> Void
    let showPhotoPicker: () -> Void
    let showArtworkDeleteAlert: () -> Void
    let showEQ: () -> Void

    private var player: AudioPlayer { AudioPlayer.shared }
    private var currentTrack: TrackRow? { player.currentTrack }
    private var isAmbient: Bool { player.isAmbient }
    private var hasCurrentTrack: Bool { currentTrack != nil }

    private var repeatTitle: String {
        switch player.repeatMode {
        case .off: return String(localized: "Repeat Off")
        case .all: return String(localized: "Repeat All")
        case .one: return String(localized: "Repeat One")
        }
    }

    private var repeatIcon: String {
        player.repeatMode == .one ? "repeat.1" : "repeat"
    }

    private var isFavorite: Bool {
        guard let row = currentTrack, let appState = AppState.shared else { return false }
        return appState.isFavorite(row)
    }

    private var phoneDownloadTitle: String {
        guard let row = currentTrack, let appState = AppState.shared else {
            return String(localized: "Download")
        }
        switch appState.phoneDownloadState(for: row) {
        case .notDownloaded: return String(localized: "Download")
        case .downloaded: return String(localized: "Remove Download")
        case .downloading: return String(localized: "Downloading…")
        }
    }

    private var phoneDownloadIcon: String {
        guard let row = currentTrack, let appState = AppState.shared else {
            return "arrow.down.circle"
        }
        switch appState.phoneDownloadState(for: row) {
        case .downloaded: return "arrow.down.circle.fill"
        case .notDownloaded, .downloading: return "arrow.down.circle"
        }
    }

    private var watchTitle: String {
        guard let row = currentTrack, let appState = AppState.shared else {
            return String(localized: "Add to Apple Watch")
        }
        switch appState.watchGlyphState(for: row) {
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

    private var hasSleepTimer: Bool {
        player.sleepTimerEndsAt != nil || player.sleepAtEndOfTrack
    }

    private var isAppleMusic: Bool {
        currentTrack?.asset?.kind == .appleMusic
    }

    private var shareURL: URL? {
        guard let row = currentTrack, let id = row.album?.artworkId, !id.isEmpty else {
            return nil
        }
        return ShareURLBuilder.url(identifier: id)
    }

    var body: some View {
        Menu {
            if !isAmbient {
                Button { player.cycleRepeatMode() } label: {
                    Label(repeatTitle, systemImage: repeatIcon)
                }
                .accessibilityIdentifier("np.repeat")

                Button { player.shuffle.toggle() } label: {
                    Label(player.shuffle ? String(localized: "Shuffle On") : String(localized: "Shuffle"),
                          systemImage: "shuffle")
                }
                .accessibilityIdentifier("np.shuffle")

                if !isAppleMusic {
                    Button {
                        guard let row = player.currentTrack else { return }
                        Task { await AppState.shared?.toggleFavorite(row) }
                    } label: {
                        Label(isFavorite ? String(localized: "Remove from Favorites") : String(localized: "Favorite"),
                              systemImage: isFavorite ? "heart.fill" : "heart")
                    }
                    .disabled(!hasCurrentTrack)
                    .accessibilityIdentifier("np.favorite")
                }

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

            if !isAmbient, !isAppleMusic {
                Menu {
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
                } label: {
                    Label("Phone & Watch", systemImage: "arrow.down.circle")
                }
            }

            Menu {
                Button("15 minutes") { player.applySleepTimer(.minutes(15)) }
                Button("30 minutes") { player.applySleepTimer(.minutes(30)) }
                Button("45 minutes") { player.applySleepTimer(.minutes(45)) }
                Button("1 hour") { player.applySleepTimer(.minutes(60)) }
                Button("End of track") { player.applySleepTimer(.endOfTrack) }
                if hasSleepTimer {
                    Divider()
                    Button("Cancel Timer", role: .destructive) {
                        player.applySleepTimer(.cancel)
                    }
                }
            } label: {
                Label(sleepTitle, systemImage: sleepIcon)
            }
            .accessibilityIdentifier("np.sleep")

            if !isAmbient, !isAppleMusic, hasCurrentTrack {
                Divider()
                Menu {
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
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Label("Share Artwork", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Label("Artwork & EQ", systemImage: "photo.badge.plus")
                }
            } else if !isAmbient, let shareURL {
                ShareLink(item: shareURL) { Label("Share Artwork", systemImage: "square.and.arrow.up") }
            }
        } label: {
            // `ellipsis.circle` drew a second ring inside the toolbar's own
            // container; HIG asks for borderless symbols on standalone items.
            Image(systemName: "ellipsis")
                .font(Typography.body)
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Now Playing Actions")
        .accessibilityIdentifier("np.actions")
    }
}

extension NowPlayingActionsMenu: @MainActor Equatable {
    static func == (lhs: NowPlayingActionsMenu, rhs: NowPlayingActionsMenu) -> Bool {
        // Deliberately only artwork availability: every other menu value is
        // read from the shared player/app state when the menu opens. Playback
        // ticks therefore compare equal and cannot rebuild the open menu.
        lhs.hasArtwork == rhs.hasArtwork && lhs.version == rhs.version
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
