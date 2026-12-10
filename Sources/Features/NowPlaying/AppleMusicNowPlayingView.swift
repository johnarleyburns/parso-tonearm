import MusicKit
import SwiftUI

/// The full Apple Music surface opened from the root miniplayer. It is
/// deliberately separate from `NowPlayingView`: MusicKit owns this queue and
/// transport, and none of Tonearm's EQ/scrub/download/watch controls apply.
struct AppleMusicNowPlayingView: View {
    @ObservedObject private var controller = AppleMusicController.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showClearConfirmation = false

    private var artworkSide: CGFloat {
        horizontalSizeClass == .regular ? 300 : 236
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                heading
                AppleMusicArtworkView(
                    artwork: controller.displayArtwork,
                    size: artworkSide,
                    cornerRadius: 18,
                    iconFont: .largeTitle)
                titleBlock
                statusLine
                transport
                AppleMusicRestrictionsSection()
                    .frame(maxWidth: .infinity, alignment: .leading)
                AppleMusicCredit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                sessionActions
            }
            .padding(.horizontal, 20)
            .padding(.top, 36)
            .padding(.bottom, 40)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.libraryBackground.ignoresSafeArea())
        .confirmationDialog(
            "Clear Apple Music queue?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                controller.clearQueue()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the picks in this session. It does not change your Apple Music library.")
        }
        .accessibilityIdentifier("applemusic.nowPlaying")
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "music.note.list")
                .font(Typography.headline)
                .foregroundStyle(Palette.accent)
                .frame(width: 36, height: 36)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Apple Music")
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)
                Text("Now Playing")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleBlock: some View {
        VStack(spacing: 4) {
            Text(verbatim: controller.displayTitle ?? "")
                .font(Typography.title)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            if let artist = controller.displaySubtitle, !artist.isEmpty {
                Text(verbatim: artist)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            if let album = controller.displayAlbumTitle, !album.isEmpty {
                Text(verbatim: album)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var statusLine: some View {
        Text(statusText)
            .font(Typography.caption)
            .foregroundStyle(Palette.inkTertiary)
            .accessibilityIdentifier("applemusic.nowPlaying.status")
    }

    private var transport: some View {
        HStack(spacing: 34) {
            transportButton(
                systemImage: "backward.fill",
                label: Text("Previous song"),
                identifier: "applemusic.nowPlaying.previous") {
                Task { await controller.skipPrevious() }
            }
            .disabled(!controller.ownsExternalPlayback)
            transportButton(
                systemImage: controller.isPlaying ? "pause.fill" : "play.fill",
                label: controller.isPlaying ? Text("Pause") : Text("Play"),
                identifier: "applemusic.nowPlaying.playPause") {
                Task { await controller.togglePlayPause() }
            }
            .disabled(controller.isPreparing || !controller.hasPickedMusic)
            transportButton(
                systemImage: "forward.fill",
                label: Text("Next song"),
                identifier: "applemusic.nowPlaying.next") {
                Task { await controller.skipNext() }
            }
            .disabled(!controller.ownsExternalPlayback)
        }
        .frame(maxWidth: .infinity)
    }

    private var sessionActions: some View {
        VStack(spacing: 10) {
            Button(role: .destructive) {
                controller.stopPlayback()
                dismiss()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(Typography.calloutStrong)
                    .foregroundStyle(Palette.danger)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Palette.danger.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("applemusic.nowPlaying.stop")

            Button(role: .destructive) {
                showClearConfirmation = true
            } label: {
                Label("Clear", systemImage: "trash")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .buttonStyle(.plain)
            .disabled(!controller.hasPickedMusic)
            .accessibilityIdentifier("applemusic.nowPlaying.clear")
        }
        .padding(.top, 8)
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

    private func transportButton(
        systemImage: String,
        label: Text,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(Palette.ink)
                .frame(width: 56, height: 56)
                .background(Palette.ink.opacity(0.06), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
