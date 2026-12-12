#if DEBUG
import SwiftUI
import UIKit

/// Deterministic App Store capture surface for Apple Music. Simulator MusicKit
/// is not available, so this view renders the shipping layout from bundled
/// public-domain screenshot fixtures instead of requesting authorization or
/// starting playback. It is compiled out of Release builds.
struct AppleMusicScreenshotView: View {
    private struct SampleSong: Identifiable {
        let id: Int
        let name: String
        let performer: String
        let albumName: String
        let duration: TimeInterval
        let artResource: String?
    }

    @State private var scope = 0
    private let songs: [SampleSong]
    private let artwork: [UIImage?]

    init() {
        let songs = Self.sampleSongs
        self.songs = songs
        self.artwork = songs.map { Self.artworkImage(for: $0.artResource) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Your Apple Music Library")
                        .font(Typography.title)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                    Image(systemName: "info.circle")
                        .font(Typography.title)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                        .accessibilityHidden(true)
                }
                .padding(.top, 8)

                Picker("Browse Apple Music", selection: $scope) {
                    Text("Songs").tag(0)
                    Text("Albums").tag(1)
                    Text("Artists").tag(2)
                }
                .pickerStyle(.segmented)

                LazyVStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        HStack(spacing: 10) {
                            sampleArtwork(index: index, size: 48, cornerRadius: Metrics.cornerS)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: song.name)
                                    .font(Typography.callout)
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(2)
                                Text(verbatim: song.performer)
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.inkSecondary)
                                    .lineLimit(1)
                                Text(verbatim: song.albumName)
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.inkTertiary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(TimeFmt.mmss(song.duration))
                                .font(Typography.caption)
                                .foregroundStyle(Palette.inkTertiary)
                            Image(systemName: "chevron.right")
                                .font(Typography.caption)
                                .foregroundStyle(Palette.inkTertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 7)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityIdentifier("find.appleMusic")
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
                            .font(Typography.title)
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
