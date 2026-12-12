import MusicKit
import SwiftUI

/// Platterhead-owned artwork treatment for Apple Music picks. MusicKit supplies
/// the image; this view owns the corner radius and the branded fallback so the
/// accessory and Now Playing surface never need Apple Music's own logo/badge.
struct AppleMusicArtworkView: View {
    let artwork: Artwork?
    let size: CGFloat
    var cornerRadius: CGFloat = Metrics.cornerS
    var iconFont: Font = Typography.headline

    var body: some View {
        Group {
            if let artwork {
                ArtworkImage(artwork, width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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
                            .font(iconFont)
                            .foregroundStyle(Palette.accentOnFill.opacity(0.9))
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
