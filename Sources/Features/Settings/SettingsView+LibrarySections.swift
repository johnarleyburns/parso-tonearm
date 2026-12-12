import ParsoAudioStreaming
import SwiftUI
import TonearmCore
import UIKit

extension SettingsView {
    /// The root Settings section is one compact row; the long playback
    /// controls live on their own pushed screen (owner request: Playback was
    /// too long to scroll past every time).
    var playbackSection: some View {
        NavigationLink {
            PlaybackSettingsView()
        } label: {
            SettingsRow(icon: "play.circle", title: "Playback",
                        detail: Text("Listening, crossfade and Siri"))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.playback")
    }

    var watchCard: some View {
        Button { showWatchSettings = true } label: {
            SettingsRow(icon: "applewatch", title: "Apple Watch",
                        detail: Text("Downloads, connection and sync"))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.watch")
        .sheet(isPresented: $showWatchSettings) {
            WatchSettingsView()
        }
    }

    /// §18A.2: the app's own Jamendo key ships in the binary so genre libraries
    /// need no account (FR-LIB-9); a user may supply their own instead, which
    /// then takes precedence (plan 6.3).
    var jamendoCard: some View {
        Button { activeSheet = .jamendoKey } label: {
            SettingsRow(icon: "key", title: "Jamendo Key",
                        detail: Text("Use your own application key for genre libraries"))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.jamendo.key")
    }
}

/// The pushed Playback screen owns its AppState observation, so the Settings
/// root scroll view never re-evaluates when unrelated app state (watch
/// transfers, downloads, library refreshes) publishes. That churn was the
/// source of the owner-visible Settings scroll judder.
private struct PlaybackSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showEQ = false

    /// One layer: the Form's section is the card. Nested glass cards made each
    /// row a card inside that card, and an untitled Section header duplicated
    /// the pushed view's own "Playback" navigation title.
    var body: some View {
        Form {
            Section {
                behaviorCard
                keepPlayingCard
                SiriSettingsCard()
            }
        }
        .foregroundStyle(Palette.ink)
        .scrollContentBackground(.hidden)
        .background(Palette.libraryBackground.ignoresSafeArea())
        .navigationTitle("Playback")
        .compactNavigationTitle()
        .backChevronToolbar()
        .sheet(isPresented: $showEQ) {
            EQView()
        }
    }

    private var behaviorCard: some View {
        VStack(spacing: 0) {
            settingToggle(appState.streamOnCellular ? "Stream on cellular" : "Wi-Fi only",
                          "Off = Wi-Fi only; cached tracks always play",
                          $appState.streamOnCellular, id: "settings.streamOnCellular")
            Divider().overlay(Palette.hairline)
            settingToggle("Prefer FLAC over MP3", "Stream lossless when available (larger files)",
                          $appState.preferFLAC, id: "settings.preferFLAC")
            Divider().overlay(Palette.hairline)
            prefetchControl
            Divider().overlay(Palette.hairline)
            eqRow
            Divider().overlay(Palette.hairline)
            settingToggle("Look up missing artwork",
                          "Ask Apple's iTunes Search for covers your files lack",
                          $appState.artworkLookup, id: "settings.artworkLookup")
        }
        .onChange(of: appState.streamOnCellular) { _, _ in appState.applySettingsToPlayer() }
        .onChange(of: appState.preferFLAC) { _, _ in appState.applySettingsToPlayer() }
        .onChange(of: appState.prefetchDepth) { _, _ in appState.applySettingsToPlayer() }
        .onChange(of: appState.artworkLookup) { _, _ in appState.applySettingsToPlayer() }
    }

    private var prefetchControl: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Prefetch next tracks").font(Typography.callout)
                Text("Cache ahead while playing")
                    .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
            }
            Spacer()
            // Real report: "the +/- does nothing, I don't see any number
            // shown" — a Stepper's label closure is accessibility-only on
            // iOS; it is never rendered inline next to the control, however
            // it's used here (this was true before this change too — not a
            // new regression). The value needs its own always-visible Text.
            Text("\(appState.prefetchDepth)").font(Typography.callout)
                .monospacedDigit()
            Stepper("", value: $appState.prefetchDepth,
                    in: PrefetchDepthPolicy.minimum...PrefetchDepthPolicy.maximum)
            .labelsHidden()
            .fixedSize()
            // The visible title is a separate Text; without this the switch
            // control itself is announced as just "Stepper".
            .accessibilityLabel("Prefetch next tracks")
            .accessibilityValue("\(appState.prefetchDepth)")
        }
        .padding(.vertical, 6)
    }

    private var eqRow: some View {
        Button { showEQ = true } label: {
            SettingsRow(icon: "slider.vertical.3", title: "10-band EQ",
                        detail: Text("Presets and custom curves"))
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.eq")
    }

    /// The Settings-level detail for Keep Playing (CLAUDE.md "let them drill
    /// down for more info in settings") — the primary discoverable toggle is
    /// in Now Playing's queue header (`UpNextView.keepPlayingToggle`), not
    /// here; this just explains how picking works and exposes the batch size.
    private var keepPlayingCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingToggle("Keep Playing",
                          "When your queue is about to end, keep music playing with similar-sounding tracks",
                          $appState.keepPlayingEnabled, id: "settings.keepPlaying")
        }
        .onChange(of: appState.keepPlayingEnabled) { _, _ in appState.applySettingsToPlayer() }
    }

    private func settingToggle(
        _ title: LocalizedStringKey, _ sub: LocalizedStringKey, _ binding: Binding<Bool>, id: String? = nil
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typography.callout)
                Text(sub).font(Typography.caption).foregroundStyle(Palette.inkTertiary)
            }
            Spacer()
            // The identifier belongs on the Toggle itself, not the row — an
            // identifier on the surrounding HStack merges into a single
            // accessibility element whose reported control type/value is the
            // row's own (a StaticText), not the switch's, so UI-test taps
            // land on the row but state reads/writes never see the switch.
            Toggle(title, isOn: binding)
                .labelsHidden().tint(Palette.accent)
                .modifier(OptionalAccessibilityIdentifier(id: id))
        }
        .padding(.vertical, 8)
    }
}
