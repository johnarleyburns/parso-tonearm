import SwiftUI
import TonearmCore
#if os(iOS)
import UIKit
#endif

/// One shelf entry: small artwork plus exactly two lines of text.
struct ListenShelfItem: Identifiable {
    let id: String
    let artworkRow: TrackRow
    let title: String
    let subtitle: String
    let action: () -> Void
}

/// A horizontal grid with a fixed row count (2, 3 or 4) and a More action.
/// Each entry spans the full shelf width, so scrolling right pages through the
/// next set of rows.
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

            if usesTwoColumns {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12),
                    ],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(Array(items.prefix(max(2, rowCount * 2)))) { item in
                        ListenShelfCell(item: item)
                            .accessibilityIdentifier("\(identifier).item.\(item.id)")
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(
                        rows: Array(
                            repeating: GridItem(.fixed(48), spacing: 8),
                            count: max(1, rowCount)),
                        spacing: 12
                    ) {
                        ForEach(items) { item in
                            ListenShelfCell(item: item)
                                .containerRelativeFrame(.horizontal)
                                .accessibilityIdentifier("\(identifier).item.\(item.id)")
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .padding(.bottom, 20)
        .accessibilityIdentifier(identifier)
    }

    private var usesTwoColumns: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }
}

struct ListenShelfCell: View {
    let item: ListenShelfItem

    var body: some View {
        Button(action: item.action) {
            HStack(spacing: 9) {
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
                        .lineLimit(1)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(item.title), \(item.subtitle)"))
    }
}
