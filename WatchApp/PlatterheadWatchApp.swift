import SwiftUI
import TonearmWatchCore

@main
struct PlatterheadWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var didSeed = false
    #endif

    init() {
        WatchAppAssembly.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .task {
                    while !Task.isCancelled {
                        await WatchAppAssembly.shared.refreshSyncReachability()
                        try? await Task.sleep(for: .seconds(15))
                    }
                }
                .task { await WatchPlayer.shared.restorePositionIfAvailable() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .inactive:
                        WatchPlayer.shared.persistNow()
                    case .background:
                        WatchPlayer.shared.handleAudioEvent(.appDidBackground)
                    case .active:
                        WatchPlayer.shared.handleAudioEvent(.appWillForeground)
                        Task { await WatchAppAssembly.shared.refreshSyncReachability() }
                    @unknown default:
                        break
                    }
                }
            #if DEBUG
                .task {
                    guard !didSeed else { return }
                    didSeed = true
                    if ProcessInfo.processInfo.arguments.contains("SEED_WATCH_FIXTURES"),
                       let repository = WatchAppAssembly.shared.repository,
                       let audio = WatchAppAssembly.shared.audioDirectory {
                        await WatchFixtureSeeder.seed(repository: repository, audioDirectory: audio)
                        await WatchAppAssembly.shared.model.refresh()
                        if ProcessInfo.processInfo.arguments.contains("WATCH_SCREENSHOT_NOW_PLAYING"),
                           let tracks = try? await repository.tracks(readyOnly: true),
                           !tracks.isEmpty {
                            WatchPlayer.shared.play(tracks: tracks, startAt: 0)
                            WatchPlayer.shared.navigateToNowPlaying()
                        }
                    }
                }
            #endif
        }
        .backgroundTask(.watchConnectivity) {
            await WatchAppAssembly.shared.finishBackgroundDelivery()
        }
    }
}

/// Hosts navigation in a real `View` (not the `App`/`Scene`) so it observes `WatchPlayer` reliably.
/// Now Playing is presented as a boolean-bound sheet rather than a programmatic `NavigationPath`
/// push: external mutations to a `NavigationPath` binding do not reliably drive the stack on
/// watchOS, which is why tapping "Play All" previously navigated nowhere.
struct WatchContentView: View {
    @ObservedObject private var player = WatchPlayer.shared
    @ObservedObject private var chrome = WatchAppAssembly.shared.chrome

    var body: some View {
        TabView(selection: $player.page) {
            NavigationStack(path: $player.navigationPath) {
                WatchRootView()
                    .navigationTitle("Platterhead")
                    .navigationDestination(for: WatchNav.self) { nav in
                        switch nav {
                        case .search: WatchSearchView(mode: .thisWatch)
                        case .searchThisWatch: WatchSearchView(mode: .thisWatch)
                        case .downloads: WatchDownloadsView()
                        case .playlists: WatchPlaylistsView()
                        case .albums: WatchAlbumsView()
                        case .songs: WatchSongsView()
                        case .artists: WatchLocalGroupsView(isGenre: false)
                        case .genres: WatchLocalGroupsView(isGenre: true)
                        case .artist(let name): WatchCollectionDetailView(source: .localArtist(name))
                        case .genre(let name): WatchCollectionDetailView(source: .localGenre(name))
                        case .storage: WatchStorageView()
                        case .playlist(let id): WatchPlaylistDetailView(playlistID: id)
                        case .album(let id): WatchAlbumDetailView(albumID: id)
                        case .recovery: WatchRecoveryView()
                        case .about: WatchAboutView()
                        case .syncStatus: WatchSyncStatusView()
                        }
                    }
            }
            .tag(WatchPlayer.Page.home)

            // Swipe left from Home for Now Playing; swipe again for the queue.
            // This replaces the old modal sheet whose top-left chevron consumed
            // the first row of the fixed-height watch face.
            NavigationStack { WatchNowPlayingView() }
                .tag(WatchPlayer.Page.nowPlaying)

            NavigationStack { WatchUpNextView() }
                .tag(WatchPlayer.Page.queue)
        }
        .tabViewStyle(.page)
        // Watch redesign A2: tapping the Smart Stack card opens Now Playing.
        .onOpenURL { url in
            if url.scheme == "platterhead-watch" { player.navigateToNowPlaying() }
        }
        .sheet(isPresented: needsRecoveryScreen) {
            NavigationStack { WatchRecoveryView() }
        }
        .alert("Different iPhone Library", isPresented: pendingReplacement) {
            Button("Replace Downloads", role: .destructive) {
                WatchAppAssembly.shared.confirmLibraryReplacement()
            }
            Button("Keep Current", role: .cancel) {
                WatchAppAssembly.shared.rejectLibraryReplacement()
            }
        } message: {
            Text("This iPhone has a different music library. Replacing keeps this watch in sync but removes downloads that are no longer in it.")
        }
    }

    private var needsRecoveryScreen: Binding<Bool> {
        .init(get: { WatchAppAssembly.shared.launchState == .degraded },
              set: { _ in })
    }

    private var pendingReplacement: Binding<Bool> {
        .init(get: { chrome.pendingLibraryReplacement != nil },
              set: { if !$0 { WatchAppAssembly.shared.rejectLibraryReplacement() } })
    }
}
