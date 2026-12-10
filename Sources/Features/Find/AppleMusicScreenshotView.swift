#if DEBUG
import SwiftUI
import UIKit

/// Deterministic App Store capture surface for Apple Music. Simulator MusicKit
/// is not available, so this view renders the shipping layout from bundled
/// public-domain screenshot fixtures instead of requesting authorization or
/// starting playback. It is compiled out of Release builds.
struct AppleMusicScreenshotView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private struct SampleSong: Identifiable {
        let id: Int
        let name: String
        let performer: String
        let albumName: String
        let duration: TimeInterval
        let artResource: String?
    }

    private let songs: [SampleSong]
    private let artwork: [UIImage?]

    init() {
        let songs = Self.sampleSongs
        self.songs = songs
        self.artwork = songs.map { Self.artworkImage(for: $0.artResource) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                chooseMusicAction
                nowPlayingCard
                queueSection
                AppleMusicRestrictionsSection()
                AppleMusicCredit()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

    private var chooseMusicAction: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: {}) {
                Label("Choose Music", systemImage: "music.note.list")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accentOnFill)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Palette.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("applemusic.pick")
            Text("Pick one or more songs. Picks stay in this session and are never added to your Platterhead library.")
                .font(.caption2)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Now Playing")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)

            HStack(alignment: .top, spacing: 14) {
                sampleArtwork(index: 0, size: horizontalSizeClass == .regular ? 150 : 120,
                              cornerRadius: 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: songs[0].name)
                        .font(Typography.headline)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(3)
                    Text(verbatim: songs[0].performer)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                    Text(verbatim: songs[0].albumName)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(2)
                    Text("Playing")
                        .font(.caption2)
                        .foregroundStyle(Palette.inkTertiary)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 30) {
                Image(systemName: "backward.fill")
                Image(systemName: "pause.fill")
                Image(systemName: "forward.fill")
            }
            .font(.title3)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
        }
        .padding(14)
        .background(Palette.ink.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Picked Music")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
                Text(verbatim: "\(songs.count)")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Palette.ink.opacity(0.07), in: Capsule())
                Spacer()
                Text("Clear")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
            }

            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    HStack(spacing: 11) {
                        sampleArtwork(index: index, size: 48, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: song.name)
                                .font(.footnote)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(2)
                            Text(verbatim: song.performer)
                                .font(.caption2)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                            Text(verbatim: song.albumName)
                                .font(.caption2)
                                .foregroundStyle(Palette.inkTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(TimeFmt.mmss(song.duration))
                            .font(.caption2)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    .padding(.vertical, 8)
                    Divider().overlay(Palette.hairline)
                }
            }
        }
        .accessibilityIdentifier("applemusic.queue")
    }

    @ViewBuilder
    private func sampleArtwork(index: Int, size: CGFloat, cornerRadius: CGFloat) -> some View {
        Group {
            if artwork.indices.contains(index), let image = artwork[index] {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Palette.accent.opacity(0.62),
                                Palette.accent.opacity(0.24),
                                Palette.surfaceRaised
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing)
                    )
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.title2)
                            .foregroundStyle(Palette.accentOnFill.opacity(0.9))
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    // MARK: - Bundled fixtures

    /// Public-domain historical recordings already staged into the built app by
    /// `scripts/generate-app-store-screenshots.sh`. Titles/artists are real
    /// credits from those fixtures, never Apple Music branding.
    private static var sampleSongs: [SampleSong] {
        if ScreenshotAutomation.screenshotLanguage == "de" {
            return [
                .init(id: 0, name: "Allerseelen", performer: "Rita Fornia",
                      albumName: "Victor 78 rpm · 1912", duration: 22,
                      artResource: "screenshot-art-de-allerseelen"),
                .init(id: 1, name: "Des Mädchens Klage", performer: "Frida Bennèche",
                      albumName: "Victor 78 rpm · 1916", duration: 22,
                      artResource: "screenshot-art-de-des-maedchens-klage"),
                .init(id: 2, name: "Der verliebte Seemann", performer: "Karl Koch",
                      albumName: "Victor 78 rpm · 1923", duration: 22,
                      artResource: "screenshot-art-de-der-verliebte-seemann"),
            ]
        }
        return [
            .init(id: 0, name: "St. Louis Blues", performer: "Handy's Memphis Blues Band",
                  albumName: "Public Domain Jazz", duration: 18,
                  artResource: "screenshot-art-en-st-louis-blues"),
            .init(id: 1, name: "Memphis Rag", performer: "Handy's Memphis Blues Band",
                  albumName: "Public Domain Jazz", duration: 22,
                  artResource: "screenshot-art-en-st-louis-blues"),
            .init(id: 2, name: "Beale Street Shuffle", performer: "Handy's Memphis Blues Band",
                  albumName: "Public Domain Jazz", duration: 20,
                  artResource: "screenshot-art-en-st-louis-blues"),
        ]
    }

    private static func artworkImage(for resource: String?) -> UIImage? {
        if let resource,
           let url = Bundle.main.url(forResource: resource, withExtension: "jpg"),
           let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        // The script stages language-specific art at the app root and always
        // includes the English fallback. Accept either rather than showing a
        // wireframe if a resource name ever changes.
        let staged = Bundle.main.urls(forResourcesWithExtension: "jpg", subdirectory: nil) ?? []
        guard let fallback = staged.first(where: {
            $0.lastPathComponent.hasPrefix("screenshot-art-")
        }) else { return nil }
        return UIImage(contentsOfFile: fallback.path)
    }
}
#endif
