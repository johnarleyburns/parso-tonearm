import SwiftUI
import TonearmCore

/// A flat track list used by My Music's Jump Back In and Favorites scopes.
/// They are real My Music destinations now, not duplicated Listen shelves.
struct MyMusicTrackCollection: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayer

    let rows: [TrackRow]
    let emptyMessage: LocalizedStringKey
    let identifier: String
    var clearAction: (() -> Void)? = nil
    var showRemoveFromJumpBackIn = false
    var showNeverRecommend = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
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
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        Button {
                            Task {
                                let fresh = await appState.freshenedQueueStart(rows, startAt: index)
                                player.play(tracks: fresh, startAt: index, source: .library)
                            }
                        } label: {
                            TrackRowView(row: row, showArtwork: true)
                        }
                        .buttonStyle(.plain)
                        .trackContextMenu(
                            row,
                            showRemoveFromJumpBackIn: showRemoveFromJumpBackIn,
                            showNeverRecommend: showNeverRecommend)
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 160)
        }
        .accessibilityIdentifier(identifier)
    }
}
