import SwiftUI

/// The one filter/scope pill used by Find, My Music, Settings, and the remote
/// library picker. The visible capsule is deliberately smaller than the
/// interactive target: the outer `minimumHitTarget` frame owns the tap area so
/// no pill in a horizontal scroller is a 30 pt sliver.
struct FilterPillLabel: ViewModifier {
    let selected: Bool
    var fullWidth = false

    func body(content: Content) -> some View {
        content
            .font(Typography.captionStrong)
            .foregroundStyle(selected ? Palette.accentOnFill : Palette.inkSecondary)
            .padding(.horizontal, Metrics.chipPadding)
            .padding(.vertical, 6)
            .frame(maxWidth: fullWidth ? .infinity : nil,
                   minHeight: Metrics.chipHeight)
            .background(selected ? Palette.accent : Palette.ink.opacity(0.07), in: Capsule())
            .frame(maxWidth: fullWidth ? .infinity : nil,
                   minHeight: Metrics.minimumHitTarget)
            .contentShape(Rectangle())
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    /// Applies the shared filter-pill appearance and interaction target.
    func filterPill(selected: Bool) -> some View {
        modifier(FilterPillLabel(selected: selected))
    }
}
