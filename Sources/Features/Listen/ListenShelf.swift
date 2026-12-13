import SwiftUI
import TonearmCore

/// One Listen list entry: small artwork plus exactly two lines of text. Used by
/// the period top-10 list and the musical recommendations list.
struct ListenShelfItem: Identifiable {
    let id: String
    let artworkRow: TrackRow
    let title: String
    let subtitle: String
    let action: () -> Void
}

struct ListenShelfCell: View {
    let item: ListenShelfItem

    var body: some View {
        Button(action: item.action) {
            HStack(spacing: Metrics.spacingS) {
                ArtworkView(
                    trackRow: item.artworkRow,
                    seed: item.artworkRow.album?.title ?? item.title,
                    cornerRadius: Metrics.cornerSmall,
                    thumbnailMaxDimension: Metrics.artworkCard)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    Text(item.subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Metrics.rowVerticalPadding)
            .frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(item.title), \(item.subtitle)"))
    }
}
