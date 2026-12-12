import SwiftUI

/// The app's primary call to action: accent capsule, dark-on-brass ink,
/// full-width by default, and a minimum (never fixed) height so Dynamic Type
/// can grow the label. Disabled state is communicated by both opacity and the
/// system's disabled interaction, never by shrinking the text.
struct PrimaryActionButtonStyle: ButtonStyle {
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typography.bodyStrong)
            .foregroundStyle(Palette.accentOnFill)
            .padding(.horizontal, Metrics.spacingL)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: Metrics.primaryButtonHeight)
            .background(Palette.accent, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.5)
    }
}

/// The secondary action: a quiet ink wash, readable ink, and the same
/// minimum-height treatment as the primary button.
struct SecondaryActionButtonStyle: ButtonStyle {
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typography.bodyStrong)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Metrics.spacingL)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: Metrics.secondaryButtonHeight)
            .background(Palette.ink.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.5)
    }
}

extension ButtonStyle where Self == PrimaryActionButtonStyle {
    static var primaryAction: PrimaryActionButtonStyle { PrimaryActionButtonStyle() }
    static var primaryActionCompact: PrimaryActionButtonStyle {
        PrimaryActionButtonStyle(fullWidth: false)
    }
}

extension ButtonStyle where Self == SecondaryActionButtonStyle {
    static var secondaryAction: SecondaryActionButtonStyle { SecondaryActionButtonStyle() }
    static var secondaryActionCompact: SecondaryActionButtonStyle {
        SecondaryActionButtonStyle(fullWidth: false)
    }
}
