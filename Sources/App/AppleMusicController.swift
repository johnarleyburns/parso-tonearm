import Combine
import Foundation
// MusicKit's player classes are Apple framework singletons without Sendable
// annotations, while their async methods are imported as @concurrent. Every
// call in this file stays on the main actor; this is the same pre-concurrency
// bridge the audio engine uses for AVFoundation's non-Sendable types.
@preconcurrency import MusicKit
import TonearmCore

/// The app's Apple Music session. MusicKit owns authorization, the queue, and
/// playback; this controller only translates that state for SwiftUI and keeps
/// Tonearm's `AVPlayer` stack from playing at the same time.
///
/// Nothing in this file touches `LibraryStore`, `TrackRow`, playlists,
/// favorites, downloads, or listening history. Apple Music picks are an
/// in-memory session, not a Tonearm library source.
@MainActor
final class AppleMusicController: ObservableObject {
    static let shared = AppleMusicController()

    private let player = ApplicationMusicPlayer.shared
    private var queueModel = AppleMusicQueueModel()
    private var cancellables: Set<AnyCancellable> = []
    private var queueObservation: AnyCancellable?
    private var subscriptionTask: Task<Void, Never>?
    private weak var platformBridge: (any PlaybackPlatformBridge)?
    /// Published so the root miniplayer observes the same session truth the
    /// Find surface and MusicKit do. Ownership survives a pause (the user can
    /// resume from the accessory) and ends only when Tonearm takes playback
    /// back or Apple Music is explicitly stopped/cleared.
    @Published private(set) var ownsExternalPlayback = false

    @Published private(set) var authorizationStatus: MusicAuthorization.Status
    @Published private(set) var canPlayCatalogContent = false
    @Published private(set) var hasCloudLibraryEnabled = false
    @Published private(set) var isRefreshingSubscription = false
    @Published private(set) var didCheckSubscription = false
    @Published private(set) var subscriptionError: String?
    @Published private(set) var songs: [Song] = []
    @Published private(set) var currentEntry: MusicPlayer.Queue.Entry?
    @Published private(set) var playbackStatus: MusicPlayer.PlaybackStatus = .stopped
    @Published private(set) var isPreparing = false
    @Published var errorMessage: String?

    private init() {
        authorizationStatus = MusicAuthorization.currentStatus
        observePlayerState()
        observeQueue()
        observeTonearmPlayback()
    }

    var isAuthorized: Bool { authorizationStatus == .authorized }
    var hasPickedMusic: Bool { !songs.isEmpty }
    /// Apple Music owns the active in-app session. Paused still counts: the
    /// miniplayer and Now Playing surface exist to get the user back into it.
    var hasActiveSession: Bool { hasPickedMusic && ownsExternalPlayback }
    var isPlaying: Bool {
        playbackStatus == .playing
            || playbackStatus == .seekingForward
            || playbackStatus == .seekingBackward
    }
    var currentSong: Song? {
        guard case .song(let song)? = currentEntry?.item else { return nil }
        return song
    }

    var currentTitle: String? {
        currentEntry?.title ?? currentSong?.title
    }

    var currentSubtitle: String? {
        currentEntry?.subtitle ?? currentSong?.artistName
    }

    var currentArtwork: Artwork? {
        currentEntry?.artwork ?? currentSong?.artwork
    }

    /// Display fallbacks for the accessory/Now Playing surface before MusicKit
    /// has installed a queue entry. Picked songs are still "the session" and
    /// should not present an empty player.
    var displayTitle: String? { currentTitle ?? songs.first?.title }
    var displaySubtitle: String? { currentSubtitle ?? songs.first?.artistName }
    var displayAlbumTitle: String? { currentSong?.albumTitle ?? songs.first?.albumTitle }
    var displayArtwork: Artwork? { currentArtwork ?? songs.first?.artwork }

    /// Installed once by the app at launch. The bridge is what lets Apple
    /// Music take over Now Playing and remote commands without fighting
    /// Tonearm's `MPRemoteCommandCenter` targets.
    func attachPlatformBridge(_ bridge: any PlaybackPlatformBridge) {
        platformBridge = bridge
    }

    /// Called whenever the Find surface appears. Never prompts: only reads the
    /// current authorization state and, when already authorized, the current
    /// subscription capabilities.
    func refresh() async {
        authorizationStatus = MusicAuthorization.currentStatus
        refreshPlayerSnapshot()
        guard isAuthorized else { return }
        await refreshSubscription()
        observeSubscriptionUpdates()
    }

    /// User-initiated authorization. Apple's prompt is the only thing this
    /// call can show; playback remains in-app.
    func connect() async {
        errorMessage = nil
        authorizationStatus = await MusicAuthorization.request()
        guard isAuthorized else { return }
        await refreshSubscription()
        observeSubscriptionUpdates()
    }

    func refreshSubscription() async {
        guard isAuthorized else { return }
        isRefreshingSubscription = true
        defer {
            isRefreshingSubscription = false
            didCheckSubscription = true
        }
        do {
            let subscription = try await MusicSubscription.current
            apply(subscription)
            subscriptionError = nil
        } catch {
            canPlayCatalogContent = false
            hasCloudLibraryEnabled = false
            subscriptionError = Self.errorDescription(error)
        }
    }

    /// Adds picker results to the in-memory session. While MusicKit already
    /// owns the active queue, append there too so the queue the user sees and
    /// the queue MusicKit plays stay identical.
    func addSongs(_ newSongs: [Song]) async {
        let acceptedIDs = queueModel.append(newSongs.map { $0.id.rawValue })
        guard !acceptedIDs.isEmpty else { return }

        let accepted = Set(acceptedIDs)
        var appended: [Song] = []
        for song in newSongs where accepted.contains(song.id.rawValue) {
            if !appended.contains(where: { $0.id == song.id }) {
                appended.append(song)
            }
        }
        songs.append(contentsOf: appended)

        guard ownsExternalPlayback, player.queue.currentEntry != nil else { return }
        do {
            try await player.queue.insert(appended, position: .tail)
        } catch {
            errorMessage = Self.playbackError(
                error, copy: String(localized: "Apple Music couldn't change the queue."))
        }
    }

    /// Starts (or restarts) the Apple Music queue at one of the picked songs.
    /// Tonearm is paused before MusicKit gets the Now Playing slot.
    func play(from song: Song? = nil) async {
        guard !songs.isEmpty, !isPreparing else { return }
        if !isAuthorized {
            await connect()
            guard isAuthorized else { return }
        }

        isPreparing = true
        errorMessage = nil
        defer { isPreparing = false }

        let start = song.flatMap { selected in
            songs.first { $0.id == selected.id }
        } ?? songs[0]

        AudioPlayer.shared.pausePlayback()
        beginExternalPlayback()
        player.stop()
        player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: start)
        observeQueue()

        do {
            try await player.prepareToPlay()
            try await player.play()
            refreshPlayerSnapshot()
        } catch {
            errorMessage = Self.playbackError(
                error, copy: String(localized: "Apple Music couldn't start playback."))
            stopPlayback()
        }
    }

    func togglePlayPause() async {
        guard !songs.isEmpty else { return }
        switch playbackStatus {
        case .playing, .seekingForward, .seekingBackward:
            player.pause()
            refreshPlayerSnapshot()
        case .stopped:
            await play(from: currentSong)
        case .paused, .interrupted:
            if ownsExternalPlayback, player.queue.currentEntry != nil {
                AudioPlayer.shared.pausePlayback()
                beginExternalPlayback()
                do {
                    try await player.play()
                    refreshPlayerSnapshot()
                } catch {
                    errorMessage = Self.playbackError(
                        error, copy: String(localized: "Apple Music couldn't start playback."))
                }
            } else {
                await play(from: currentSong)
            }
        @unknown default:
            await play(from: currentSong)
        }
    }

    func skipNext() async {
        guard ownsExternalPlayback else { return }
        do {
            try await player.skipToNextEntry()
            refreshPlayerSnapshot()
        } catch {
            errorMessage = Self.playbackError(
                error, copy: String(localized: "Apple Music couldn't skip to that song."))
        }
    }

    func skipPrevious() async {
        guard ownsExternalPlayback else { return }
        do {
            try await player.skipToPreviousEntry()
            refreshPlayerSnapshot()
        } catch {
            errorMessage = Self.playbackError(
                error, copy: String(localized: "Apple Music couldn't skip to that song."))
        }
    }

    /// Stops playback but keeps the picked songs so the user can start again.
    func stopPlayback() {
        player.stop()
        let wasOwned = ownsExternalPlayback
        releaseExternalPlayback()
        if wasOwned { platformBridge?.clearNowPlaying() }
        refreshPlayerSnapshot()
    }

    /// Clears the session. This changes no Apple Music library data and no
    /// Tonearm library data.
    func clearQueue() {
        player.stop()
        let wasOwned = ownsExternalPlayback
        player.queue = ApplicationMusicPlayer.Queue(for: [Song](), startingAt: nil)
        observeQueue()
        releaseExternalPlayback()
        if wasOwned { platformBridge?.clearNowPlaying() }
        songs = []
        queueModel.removeAll()
        errorMessage = nil
        refreshPlayerSnapshot()
    }

    private func observePlayerState() {
        player.state.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshPlayerSnapshot() }
            }
            .store(in: &cancellables)
    }

    private func observeQueue() {
        queueObservation = player.queue.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshPlayerSnapshot() }
            }
    }

    /// The reverse direction of the one-engine rule: starting any Tonearm
    /// playback pauses MusicKit and returns Now Playing / remote commands to
    /// Tonearm's bridge.
    ///
    /// This listens to the explicit start generation, not `$isPlaying`.
    /// AVPlayer KVO can briefly publish `.playing` after `pausePlayback()` —
    /// which is exactly what `play(from:)` does just before handing the session
    /// to MusicKit. Reacting to that stale mirror paused the just-started
    /// Apple Music queue (reported as "playback stops when I leave Find").
    private func observeTonearmPlayback() {
        AudioPlayer.shared.$playbackStartGeneration
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.pauseForTonearmPlayback() }
            }
            .store(in: &cancellables)
    }

    private func pauseForTonearmPlayback() {
        guard ownsExternalPlayback else { return }
        player.pause()
        releaseExternalPlayback()
        refreshPlayerSnapshot()
        // `SystemPlaybackBridge` now ignores Tonearm publishes while external
        // playback is active, so republish Tonearm's own paused/playing payload
        // after ownership returns instead of leaving MusicKit's stale entry.
        if AudioPlayer.shared.currentTrack != nil {
            platformBridge?.refreshNowPlaying(AudioPlayer.shared)
        }
    }

    private func beginExternalPlayback() {
        guard !ownsExternalPlayback else { return }
        // Clear Tonearm's stale paused payload *before* MusicKit publishes its
        // own. `setExternalPlaybackActive(true)` itself must not touch Now
        // Playing: by the time it runs, MusicKit may already own the slot.
        platformBridge?.clearNowPlaying()
        ownsExternalPlayback = true
        platformBridge?.setExternalPlaybackActive(true)
    }

    private func releaseExternalPlayback() {
        guard ownsExternalPlayback else { return }
        ownsExternalPlayback = false
        platformBridge?.setExternalPlaybackActive(false)
    }

    private func refreshPlayerSnapshot() {
        playbackStatus = player.state.playbackStatus
        currentEntry = player.queue.currentEntry
    }

    private func apply(_ subscription: MusicSubscription) {
        canPlayCatalogContent = subscription.canPlayCatalogContent
        hasCloudLibraryEnabled = subscription.hasCloudLibraryEnabled
    }

    private func observeSubscriptionUpdates() {
        subscriptionTask?.cancel()
        subscriptionTask = Task { @MainActor [weak self] in
            for await subscription in MusicSubscription.subscriptionUpdates {
                guard !Task.isCancelled else { return }
                self?.apply(subscription)
            }
        }
    }

    private static func errorDescription(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private static func playbackError(_ error: Error, copy: String) -> String {
        "\(copy) \(errorDescription(error))"
    }
}
