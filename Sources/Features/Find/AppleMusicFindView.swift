import Foundation
import MusicKit
import SwiftUI
import TonearmCore
import UIKit

/// Find's Apple Music scope. MusicKit's iOS 27 music picker chooses catalog or
/// library songs, and `ApplicationMusicPlayer` plays them inside Platterhead.
/// This is intentionally not a Platterhead source: nothing here enters the local
/// library, queue persistence, analysis, downloads, or Watch transfer.
struct AppleMusicFindView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var controller = AppleMusicController.shared
    @State private var isPickerPresented = false
    @State private var pickerSelection: [Song] = []
    @State private var startingSongID: MusicItemID?
    @State private var showClearConfirmation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let message = controller.errorMessage {
                    errorBanner(message)
                }
                accessSection
                if controller.isAuthorized {
                    pickerSection
                    if controller.hasPickedMusic {
                        nowPlayingSection
                        queueSection
                    } else {
                        emptyQueue
                    }
                }
                restrictionsSection
                credit
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await controller.refresh() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await controller.refresh() }
        }
        .musicPicker(
            isPresented: $isPickerPresented,
            title: Text("Choose Apple Music"),
            selection: $pickerSelection)
        .onChange(of: pickerSelection) { oldValue, newValue in
            let oldIDs = Set(oldValue.map { $0.id.rawValue })
            let added = newValue.filter { !oldIDs.contains($0.id.rawValue) }
            guard !added.isEmpty else { return }
            Task { await controller.addSongs(added) }
        }
        .confirmationDialog(
            "Clear Apple Music queue?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                pickerSelection = []
                controller.clearQueue()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the picks in this session. It does not change your Apple Music library.")
        }
        .accessibilityIdentifier("find.appleMusic")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.title2)
                .foregroundStyle(Palette.accent)
                .frame(width: 44, height: 44)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Music")
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)
                Text("Pick music and play it inside Platterhead with MusicKit.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Search above finds your Platterhead library; use the music picker for Apple Music.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var accessSection: some View {
        switch controller.authorizationStatus {
        case .notDetermined:
            accessCard(
                title: "Connect Apple Music",
                message: "Platterhead will ask for access to Apple Music. Playback stays inside Platterhead.",
                systemImage: "person.badge.key") {
                Button {
                    Task { await controller.connect() }
                } label: {
                    primaryActionLabel("Connect Apple Music", systemImage: "link")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("applemusic.connect")
            }
        case .denied:
            accessCard(
                title: "Apple Music access is off",
                message: "Allow Media & Apple Music access for Platterhead in Settings to pick songs.",
                systemImage: "hand.raised") {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: settingsURL) {
                        primaryActionLabel("Open Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("applemusic.settings")
                }
            }
        case .restricted:
            accessCard(
                title: "Apple Music is restricted on this device",
                message: "Screen Time or device management is blocking Apple Music access. Platterhead can't override that restriction.",
                systemImage: "nosign") { EmptyView() }
        case .authorized:
            subscriptionSection
        @unknown default:
            accessCard(
                title: "Apple Music isn't available on this device",
                message: "MusicKit isn't available here, so Apple Music playback can't start.",
                systemImage: "questionmark.circle") { EmptyView() }
        }
    }

    @ViewBuilder
    private var subscriptionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.isRefreshingSubscription && !controller.didCheckSubscription {
                HStack(spacing: 8) {
                    ProgressView().tint(Palette.accent)
                    Text("Checking your Apple Music subscription…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityIdentifier("applemusic.subscription.checking")
            } else if let subscriptionError = controller.subscriptionError {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Couldn't check your Apple Music subscription.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                    Text(verbatim: subscriptionError)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                    Button("Retry") {
                        Task { await controller.refreshSubscription() }
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                }
                .accessibilityIdentifier("applemusic.subscription.error")
            } else if !controller.canPlayCatalogContent {
                Text("Catalog playback needs an active Apple Music subscription. Music already in your library can still play.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("applemusic.subscription.limited")
            } else {
                Label("Apple Music subscription ready.", systemImage: "checkmark.circle")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .accessibilityIdentifier("applemusic.subscription.ready")
            }

            if controller.didCheckSubscription && !controller.hasCloudLibraryEnabled {
                Text("iCloud Music Library is off. Only music already on this device may be available.")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var pickerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                pickerSelection = []
                isPickerPresented = true
            } label: {
                primaryActionLabel("Choose Music", systemImage: "music.note.list")
            }
            .buttonStyle(.plain)
            .disabled(controller.isPreparing)
            .accessibilityIdentifier("applemusic.pick")
            Text("Pick one or more songs. Picks stay in this session and are never added to your Platterhead library.")
                .font(.caption2)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var emptyQueue: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.title2)
                .foregroundStyle(Palette.accent)
            Text("No Apple Music songs picked yet")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Text("Choose Music to build an in-app queue. Apple Music playback stays inside Platterhead.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .accessibilityIdentifier("applemusic.empty")
    }

    @ViewBuilder
    private var nowPlayingSection: some View {
        if let title = controller.currentTitle {
            VStack(alignment: .leading, spacing: 10) {
                Text("Now Playing")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)

                HStack(spacing: 12) {
                    artwork(controller.currentArtwork, size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: title)
                            .font(Typography.callout)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                        if let subtitle = controller.currentSubtitle, !subtitle.isEmpty {
                            Text(verbatim: subtitle)
                                .font(Typography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }
                        Text(statusText)
                            .font(.caption2)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 24) {
                    transportButton(
                        systemImage: "backward.fill",
                        label: Text("Previous song"),
                        identifier: "applemusic.previous") {
                        Task { await controller.skipPrevious() }
                    }
                    transportButton(
                        systemImage: controller.isPlaying ? "pause.fill" : "play.fill",
                        label: controller.isPlaying ? Text("Pause") : Text("Play"),
                        identifier: "applemusic.playPause") {
                        Task { await controller.togglePlayPause() }
                    }
                    .disabled(controller.isPreparing)
                    transportButton(
                        systemImage: "forward.fill",
                        label: Text("Next song"),
                        identifier: "applemusic.next") {
                        Task { await controller.skipNext() }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(14)
            .background(Palette.ink.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("applemusic.nowPlaying")
        }
    }

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Picked Music")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
                Text(verbatim: "\(controller.songs.count)")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Palette.ink.opacity(0.07), in: Capsule())
                Spacer()
                Button("Clear") {
                    showClearConfirmation = true
                }
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
                .accessibilityIdentifier("applemusic.clear")
            }

            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(controller.songs, id: \.id) { song in
                    Button {
                        play(song)
                    } label: {
                        songRow(song)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("applemusic.song.\(song.id.rawValue)")
                    Divider().overlay(Palette.hairline)
                }
            }
        }
        .accessibilityIdentifier("applemusic.queue")
    }

    private var restrictionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Why Apple Music works differently")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)

            AppleMusicRestrictionRow(
                icon: "waveform.path.ecg",
                title: "BPM, key, and energy analysis",
                message: "Apple Music doesn't give apps the audio file, so Platterhead can't analyze these tracks or include them in BPM and sound searches.")
            AppleMusicRestrictionRow(
                icon: "applewatch",
                title: "Apple Watch transfers and downloads",
                message: "MusicKit owns Apple Music playback. Tracks can't be transferred to your watch or saved for offline listening in Platterhead.")
            AppleMusicRestrictionRow(
                icon: "slider.horizontal.3",
                title: "Platterhead EQ, crossfade, and ReplayGain",
                message: "Apple Music plays through MusicKit's player, so Platterhead's audio effects, transitions, and level matching don't apply.")
            AppleMusicRestrictionRow(
                icon: "books.vertical",
                title: "Not saved to your Platterhead library",
                message: "Picks stay in this session. They aren't added to My Music, playlists, favorites, listening history, or the Platterhead queue.")
            AppleMusicRestrictionRow(
                icon: "pause.circle",
                title: "One player at a time",
                message: "Starting Apple Music pauses your Platterhead queue. Starting Platterhead pauses Apple Music.")
            AppleMusicRestrictionRow(
                icon: "iphone",
                title: "In-app only",
                message: "Apple Music is controlled inside Platterhead. It isn't part of Platterhead's CarPlay, Watch, widget, or Siri controls, which keep using your Platterhead queue.")
            AppleMusicRestrictionRow(
                icon: "wifi",
                title: "Apple Music subscription and connection",
                message: "Catalog songs need an active Apple Music subscription and a connection. Music already in your library may play without a subscription.")
        }
        .padding(.top, 4)
        .accessibilityIdentifier("applemusic.restrictions")
    }

    private var credit: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Music and artwork come from Apple Music. Playback is provided by MusicKit.")
            Text("Apple Music is a trademark of Apple Inc., registered in the U.S. and other countries.")
        }
        .font(.caption2)
        .foregroundStyle(Palette.inkTertiary)
        .padding(.top, 8)
        .accessibilityIdentifier("applemusic.credit")
    }

    private var statusText: LocalizedStringKey {
        if controller.isPreparing { return "Preparing Apple Music…" }
        switch controller.playbackStatus {
        case .playing: return "Playing"
        case .paused: return "Paused"
        case .interrupted: return "Interrupted"
        case .seekingBackward, .seekingForward: return "Seeking"
        case .stopped: return "Stopped"
        @unknown default: return "Stopped"
        }
    }

    private func play(_ song: Song) {
        guard startingSongID == nil, !controller.isPreparing else { return }
        startingSongID = song.id
        Task {
            await controller.play(from: song)
            startingSongID = nil
        }
    }

    private func songRow(_ song: Song) -> some View {
        HStack(spacing: 11) {
            artwork(song.artwork, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: song.title)
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text(verbatim: song.artistName)
                    .font(.caption2)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                if let albumTitle = song.albumTitle, !albumTitle.isEmpty {
                    Text(verbatim: albumTitle)
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if startingSongID == song.id {
                ProgressView().tint(Palette.accent)
            } else if let duration = song.duration {
                Text(TimeFmt.mmss(duration))
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(song.title), \(song.artistName)"))
        .accessibilityHint(Text("Plays this song inside Platterhead"))
    }

    @ViewBuilder
    private func artwork(_ artwork: Artwork?, size: CGFloat) -> some View {
        if let artwork {
            ArtworkImage(artwork, width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: "music.note")
                .font(.headline)
                .foregroundStyle(Palette.accent)
                .frame(width: size, height: size)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func accessCard<Actions: View>(
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(Typography.callout)
                .foregroundStyle(Palette.ink)
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Palette.ink.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text(verbatim: message)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Palette.accent.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("applemusic.error")
    }

    private func primaryActionLabel(
        _ title: LocalizedStringKey,
        systemImage: String
    ) -> some View {
        Label(title, systemImage: systemImage)
            .font(Typography.caption)
            .foregroundStyle(Palette.accentOnFill)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Palette.accent, in: Capsule())
    }

    private func transportButton(
        systemImage: String,
        label: Text,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Palette.ink)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

private struct AppleMusicRestrictionRow: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
                .frame(width: 24, height: 24)
                .background(Palette.accent.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.ink)
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
