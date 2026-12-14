import SwiftUI
import TonearmCore
#if os(iOS)
import UIKit
#endif

/// A flat track list used by My Music's Jump Back In and Favorites scopes.
/// They are real My Music destinations now, not duplicated Listen shelves.
struct MyMusicTrackCollection: View {
    let rows: [TrackRow]
    let emptyMessage: LocalizedStringKey
    let identifier: String
    var clearAction: (() -> Void)? = nil
    var showRemoveFromJumpBackIn = false
    var showNeverRecommend = false
    /// Only Jump Back In resumes playback on tap. Every other My Music track
    /// list opens the shared Play Now / Play Next sheet instead of starting
    /// audio, so identical-looking rows never behave differently.
    var tapsResumePlayback = false

    @State private var detail: TrackDetail?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PageHeaderSlot()
                if let clearAction {
                    HStack {
                        Spacer()
                        Button("Clear", action: clearAction)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkTertiary)
                            .accessibilityIdentifier("\(identifier).clear")
                    }
                    .padding(.bottom, 4)
                }

                if rows.isEmpty {
                    Text(emptyMessage)
                        .font(Typography.callout)
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                } else if usesTwoColumns {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                        ],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            trackButton(row, index: index)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .background(
                                    Palette.surface.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: Metrics.cornerSmall))
                        }
                    }
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        trackButton(row, index: index)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .accessibilityIdentifier(identifier)
        .trackDetailSheet(for: $detail)
    }

    private func trackButton(_ row: TrackRow, index: Int) -> some View {
        Button {
            if tapsResumePlayback {
                Task {
                    guard let appState = AppState.shared else { return }
                    let fresh = await appState.freshenedQueueStart(rows, startAt: index)
                    AudioPlayer.shared.play(tracks: fresh, startAt: index, source: .library)
                }
            } else {
                detail = TrackDetail(row: row)
            }
        } label: {
            TrackRowView(row: row, showArtwork: true,
                         showsDetailChevron: !tapsResumePlayback)
        }
        .buttonStyle(.plain)
        .trackContextMenu(
            row,
            showRemoveFromJumpBackIn: showRemoveFromJumpBackIn,
            showNeverRecommend: showNeverRecommend)
    }

    private var usesTwoColumns: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }
}
