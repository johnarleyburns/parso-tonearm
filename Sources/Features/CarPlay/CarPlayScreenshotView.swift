import SwiftUI
import TonearmCore

#if os(iOS)
/// A deterministic CarPlay presentation used only for App Store screenshots.
/// CarPlay itself is a separate scene/template system, so the capture build
/// renders the same library chrome in a 1920×1080 frame that the screenshot
/// script crops like `parso-voxglass` does.
struct CarPlayScreenshotView: View {
    @EnvironmentObject private var appState: AppState

    private var background: Color { Palette.background }
    private var surface: Color { Palette.surface }
    private var ink: Color { Palette.ink }
    private var secondary: Color { Palette.inkSecondary }
    private var accent: Color { Palette.accent }

    private var rows: [TrackRow] {
        let visible = AmbientLibraryPolicy.visibleRows(appState.allTracks)
        return Array(visible.prefix(8))
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / 1920, proxy.size.height / 1080, 0.5)
            ZStack {
                Palette.background.ignoresSafeArea()
                HStack(spacing: 0) {
                    sidebar
                    Rectangle().fill(ink.opacity(0.12)).frame(width: 1)
                    content
                }
                .frame(width: 1920, height: 1080)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .ignoresSafeArea()
        .accessibilityIdentifier("carplay.screenshot")
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Platterhead")
                .font(Typography.titleStrong)
                .foregroundStyle(ink)
                .padding(.bottom, 20)
            ForEach(Array(tabs.enumerated()), id: \.offset) { _, tab in
                HStack(spacing: 16) {
                    Image(systemName: tab.1)
                        .font(Typography.title)
                        .frame(width: 34)
                    Text(tab.0)
                        .font(tab.0 == "Listen" ? Typography.headline : Typography.body)
                    Spacer()
                }
                .foregroundStyle(tab.0 == "Listen" ? accent : secondary)
                .padding(.vertical, 14)
                .padding(.horizontal, 18)
                .background(
                    tab.0 == "Listen" ? accent.opacity(0.16) : .clear,
                    in: RoundedRectangle(cornerRadius: Metrics.cornerMedium))
            }
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: "wifi")
                Text(verbatim: "9:41")
            }
            .font(Typography.captionStrong)
            .foregroundStyle(secondary)
        }
        .padding(.horizontal, 38)
        .padding(.vertical, 44)
        .frame(width: 390, alignment: .leading)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Listen")
                        .font(Typography.display)
                        .foregroundStyle(ink)
                    Text("Recently played · Creative Commons")
                        .font(Typography.callout)
                        .foregroundStyle(secondary)
                }
                Spacer()
                Image(systemName: "magnifyingglass")
                    .font(Typography.title)
                    .foregroundStyle(secondary)
            }
            .padding(.bottom, 6)

            if rows.isEmpty {
                Text("Your library will appear here.")
                    .font(Typography.title)
                    .foregroundStyle(secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 10) {
                    ForEach(rows) { row in
                        HStack(spacing: 18) {
                            ArtworkView(
                                trackRow: row,
                                seed: row.album?.title ?? row.track.title,
                                cornerRadius: Metrics.cornerSmall,
                                thumbnailMaxDimension: 70)
                                .frame(width: 74, height: 74)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(row.track.title)
                                    .font(Typography.headline)
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                Text(TrackArtistDisplayPolicy.artistName(for: row)
                                     ?? String(localized: "Unknown Artist"))
                                    .font(Typography.callout)
                                    .foregroundStyle(secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "ellipsis")
                                .font(Typography.title)
                                .foregroundStyle(secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(surface, in: RoundedRectangle(cornerRadius: Metrics.cornerCard))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 48)
    }

    private var tabs: [(String, String)] {
        [
            ("Listen", "play.circle.fill"),
            ("Library", "music.note.list"),
            ("Artists", "music.mic"),
            ("Albums", "square.stack"),
            ("Search", "magnifyingglass"),
        ]
    }
}
#endif
