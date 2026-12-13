import SwiftUI
import TonearmCore

/// One of the three playback actions every detail sheet offers. The sheet
/// never starts playback on its own; the button the user picks does.
enum TrackDetailAction {
    case playNow
    case playNext
    case addToQueue
}

/// Actions for a Find item that is not a hydrated library row yet. The sheet
/// calls these only after the user taps a button.
struct TrackDetailActions {
    let perform: @MainActor (TrackDetailAction) async -> Void

    init(perform: @escaping @MainActor (TrackDetailAction) async -> Void) {
        self.perform = perform
    }
}

/// Everything the shared detail sheet displays and does.
///
/// The Listen tab opens it for a hydrated `TrackRow`; Find opens the exact
/// same layout for local, remote-library, Jamendo, archive.org, podcast, and
/// Apple Music items. Find entries carry handlers because their durable row
/// is created only when the user chooses an action.
struct TrackDetail: Identifiable {
    enum Artwork {
        case track(TrackRow)
        case remote(RemoteArtwork)
        case none
    }

    enum Source {
        case library(TrackRow)
        case actions(TrackDetailActions)
    }

    let id: String
    let title: String
    let artist: String?
    let duration: Double?
    let location: String
    let artwork: Artwork
    let source: Source

    init(
        id: String,
        title: String,
        artist: String?,
        duration: Double?,
        location: String,
        artwork: Artwork,
        source: Source
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.duration = duration
        self.location = location
        self.artwork = artwork
        self.source = source
    }

    init(row: TrackRow) {
        let isRemote = row.asset?.kind == .remote
        let artist = TrackArtistDisplayPolicy.artistName(for: row)
            ?? (isRemote ? PlaybackDisplayPolicy.providerName(for: row.source)
                : String(localized: "Unknown Artist"))
        let location: String
        if row.asset?.kind == .appleMusic {
            location = "Apple Music"
        } else if isRemote {
            location = PlaybackDisplayPolicy.providerName(for: row.source)
        } else {
            location = String(localized: "On device")
        }
        self.init(
            id: "track-\(row.id)",
            title: row.track.title,
            artist: artist,
            duration: row.track.durationSec,
            location: location,
            artwork: .track(row),
            source: .library(row))
    }
}

/// The Listen-page detail sheet, shared by every tap site that should show
/// track details instead of starting playback immediately. Owner feedback:
/// "it seems jarring to just start playing it — I expect to see details about
/// the song first." Play Now / Play Next / Add to Queue reuse the existing
/// `AudioPlayer` and `RemoteFindActions` calls; this view invents no playback
/// logic of its own.
struct TrackDetailCard: View {
    let detail: TrackDetail
    @Environment(\.dismiss) private var dismiss

    init(row: TrackRow) {
        self.detail = TrackDetail(row: row)
    }

    init(detail: TrackDetail) {
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(Palette.ink.opacity(0.18))
                .frame(width: 34, height: 4)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 14)

            HStack(spacing: 12) {
                artwork
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(detail.title)
                        .font(Typography.body)
                        .lineLimit(1)
                    Text(detail.artist ?? String(localized: "Unknown Artist"))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                    // Artwork/title/artist/duration/location are the fields the
                    // owner asked every Find tap to show. Duration is omitted
                    // only when the provider didn't supply one (for example an
                    // album or artist row).
                    Text(durationAndLocation)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)

            VStack(spacing: 8) {
                actionButton("Play Now", icon: "play.fill", style: .primary) {
                    perform(.playNow)
                }
                .accessibilityIdentifier("trackDetail.playNow")

                actionButton("Play Next", icon: "arrow.turn.down.right", style: .secondary) {
                    perform(.playNext)
                }
                .accessibilityIdentifier("trackDetail.playNext")

                actionButton("Add to Queue", icon: "list.bullet", style: .secondary) {
                    perform(.addToQueue)
                }
                .accessibilityIdentifier("trackDetail.addToQueue")

                Button("Dismiss") { dismiss() }
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.top, 4)
                    .accessibilityIdentifier("trackDetail.dismiss")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 22)
        }
        .background(Palette.libraryBackground.ignoresSafeArea())
    }

    @ViewBuilder
    private var artwork: some View {
        switch detail.artwork {
        case .track(let row):
            ArtworkView(trackRow: row, seed: detail.title, cornerRadius: Metrics.cornerCompact)
        case .remote(let artwork):
            RemoteArtworkImageView(artwork: artwork, seed: detail.title, cornerRadius: Metrics.cornerCompact)
        case .none:
            ArtworkView(seed: detail.title, cornerRadius: Metrics.cornerCompact)
        }
    }

    private var durationAndLocation: String {
        guard let duration = detail.duration, duration > 0 else { return detail.location }
        return "\(TimeFmt.mmss(duration)) · \(detail.location)"
    }

    private func perform(_ action: TrackDetailAction) {
        dismiss()
        switch detail.source {
        case .library(let row):
            Task { @MainActor in
                guard let appState = AppState.shared else { return }
                let fresh = await appState.freshenedForPlayback(row)
                switch action {
                case .playNow:
                    AudioPlayer.shared.playSingle(fresh)
                case .playNext:
                    AudioPlayer.shared.insertNext(fresh)
                case .addToQueue:
                    AudioPlayer.shared.appendToQueue(fresh)
                }
            }
        case .actions(let actions):
            Task { @MainActor in
                await actions.perform(action)
            }
        }
    }

    private enum ActionStyle { case primary, secondary }

    private func backgroundStyle(for style: ActionStyle) -> AnyShapeStyle {
        switch style {
        case .primary:
            return AnyShapeStyle(LinearGradient(colors: [Palette.accent, Palette.accent],
                                                startPoint: .top, endPoint: .bottom))
        case .secondary:
            return AnyShapeStyle(Palette.ink.opacity(0.07))
        }
    }

    private func actionButton(_ title: LocalizedStringKey, icon: String, style: ActionStyle, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
            }
            .font(Typography.callout)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .foregroundStyle(Palette.ink)
            .background(backgroundStyle(for: style), in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
    }
}

/// Presents `TrackDetailCard` as a compact bottom sheet — a shared modifier
/// so Listen and every Find surface present it identically.
extension View {
    func trackDetailSheet(for row: Binding<TrackRow?>) -> some View {
        sheet(item: row) { trackRow in
            TrackDetailCard(row: trackRow)
                .presentationDetents([.height(410)])
                .presentationBackground(.clear)
        }
    }

    func trackDetailSheet(for detail: Binding<TrackDetail?>) -> some View {
        sheet(item: detail) { detail in
            TrackDetailCard(detail: detail)
                .presentationDetents([.height(410)])
                .presentationBackground(.clear)
        }
    }
}
