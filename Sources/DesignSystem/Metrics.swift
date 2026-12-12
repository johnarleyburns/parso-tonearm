import CoreGraphics

/// Shared layout constants. Spacing follows a 4 pt grid, artwork thumbnails
/// come in four named sizes, and every corner radius in the app is one of the
/// values below. Components read these instead of hard-coding numbers so a
/// single change stays consistent across Library, Find, My Music, Queue,
/// Settings, and sheets.
enum Metrics {
    // Spacing (4 pt grid)
    static let spacingXXS: CGFloat = 2
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let spacingXL: CGFloat = 24

    // Corner radii
    static let cornerTiny: CGFloat = 6
    static let cornerIcon: CGFloat = 9
    static let cornerMicro: CGFloat = 4
    static let cornerS: CGFloat = 8
    static let cornerSmall: CGFloat = 10
    static let cornerCompact: CGFloat = 12
    static let cornerMedium: CGFloat = 14
    static let cornerCard: CGFloat = 16
    static let glassCornerRadius: CGFloat = 18
    static let cornerLarge: CGFloat = 20
    static let cornerPill: CGFloat = 22

    // Artwork
    static let artworkTiny: CGFloat = 28
    static let artworkSmall: CGFloat = 32
    static let artworkCard: CGFloat = 40
    static let artworkMedium: CGFloat = 44
    static let artworkSheet: CGFloat = 56
    static let artworkLarge: CGFloat = 64
    static let artworkPlaylist: CGFloat = 84
    static let artworkHero: CGFloat = 132

    // Controls
    static let minimumHitTarget: CGFloat = 44
    static let rowHeight: CGFloat = 56
    static let rowVerticalPadding: CGFloat = 6
    static let chipHeight: CGFloat = 32
    static let chipPadding: CGFloat = 12
    static let fieldHeight: CGFloat = 44
    static let primaryButtonHeight: CGFloat = 48
    static let secondaryButtonHeight: CGFloat = 44
}
