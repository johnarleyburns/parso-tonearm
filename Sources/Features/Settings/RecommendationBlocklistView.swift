import SwiftUI
import TonearmCore

/// Settings view for Find's local "Not interested" list. Entries are durable
/// (source kind + provider node ID), so removing one restores that item to
/// future Find results without touching the library itself.
struct RecommendationBlocklistView: View {
    @EnvironmentObject private var appState: AppState
    @State private var exclusions: [RecommendationExclusion] = []
    @State private var isLoading = true
    @State private var showClearConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Tracks you mark Not interested in Find appear here. Removing an entry allows it to be recommended again.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)

                if isLoading {
                    ProgressView()
                        .tint(Palette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                } else if exclusions.isEmpty {
                    ContentUnavailableView(
                        "No blocked tracks",
                        systemImage: "hand.raised",
                        description: Text("Use Not interested on a Find result to add it here."))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                        .accessibilityIdentifier("settings.blocklist.empty")
                } else {
                    VStack(spacing: 0) {
                        ForEach(exclusions) { exclusion in
                            row(exclusion)
                            Divider().overlay(Palette.hairline)
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(Palette.surfaceRaised,
                                in: RoundedRectangle(cornerRadius: Metrics.glassCornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Metrics.glassCornerRadius, style: .continuous)
                            .stroke(Palette.hairline, lineWidth: 1)
                    }

                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Text("Clear blocklist")
                            .font(Typography.callout)
                            .foregroundStyle(Palette.danger)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.blocklist.clear")
                }
            }
            .padding(18)
        }
        .background(Palette.libraryBackground.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .navigationTitle("Find blocklist")
        .compactNavigationTitle()
        .backChevronToolbar()
        .task { await reload() }
        .confirmationDialog("Clear the Find blocklist?",
                            isPresented: $showClearConfirm,
                            titleVisibility: .visible) {
            Button("Clear All", role: .destructive) {
                Task {
                    await appState.clearRecommendationExclusions()
                    await reload()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every blocked track can be recommended again.")
        }
    }

    private func row(_ exclusion: RecommendationExclusion) -> some View {
        HStack(spacing: 10) {
            if let raw = exclusion.artworkURL, let url = URL(string: raw) {
                RemoteArtworkImageView(
                    artwork: RemoteArtwork(id: exclusion.remoteNodeID, url: url),
                    seed: exclusion.primaryText,
                    cornerRadius: Metrics.cornerTiny)
                    .frame(width: 36, height: 36)
            } else {
                Image(systemName: "hand.raised")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(Palette.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: Metrics.cornerTiny))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(exclusion.primaryText)
                    .font(Typography.callout)
                    .lineLimit(1)
                let detail = exclusion.secondaryText
                if !detail.isEmpty {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Text(reasonText(exclusion.reason))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            Spacer(minLength: 8)
            Button {
                Task {
                    await appState.removeRecommendationExclusion(exclusion)
                    await reload()
                }
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(Palette.danger)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Unblock \(exclusion.primaryText)")
            .accessibilityIdentifier("settings.blocklist.remove.\(exclusion.id)")
        }
        .padding(.vertical, 7)
        .accessibilityIdentifier("settings.blocklist.row.\(exclusion.id)")
    }

    private func reload() async {
        exclusions = (try? await appState.store.recommendationExclusions()) ?? []
        isLoading = false
    }

    private func reasonText(_ reason: String) -> String {
        switch reason {
        case "notInterested": String(localized: "Not interested")
        case "removedFromLibrary": String(localized: "Removed from library")
        default: String(localized: "Never recommend")
        }
    }
}
