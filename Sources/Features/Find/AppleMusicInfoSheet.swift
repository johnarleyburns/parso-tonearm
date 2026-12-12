import SwiftUI
import TonearmCore

/// The Apple Music explanation, subscription status, limits, and attribution.
/// Find keeps this behind one right-justified info button so the browser itself
/// is nothing but the user's library.
struct AppleMusicInfoSheet: View {
    /// My Music's Apple Music scope never searches the catalog, so the sheet
    /// must not promise that it does.
    var libraryOnly = false

    @ObservedObject private var controller = AppleMusicController.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("About Apple Music")
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Browse Apple Music and add songs to the same Platterhead queue and playlists as everything else.")
                    if !libraryOnly {
                        Text("Search above also searches the Apple Music catalog while this tab is open.")
                    }
                }
                .font(Typography.callout)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)

                subscriptionSection
                AppleMusicRestrictionsSection()
                AppleMusicCredit()
            }
            .padding(.horizontal, 20)
            .padding(.top, 52)
            .padding(.bottom, 36)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.background)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await controller.refreshSubscription() }
        .accessibilityIdentifier("applemusic.info")
    }

    @ViewBuilder
    private var subscriptionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.isRefreshingSubscription && !controller.didCheckSubscription {
                HStack(spacing: 8) {
                    ProgressView().tint(Palette.accent)
                    Text("Checking your Apple Music subscription…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityIdentifier("applemusic.subscription.checking")
            } else if let subscriptionError = controller.subscriptionError {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Couldn't check your Apple Music subscription.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                    Text(verbatim: subscriptionError)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                    Button("Retry") {
                        Task { await controller.refreshSubscription() }
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.accent)
                }
                .accessibilityIdentifier("applemusic.subscription.error")
            } else if !controller.canPlayCatalogContent {
                Text("Catalog playback needs an active Apple Music subscription. Purchased music and downloads can still play.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("applemusic.subscription.limited")
            } else {
                Label("Apple Music subscription ready.", systemImage: "checkmark.circle")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .accessibilityIdentifier("applemusic.subscription.ready")
            }

            if controller.didCheckSubscription && !controller.hasCloudLibraryEnabled {
                Text("iCloud Music Library is off. Only music already on this device may be available.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct AppleMusicRestrictionsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Why Apple Music works differently")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)

            AppleMusicRestrictionRow(
                icon: "waveform.path.ecg",
                title: "BPM, key, and energy analysis",
                message: "Apple Music doesn't give apps the audio file, so Platterhead can't analyze these tracks or include them in BPM and sound searches.")
            AppleMusicRestrictionRow(
                icon: "applewatch",
                title: "Apple Watch transfers and downloads",
                message: "MusicKit owns Apple Music playback. Tracks can't be transferred to your watch or saved for offline listening in Platterhead.")
            AppleMusicRestrictionRow(
                icon: "slider.horizontal.3",
                title: "Platterhead EQ, crossfade, and ReplayGain",
                message: "Apple Music plays through MusicKit's player, so Platterhead's audio effects, transitions, and level matching don't apply.")
            AppleMusicRestrictionRow(
                icon: "list.bullet",
                title: "Queue and playlists, not My Music",
                message: "Apple Music items join your queue and explicit playlists. They are not added to My Music or used for recommendations, Mixes, or Keep Playing.")
            AppleMusicRestrictionRow(
                icon: "arrow.triangle.swap",
                title: "One queue, two engines",
                message: "Platterhead switches between MusicKit and its own audio engine automatically while keeping one queue and one player UI.")
            AppleMusicRestrictionRow(
                icon: "iphone",
                title: "In-app only",
                message: "Apple Music is controlled inside Platterhead. It isn't part of Platterhead's CarPlay, Watch, widget, or Siri controls, which keep using your Platterhead library.")
            AppleMusicRestrictionRow(
                icon: "wifi",
                title: "Apple Music subscription and connection",
                message: "Catalog songs need an active Apple Music subscription and a connection. Purchased music and downloads can still play without a subscription.")
        }
        .padding(.top, 4)
        .accessibilityIdentifier("applemusic.restrictions")
    }
}

struct AppleMusicCredit: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Music and artwork come from Apple Music. Playback is provided by MusicKit.")
            Text("Apple Music is a trademark of Apple Inc., registered in the U.S. and other countries.")
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.inkTertiary)
        .padding(.top, 8)
        .accessibilityIdentifier("applemusic.credit")
    }
}

struct AppleMusicRestrictionRow: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
                .frame(width: 24, height: 24)
                .background(Palette.accent.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.ink)
                Text(message)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
