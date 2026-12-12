import SwiftUI
import TonearmCore

/// A row in `SourceDetailView`'s remote browser — split out of
/// `SourceDetailView.swift`. Constructed from `SourceDetailView.swift`'s
/// `remoteBrowser` (a different file), so widened from `private` to
/// `internal`.
struct RemoteNodeRow: View {
    var icon: String
    var title: String
    var subtitle: String?
    var artwork: RemoteArtwork?
    /// Audio rows open the shared detail sheet and folders navigate; both are
    /// disclosure, so the row says so. The Back row opts out.
    var showsDisclosure = true

    var body: some View {
        HStack(spacing: Metrics.spacingS) {
            if let artwork {
                RemoteArtworkImageView(artwork: artwork, seed: title, cornerRadius: Metrics.cornerIcon)
                    .frame(width: Metrics.artworkSmall, height: Metrics.artworkSmall)
            } else {
                Image(systemName: icon)
                    .font(Typography.body)
                    .foregroundStyle(Palette.accent)
                    .frame(width: Metrics.artworkSmall, height: Metrics.artworkSmall)
                    .glassSurface(cornerRadius: Metrics.cornerS)
            }
            MediaRowText(title: title, subtitle: subtitle)
            Spacer()
            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Metrics.rowVerticalPadding)
        .frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
}
