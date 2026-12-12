import Foundation
import Testing

/// Source-level contracts for Listen's new generated weekly summary, grouped
/// toolbar and daily Creative Commons chart.
@Suite struct ListenYourListeningAndTop40ContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testContinueSitsAboveYourListeningAndUsesTheCopiedTypewriter() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let bodyStart = try #require(listen.range(of: "var body: some View {"))
        let body = listen[bodyStart.upperBound...]
        let listening = try #require(body.range(of: "yourListening"))
        let continueCard = try #require(body.range(of: "ContinueListeningSlot("))
        #expect(continueCard.lowerBound < listening.lowerBound,
                "Continue your album/queue must sit above Your Listening")
        #expect(listen.contains("yourListeningTextMinHeight"))
        #expect(listen.contains(".frame(minHeight: yourListeningTextMinHeight, alignment: .topLeading)"),
                "the four-row block keeps a minimum height while the text types in, and can grow for Dynamic Type")
        #expect(listen.contains("TypewriterText(text: yourListeningText)"))
        #expect(listen.contains("SectionHeader(title: \"Your Listening\")"))
        #expect(listen.contains(".font(Typography.caption)"))
        #expect(listen.contains(".lineLimit(4)"))
        #expect(listen.contains("showFullYourListening"))
        #expect(listen.contains("YourListeningFullTextSheet"))
        #expect(listen.contains(".sheet(isPresented: $showFullYourListening)"))
        #expect(!listen.contains(".alert(\"Your Listening\""))
        #expect(!listen.contains("yourListeningText = fallback"),
                "the fallback must not be shown and then replaced by the model result")
        #expect(listen.contains("guard appState.didLoadLibraryOnce else { return }"))

        let typewriter = try source("Sources/Features/Listen/TypewriterText.swift")
        #expect(typewriter.contains("struct TypewriterText: View"))
        #expect(typewriter.contains("accessibilityReduceMotion"))
        #expect(typewriter.contains("revealedCount"))
    }

    @Test func testWeeklySummaryUsesAppleFoundationModelsWithFallback() throws {
        let generator = try source("Sources/Features/Listen/YourListeningGenerator.swift")
        #expect(generator.contains("import FoundationModels"))
        #expect(generator.contains("SystemLanguageModel.default"))
        #expect(generator.contains("model.availability"))
        #expect(generator.contains("LanguageModelSession"))
        #expect(generator.contains("YourListeningSummaryComposer.fallback"))
        #expect(generator.contains("@Generable"))
        #expect(generator.contains("@Guide"))
        #expect(generator.contains("generating: ListeningBlurb.self"))
        #expect(generator.contains("GenerationOptions"))
        #expect(generator.contains("maximumResponseTokens"))
        #expect(generator.contains("contextSize"))
        #expect(generator.contains("tokenCount"))
        #expect(generator.contains("YourListeningPromptBudget.fits"))
        #expect(generator.contains("contextSizeExceeded"))
        #expect(generator.contains("supportsLocale"))

        let composer = try source("Sources/Domain/YourListeningSummary.swift")
        #expect(composer.contains("Add your own music with Libraries above"))
        #expect(composer.contains("Creative Commons Top 40 below"))
        #expect(composer.contains("at most 18 words"))
        #expect(composer.contains("at most 14 words"))
        #expect(composer.contains("Only the leading artist and track"))
        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("weeklyListening = derived.1"))

        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("topArtistPlayCount:"))
        #expect(listen.contains("topTrackPlayCount:"))
        #expect(listen.contains("currentStreakDays:"))
        #expect(listen.contains("languageName:"))
    }

    @Test func testCreativeCommonsTop40IsBelowStatsAndDailyCached() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let stats = try #require(listen.range(of: "statsCard(appState.listeningStats)"))
        let top40 = try #require(listen.range(of: "creativeCommonsTop40"))
        #expect(stats.lowerBound < top40.lowerBound,
                "Creative Commons Top 40 belongs below Listening Stats")
        #expect(listen.contains("SectionHeader(title: \"Creative Commons Top 40\")"))
        #expect(listen.contains("JamendoTopTracksStore.shared.snapshot"))
        #expect(listen.contains("topTracks.prefix(5)"),
                "Listen only previews five Top 40 rows")
        #expect(listen.contains("listen.top40.more"))
        #expect(listen.contains("appState.openFindCreativeCommons()"))
        #expect(!listen.contains("Text(\"Top 40\")"),
                "the trailer under the Top 40 list must be gone")
        #expect(listen.contains("showListeningStats"))
        #expect(listen.contains("listen.stats.more"))
        #expect(listen.contains("ListeningStatsDetailView"))
        let appState = try source("Sources/App/AppState.swift")
        #expect(appState.contains("pendingFindCreativeCommons"))
        #expect(appState.contains("func openFindCreativeCommons()"))
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("appState.pendingFindCreativeCommons = false"))
        #expect(find.contains("jamendoSession = UUID()"),
                "More must reset the Jamendo browser to All genres")

        let store = try source("Sources/Remote/JamendoTopTracksStore.swift")
        #expect(store.contains("inSameDayAs"))
        #expect(store.contains("lastAttemptAt"))
        #expect(store.contains("jamendo-top-40.json"))

        let api = try source("Sources/Remote/Providers/JamendoGenreProvider.swift")
        #expect(api.contains("appendingPathComponent(\"charts/track\")"))
        #expect(api.contains("order\", value: \"trending\""))
        #expect(api.contains("limit\", value: String(pageLimit)"))
    }

    @Test func testListenToolbarGroupsLibrariesAndSettings() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        let group = try #require(listen.range(of: "ToolbarItemGroup(placement: .primaryAction)"))
        let rest = listen[group.upperBound...]
        let libraries = try #require(rest.range(of: "librariesButton"))
        let settings = try #require(rest.range(of: "settingsButton"))
        #expect(libraries.lowerBound < settings.lowerBound)
        #expect(listen.contains("SourcesView(ownsNavigationStack: false, showsBackButton: true)"))
        #expect(listen.contains("listen.libraries"))
    }

    @Test func testMyMusicPlusLosesTheExtraGlassCircle() throws {
        let music = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let plus = try #require(music.range(of: "Image(systemName: \"plus\")"))
        let block = music[plus.lowerBound...].prefix(180)
        #expect(!block.contains("glassSurface"))
        #expect(block.contains(".frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)"))
    }

    @Test func testScreenshotAutomationSeedsAndNavigatesForBothDevices() throws {
        let automation = try source("Sources/App/ScreenshotAutomation.swift")
        for flag in ["-PlatterheadScreenshotSeed", "-PlatterheadScreenshotInitialTab",
                     "-PlatterheadScreenshotSearch", "-PlatterheadScreenshotNowPlaying",
                     "-PlatterheadScreenshotSettings", "-PlatterheadScreenshotCreativeCommons",
                     "-PlatterheadScreenshotSupportPurchase", "-PlatterheadScreenshotSupporter",
                     "-PlatterheadScreenshotResetSupporter", "-PlatterheadScreenshotSkipQueueRestore",
                     "-PlatterheadScreenshotMyMusicSongs", "-PlatterheadScreenshotStartPlayback",
                     "-PlatterheadScreenshotLanguage", "-PlatterheadScreenshotAppleMusic",
                     "-PlatterheadCarPlayScreenshot"] {
            #expect(automation.contains(flag), "missing \(flag)")
        }
        let script = try source("scripts/generate-app-store-screenshots.sh")
        #expect(script.contains("--mode iphone"))
        #expect(script.contains("iphone-dark"))
        #expect(script.contains("ipad-dark"))
        #expect(script.contains("watch-light"))
        #expect(script.contains("carplay-dark"))
        #expect(script.contains("simctl ui \"$udid\" appearance"))
        #expect(script.contains("-scheme TonearmWatch -showdestinations"),
                "Watch must pick a destination xcodebuild itself reports")
        #expect(script.contains("-PlatterheadScreenshotStartPlayback 1"),
                "Listen captures a running queue so Continue is visible")
        let app = try source("Sources/App/TonearmApp.swift")
        #expect(app.contains("AudioPlayer.shared.pausePlayback()"),
                "Listen's capture pauses its queue so the Continue card renders")
        #expect(app.contains("tracks: [real] + visible.filter { $0.id != real.id }"),
                "Now Playing must start a real remote track, never a bundled ambient loop")
        #expect(app.contains("$0.asset?.kind == .managedCopy"),
                "the Now Playing capture prefers the bundled real local recording")
        #expect(app.contains("$0.asset?.kind == .remote"),
                "the Now Playing capture can still fall back to a real remote row")
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(nowPlaying.contains("nowPlayingReadyMarkerURL"),
                "the script waits for a real track to confirm playback")
        #expect(automation.contains("PlatterheadScreenshotNowPlayingReady"))
        #expect(script.contains("capture_ios_when_ready"))
        #expect(script.contains("--language"))
        #expect(script.contains("real-music-watch-fixture"))
        let watchApp = try source("WatchApp/PlatterheadWatchApp.swift")
        #expect(watchApp.contains("TabView(selection: $player.page)"))
        #expect(watchApp.contains(".tabViewStyle(.page)"))
        #expect(!watchApp.contains("isShowingNowPlaying"))
        let watchNow = try source("WatchApp/Views/WatchNowPlayingView.swift")
        #expect(!watchNow.contains("chevron.down"),
                "the oversized close chevron must not push the watch face down")
        #expect(watchNow.contains("pageActions"))
        let watchHome = try source("WatchApp/Views/WatchRootView.swift")
        #expect(watchHome.contains(".font(WatchTypography.footnote)"),
                "watch home rows use the compact row type")
        #expect(watchHome.contains(".listRowInsets(EdgeInsets(top: 1"),
                "watch home rows must not carry large top/bottom margins")
        let settings = try source("Sources/Features/Settings/SettingsView+AccountSections.swift")
        #expect(!settings.contains("Clear Custom Artwork"),
                "the destructive bulk custom-artwork action was removed")
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        #expect(myMusic.contains("ScrollViewReader"),
                "the scope bar must reveal a programmatically selected scope")
        #expect(myMusic.contains("proxy.scrollTo(scope, anchor: .center)"))
        #expect(myMusic.contains("proxy.scrollTo(newScope, anchor: .center)"))
        #expect(script.contains("tonearm-screenshots"),
                "captures belong in the sister directory, outside the repository")
        #expect(script.contains("\"$prefix-*.png\""),
                "each mode clears only its own previous captures")
        #expect(script.contains("support-purchase"),
                "both device sets need an attempted-purchase screenshot")
        #expect(script.contains("-PlatterheadScreenshotSupporter 1"))
        #expect(script.contains("-PlatterheadScreenshotResetSupporter 1"))
        #expect(script.contains("-PlatterheadScreenshotSkipQueueRestore 1"))
        let appStateSource = try source("Sources/App/AppState.swift")
        #expect(appStateSource.contains("ScreenshotAutomation.skipQueueRestoreRequested"))
        let supportCard = try source("Sources/Features/Settings/SupportDevelopmentCard.swift")
        #expect(supportCard.contains("ScreenshotAutomation.supportPurchaseRequested"))
        #expect(supportCard.contains("PurchaseConfirmationSheet"))
        #expect(supportCard.contains("purchase.continue"))
        let stats = try source("Sources/Features/Listen/ListeningStatsDetailView.swift")
        #expect(stats.contains("Top Songs"))
        #expect(stats.contains("Top Albums"))
        #expect(stats.contains("Top Artists"))
        let workflow = try source(".github/workflows/app-store-screenshots.yml")
        #expect(workflow.contains("watch-light"))
        #expect(workflow.contains("carplay-dark"))
        #expect(workflow.contains("modes=[\"iphone-pair\",\"ipad-pair\",\"watch-pair\",\"carplay-pair\"]"),
                "the default all mode captures light and dark pairs in one job per device")
        #expect(workflow.contains("iphone-pair|ipad-pair|watch-pair|carplay-pair"),
                "the workflow exposes the pair modes for dispatch")
        #expect(workflow.contains("screenshots-${{ matrix.mode }}"))
        #expect(script.contains("iphone-pair) pair_modes=(iphone-light iphone-dark)"))
        #expect(script.contains("ipad-pair) pair_modes=(ipad-light ipad-dark)"))
        #expect(script.contains("watch-pair) pair_modes=(watch-light watch-dark)"))
        #expect(script.contains("carplay-pair) pair_modes=(carplay-light carplay-dark)"))
        #expect(script.contains("all-pairs) pair_modes=(iphone-pair ipad-pair watch-pair carplay-pair)"))
    }
}
