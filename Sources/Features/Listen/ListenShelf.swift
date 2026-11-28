import SwiftUI
import TonearmCore

/// One compact shelf row: small artwork plus exactly two lines of text.
struct ListenShelfItem: Identifiable {
    let id: String
    let artworkRow: TrackRow
    let title: String
    let subtitle: String
    let action: () -> Void
}

/// A horizontal grid with a fixed row count (2, 3 or 4) and a More action.
struct ListenShelfSection: View {
    let title: LocalizedStringKey
    let rowCount: Int
    let items: [ListenShelfItem]
    let identifier: String
    let onMore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: title)
                Spacer()
                Button("More", action: onMore)
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
                    .accessibilityIdentifier("\(identifier).more")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(
                    rows: Array(
                        repeating: GridItem(.fixed(56), spacing: 8),
                        count: max(1, rowCount)),
                    spacing: 12
                ) {
                    ForEach(items) { item in
                        CompactShelfCell(item: item)
                            .accessibilityIdentifier("\(identifier).item.\(item.id)")
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.bottom, 20)
        .accessibilityIdentifier(identifier)
    }
}

struct CompactShelfCell: View {
    let item: ListenShelfItem

    var body: some View {
        Button(action: item.action) {
            HStack(spacing: 9) {
                ArtworkView(
                    trackRow: item.artworkRow,
                    seed: item.artworkRow.album?.title ?? item.title,
                    cornerRadius: Metrics.cornerSmall,
                    thumbnailMaxDimension: 32)
                    .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 170, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(item.title), \(item.subtitle)"))
    }
}
