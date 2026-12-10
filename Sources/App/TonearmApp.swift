// SPDX-License-Identifier: GPL-3.0-or-later
//
// Tonearm (Platterhead DJ) — Copyright (C) 2026 John Arley Burns.
// Licensed under the GNU General Public License v3.0 or later, with an
// additional permission under GPLv3 §7 allowing distribution through
// Apple's App Store. Full text, including that permission: ../../LICENSE.
// Source: https://github.com/johnarleyburns/parso-tonearm

import SwiftUI
import TonearmCore

@main
struct TonearmApp: App {
    /// Receives SiriKit media requests handed over by the TonearmSiriIntents
    /// extension (`application(_:handlerFor:)`, Sources/App/Siri).
    @UIApplicationDelegateAdaptor(TonearmAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @StateObject private var player = AudioPlayer.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var didCompleteBootstrap = false
    @AppStorage("appearanceMode") private var appearanceMode = AppearanceMode.system.rawValue
    /// One bridge instance so Apple Music can hand the Now Playing / remote
    /// command slot to MusicKit and give it back to Tonearm.
    private let playbackBridge = SystemPlaybackBridge()

    init() {
        let launchArguments = ProcessInfo.processInfo.arguments
        let isUITesting = launchArguments.contains("UI_TESTING")

        if launchArguments.contains("-resetLibrary") {
            Self.resetLibraryForRegression()
        }
        if isUITesting {
            UserDefaults.standard.set(true, forKey: "didOnboard")
        }
        #if DEBUG
        if ScreenshotAutomation.seedLibraryRequested {
            UserDefaults.standard.set(true, forKey: "didOnboard")
        }
        if ScreenshotAutomation.resetSupporterRequested {
            UserDefaults.standard.removeObject(forKey: "supporter.isSupporter")
        }
        if ScreenshotAutomation.supporterRequested {
            UserDefaults.standard.set(true, forKey: "supporter.isSupporter")
        }
        #endif
        // Everything is free — no Pro entitlement, no paywall (see
        // docs/plans/unified-my-music-transition-lab-status.md §11). The one
        // remaining purchase — "Contribute to Development" — unlocks nothing;
        // it only sets the permanent Supporter badge flag.
        SupportDevelopmentStore.shared.start()
        AudioPlayer.shared.attachPlatformBridge(playbackBridge)
        AppleMusicController.shared.attachPlatformBridge(playbackBridge)
        AudioPlayer.shared.appleMusicEngine = AppleMusicController.shared

        // Discovery/indexing: the BGTask handler must be registered before the
        // app finishes launching, from a controller reachable in a headless
        // launch.
        DiscoveryRuntimeController.shared.registerBackgroundTask()
    }

    /// The `-resetLibrary` harness hook: wipe the app's library state so a
    /// regression run always starts from the same empty slate. Runs before
    /// any store is opened, so it is safe to delete the DB files.
    private static func resetLibraryForRegression() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for suffix in ["", "-shm", "-wal"] {
            try? fm.removeItem(at: appSupport.appendingPathComponent("library\(suffix).sqlite"))
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(player)
                .preferredColorScheme(AppearanceMode(rawValue: appearanceMode)?.colorScheme)
                .task {
                    await appState.bootstrap()
                    didCompleteBootstrap = true
                    await DiscoveryRuntimeController.shared.startAfterBootstrap()
                    #if DEBUG
                    if ScreenshotAutomation.seedLibraryRequested {
                        await appState.prepareScreenshotsIfRequested()
                    }
                    if let tab = ScreenshotAutomation.initialTab {
                        appState.tab = tab
                    }
                    if ScreenshotAutomation.appleMusicRequested {
                        // The deterministic Apple Music surface lives in Find.
                        appState.tab = .find
                    }
                    if let query = ScreenshotAutomation.searchQuery {
                        appState.searchText = query
                        appState.tab = .find
                    }
                    if ScreenshotAutomation.startPlaybackRequested {
                        let visible = AmbientLibraryPolicy.visibleRows(appState.allTracks)
                        if ScreenshotAutomation.nowPlayingRequested,
                           let real = visible.first(where: { $0.asset?.kind == .managedCopy })
                               ?? visible.first(where: { $0.asset?.kind == .remote })
                               ?? visible.first {
                            // App Store Now Playing must show real music, never
                            // one of the bundled ambient loops. The seeded
                            // library's first remote row is a live Jamendo
                            // track; the readiness marker in NowPlayingView
                            // tells the screenshot script when it is actually
                            // playing.
                            AudioPlayer.shared.play(
                                tracks: [real] + visible.filter { $0.id != real.id },
                                startAt: 0, source: .library)
                        } else if !visible.isEmpty {
                            AudioPlayer.shared.play(tracks: visible, startAt: 0, source: .library)
                            // Listen's Continue card only exists while the
                            // queue is paused.
                            try? await Task.sleep(for: .seconds(2))
                            AudioPlayer.shared.pausePlayback()
                        }
                    }
                    if ScreenshotAutomation.nowPlayingRequested {
                        appState.showNowPlaying = true
                    }
                    #endif
                }
                .onOpenURL { url in
                    Task { await appState.handleIncomingURL(url) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                DiscoveryRuntimeController.shared.scenePhaseChanged(toBackground: false)
                guard didCompleteBootstrap else { return }
                Task {
                    let added = await FolderWatchService.shared.rescanWatchedFolders(store: appState.store)
                    if added > 0 { await appState.reload() }
                }
            case .background, .inactive:
                if phase == .background {
                    DiscoveryRuntimeController.shared.scenePhaseChanged(toBackground: true)
                }
                AudioPlayer.shared.persistNow()
            default:
                break
            }
        }
    }
}
