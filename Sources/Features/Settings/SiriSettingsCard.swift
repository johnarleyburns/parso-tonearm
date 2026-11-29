import Intents
import SwiftUI

/// Settings › Playback: "Siri & CarPlay". The user-initiated switch for
/// SiriKit media requests. Authorization is requested only from this button
/// (CLAUDE.md: no silent/magic background work), the current status is
/// always shown, and turning it off is pointed at the only place iOS allows
/// that.
///
/// While authorized: "Play <song> on Platterhead" works in one sentence, and
/// CarPlay shows the "Ask Siri" cell at the top of each tab
/// (`CarPlayRootBuilder`). The App Shortcuts ("Play a song in
/// Platterhead") work either way.
struct SiriSettingsCard: View {
    /// Read on appear, not in the property initializer: constructing the
    /// card during a Settings body pass must not make a synchronous SiriKit
    /// status query on the main thread.
    @State private var status = INSiriAuthorizationStatus.notDetermined
    @State private var requesting = false

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Siri & CarPlay").font(Typography.callout)
                Text(detail)
                    .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
            }
            Spacer()
            if status == .notDetermined {
                Button(requesting ? "Asking…" : "Allow Siri") {
                    requesting = true
                    Task {
                        status = await SiriAuthorization.request()
                        requesting = false
                    }
                }
                .disabled(requesting)
                .buttonStyle(.bordered)
                .tint(Palette.accent)
                .accessibilityIdentifier("settings.siri.allow")
            } else {
                Text(status == .authorized ? "On" : "Off")
                    .font(Typography.callout)
                    .foregroundStyle(status == .authorized ? Palette.ink : Palette.inkTertiary)
                    .accessibilityIdentifier("settings.siri.status")
            }
        }
        .padding(15)
        .glassSurface(cornerRadius: 18)
        .onAppear { status = SiriAuthorization.status }
    }

    private var detail: String {
        switch status {
        case .authorized:
            return "“Play <song> on Platterhead” works hands-free, and CarPlay shows Ask Siri. Turn off in iOS Settings › Apps › Platterhead › Siri."
        case .denied:
            return String(localized: "Off. Turn on in iOS Settings › Apps › Platterhead › Siri to ask for songs by name in the car.")
        case .restricted:
            return String(localized: "Siri is restricted on this iPhone.")
        case .notDetermined:
            return String(localized: "Ask Siri for any song, artist or playlist by name, including in CarPlay.")
        @unknown default:
            return String(localized: "Siri status unavailable.")
        }
    }
}
