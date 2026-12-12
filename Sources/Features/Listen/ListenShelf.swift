import SwiftUI
import TonearmCore

/// One shelf entry: small artwork plus exactly two lines of text.
struct ListenShelfItem: Identifiable {
    let id: String
    let artworkRow: TrackRow
    let title: String
    let subtitle: String
    let action: () -> Void
}

/// A vertical, four-row listen list with an inline "Show more" expansion.
/// The top twenty items are already available from ListeningStats; expanding
/// reveals them in place instead of paging horizontally or jumping tabs.
struct ListenShelfSection: View {
    let title: LocalizedStringKey
    let items: [ListenShelfItem]
    let identifier: String
    let moreLabel: LocalizedStringKey
    let lessLabel: LocalizedStringKey

    @State private var isExpanded = false
    private let collapsedCount = 4
    private let expandedCount = 20

    private var visibleItems: [ListenShelfItem] {
        Array(items.prefix(isExpanded ? expandedCount : collapsedCount))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: title)

            VStack(spacing: 0) {
                ForEach(visibleItems) { item in
                    ListenShelfCell(item: item)
                        .accessibilityIdentifier("\(identifier).item.\(item.id)")
                    Divider().overlay(Palette.hairline)
                }
            }

            if items.count > collapsedCount {
                Button {
                    Motion.perform { isExpanded.toggle() }
                } label: {
                    Text(isExpanded ? lessLabel : moreLabel)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: Metrics.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(identifier).\(isExpanded ? "less" : "more")")
            }
        }
        .padding(.bottom, 20)
        .accessibilityIdentifier(identifier)
    }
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
