import ParsoAudioStreaming
import SwiftUI
import TonearmCore
import UIKit

extension SettingsView {
    /// Renamed from "Account & About" — there are no accounts. The root keeps
    /// one compact row and the appearance/privacy/terms details live on their
    /// own pushed screen.
    var aboutSection: some View {
        NavigationLink {
            aboutForm
        } label: {
            SettingsRow(icon: "info.circle", title: "About",
                        detail: Text("Appearance, Privacy Policy, license and version"))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.about")
    }

    /// The Privacy section used to be titled "Privacy" with a second "Privacy"
    /// card inside it, and the License section held a duplicate external
    /// Privacy Policy link plus the Language row that now lives directly on
    /// the Settings root. Every section below is one Form card (no nested
    /// glass cards).
    var aboutForm: some View {
        Form {
            Section("Appearance") {
                appearanceCard
            }
            Section("Privacy Policy") {
                privacyCard
            }
            Section("License") {
                aboutCard
            }
        }
        .foregroundStyle(Palette.ink)
        .scrollContentBackground(.hidden)
        .background(Palette.libraryBackground.ignoresSafeArea())
        .navigationTitle("About")
        .compactNavigationTitle()
        .backChevronToolbar()
    }

    var keepPlayingCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingToggle("Keep Playing",
                          "When your queue is about to end, keep music playing with similar-sounding tracks",
                          $appState.keepPlayingEnabled, id: "settings.keepPlaying")
        }
        .onChange(of: appState.keepPlayingEnabled) { _, _ in appState.applySettingsToPlayer() }
    }

    var clearCard: some View {
        Button { showClearConfirm = true } label: {
            HStack {
                Text("Clear Cache").font(Typography.callout).foregroundStyle(Palette.danger)
                Spacer()
                Text(TimeFmt.megabytes(cacheUsed)).font(Typography.callout).foregroundStyle(Palette.inkTertiary)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.clearCache")
    }

    /// Manual, visible entry point for `AppState.repairPoisonedCloudDownloads()` (real report:
    /// a Dropbox/Google Drive track whose "downloaded" copy was actually an expired-link error
    /// page, saved and marked complete before the fetch was hardened to check its HTTP status —
    /// permanently broken until evicted). CLAUDE.md: no silent background work — shows that it's
    /// running, and its last result, rather than just quietly acting.
    var cloudDownloadRepairCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task {
                    isRepairingCloudDownloads = true
                    _ = await appState.repairPoisonedCloudDownloads()
                    isRepairingCloudDownloads = false
                }
            } label: {
                HStack {
                    Text("Check Downloaded Cloud Tracks").font(Typography.callout)
                    Spacer()
                    if isRepairingCloudDownloads {
                        ProgressView()
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isRepairingCloudDownloads)

            if let result = appState.lastCacheRepairResult {
                Text(result.repaired > 0
                     ? "Checked \(result.checked), repaired \(result.repaired) broken download(s)."
                     : "Checked \(result.checked), no problems found.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityIdentifier("settings.repairCloudDownloads")
    }

    var customArtworkCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Custom Artwork").font(Typography.callout)
                Spacer()
                Text(TimeFmt.megabytes(customArtworkBytes))
                    .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
            }
            .padding(.bottom, 4)

            Text("Images you attach to tracks, albums, and libraries. Never auto-deleted.")
                .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
        }
        .padding(.vertical, 8)
    }

    /// The section header already says "Privacy Policy"; the row deliberately
    /// does not repeat that title. Plain Form row, no nested card.
    var privacyCard: some View {
        NavigationLink {
            PrivacyView(ownsNavigationStack: false)
        } label: {
            SettingsRow(icon: "hand.raised", title: "Read the full policy",
                        detail: Text("No accounts of ours · no ads · no analytics · talks only to archive.org (URL only for public; Keychain for private lists), Apple artwork search, and libraries you explicitly connect"))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.privacy")
    }

    /// Rows for the About screen's License section. It is a plain row stack:
    /// the Form section already draws the one card. The duplicate external
    /// Privacy Policy link is gone (the section above owns it) and Language
    /// moved to its own top-level Settings section.
    var aboutCard: some View {
        VStack(spacing: 0) {
            NavigationLink {
                ThirdPartyNoticesView(ownsNavigationStack: false)
            } label: {
                SettingsRow(icon: "doc.text", title: "Terms", detail: Text("GPLv3+ · third-party notices"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.thirdPartyNotices")
            Divider().overlay(Palette.hairline)
            Link(destination: URL(string: "https://github.com/johnarleyburns/parso-tonearm")!) {
                SettingsRow(icon: "chevron.left.forwardslash.chevron.right", title: "Source",
                            detail: Text("View on GitHub"), trailingIcon: "arrow.up.right")
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Divider().overlay(Palette.hairline)
            aboutRow("Version", "Platterhead \(appVersionString) — you bring the records")
            Divider().overlay(Palette.hairline)
            Text("Apple and Apple Podcasts are trademarks of Apple Inc., registered in the U.S. and other countries.")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            Text("Apple Music is a trademark of Apple Inc., registered in the U.S. and other countries.")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 8)
        }
    }

    /// Every language this build ships, named in its own language, read from
    /// the bundle so the list can never drift from the string catalogs.
    static var shippedLanguageNames: [String] {
        Bundle.main.localizations
            .filter { $0 != "Base" }
            .sorted()
            .map { code in
                let locale = Locale(identifier: code)
                let name = locale.localizedString(forIdentifier: code) ?? code
                return name.prefix(1).uppercased(with: locale) + name.dropFirst()
            }
    }

    /// Content of the root Settings › Language section. The section header
    /// already says "Language", so the row does not repeat that title.
    var languagesRow: some View {
        let names = Self.shippedLanguageNames
        let destination = URL(string: UIApplication.openSettingsURLString)!
        return Link(destination: destination) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Change in iPhone Settings").font(Typography.callout)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                        .accessibilityHidden(true)
                }
                Text("Platterhead is available in \(names.count) languages. It follows your iPhone’s language, or you can choose a language just for Platterhead in iPhone Settings.")
                    .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: names.joined(separator: " · "))
                    .font(Typography.caption).foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("settings.about.languages")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.about.changeLanguage")
    }

    func aboutRow(_ title: LocalizedStringKey, _ value: LocalizedStringKey) -> some View {
        HStack {
            Text(title).font(Typography.callout)
            Spacer()
            Text(value).font(Typography.caption).foregroundStyle(Palette.inkTertiary)
        }
        .padding(.vertical, 8)
    }

    var fillFraction: Double {
        guard cacheLimit > 0 else { return 0 }
        return min(1, Double(cacheUsed) / Double(cacheLimit))
    }

    func refresh() async {
        cacheUsed = await AudioCache.shared.totalCachedBytes()
        cacheLimit = await AudioCache.shared.currentLimit()
        cachedCount = await AudioCache.shared.completeEntryCount(kind: "audio")
        customArtworkBytes = customArtworkSize()
    }

    func applyCustomCacheLimit() {
        let mb = Int64(customCacheLimitMB.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let requested = mb * 1024 * 1024
        let result = CacheLimitPolicy.validate(requestedBytes: requested, freeDiskBytes: freeDiskBytes())
        cacheLimit = result.allowedBytes
        customCacheLimitMessage = result.reason
        Task { await AudioCache.setLimit(result.allowedBytes); await refresh() }
    }

    func freeDiskBytes() -> Int64 {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    func customArtworkSize() -> Int64 {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                in: .userDomainMask, appropriateFor: nil, create: false))
            .flatMap { $0.appendingPathComponent("Tonearm/Artwork") }
        guard let dir, let contents = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return contents.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap(Int64.init) ?? 0
            return total + size
        }
    }
}
