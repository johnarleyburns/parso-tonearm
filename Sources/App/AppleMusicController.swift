import Combine
import Foundation
// MusicKit's player classes are Apple framework singletons without Sendable
// annotations, while their async methods are imported as @concurrent. Every
// call in this file stays on the main actor.
@preconcurrency import MusicKit
import TonearmCore

/// MusicKit authorization, browsing, and the Apple Music playback engine.
///
/// The unified queue lives in `AudioPlayer`; this controller never owns a
/// parallel queue. It resolves one song at a time, hands it to
/// `ApplicationMusicPlayer`, and reports MusicKit's state back into the same
/// player state every other engine uses.
@MainActor
final class AppleMusicController: ObservableObject {
    static let shared = AppleMusicController()

    enum BrowseScope: String, CaseIterable, Identifiable {
        case songs
        case albums
        case artists

        var id: String { rawValue }
    }

    private let player = ApplicationMusicPlayer.shared
    private var cancellables: Set<AnyCancellable> = []
    private var subscriptionTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private weak var platformBridge: (any PlaybackPlatformBridge)?
    private var isStopping = false
    private var hasObservedPlaying = false
    private var lastKnownTime: Double = 0

    @Published private(set) var authorizationStatus: MusicAuthorization.Status
    @Published private(set) var canPlayCatalogContent = false
    @Published private(set) var hasCloudLibraryEnabled = false
    @Published private(set) var isRefreshingSubscription = false
    @Published private(set) var didCheckSubscription = false
    @Published private(set) var subscriptionError: String?
    @Published private(set) var playbackStatus: MusicPlayer.PlaybackStatus = .stopped
    @Published private(set) var isPreparing = false
    @Published private(set) var currentSong: Song?

    // Browse state. All values are MusicKit models; they are never persisted.
    @Published private(set) var librarySongs: [Song] = []
    @Published private(set) var libraryAlbums: [MusicKit.Album] = []
    @Published private(set) var libraryArtists: [MusicKit.Artist] = []
    @Published private(set) var catalogSongs: [Song] = []
    @Published private(set) var catalogAlbums: [MusicKit.Album] = []
    @Published private(set) var catalogArtists: [MusicKit.Artist] = []
    @Published private(set) var isLoadingLibrary = false
    @Published private(set) var isSearching = false
    @Published private(set) var didLoadLibrary = false
    @Published var errorMessage: String?

    private init() {
        authorizationStatus = MusicAuthorization.currentStatus
        observePlayerState()
    }

    var isAuthorized: Bool { authorizationStatus == .authorized }
    var isPlaying: Bool {
        playbackStatus == .playing
            || playbackStatus == .seekingForward
            || playbackStatus == .seekingBackward
    }

    /// Installed once by the app at launch. Kept for the MusicKit handoff flag
    /// (`SystemPlaybackBridge.setExternalPlaybackActive`), which suppresses a
    /// competing Tonearm Now Playing payload while MusicKit owns audio.
    func attachPlatformBridge(_ bridge: any PlaybackPlatformBridge) {
        platformBridge = bridge
    }

    // MARK: - Authorization / subscription

    /// Called whenever the Find surface appears. Never prompts.
    func refresh() async {
        authorizationStatus = MusicAuthorization.currentStatus
        refreshPlayerSnapshot()
        guard isAuthorized else { return }
        await refreshSubscription()
        observeSubscriptionUpdates()
    }

    /// User-initiated authorization.
    func connect() async {
        errorMessage = nil
        authorizationStatus = await MusicAuthorization.request()
        guard isAuthorized else { return }
        await refreshSubscription()
        observeSubscriptionUpdates()
        await loadLibrary()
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

    // MARK: - Browse

    func loadLibraryIfNeeded() async {
        guard isAuthorized else { return }
        guard !didLoadLibrary || librarySongs.isEmpty else { return }
        await loadLibrary()
    }

    func loadLibrary() async {
        guard isAuthorized, !isLoadingLibrary else { return }
        isLoadingLibrary = true
        errorMessage = nil
        defer {
            isLoadingLibrary = false
            didLoadLibrary = true
        }
        do {
            var songsRequest = MusicLibraryRequest<Song>()
            songsRequest.limit = 500
            let songs = try await songsRequest.response().items
            librarySongs = Array(songs)

            var albumsRequest = MusicLibraryRequest<MusicKit.Album>()
            albumsRequest.limit = 250
            let albums = try await albumsRequest.response().items
            libraryAlbums = Array(albums)

            var artistsRequest = MusicLibraryRequest<MusicKit.Artist>()
            artistsRequest.limit = 250
            let artists = try await artistsRequest.response().items
            libraryArtists = Array(artists)
        } catch {
            errorMessage = Self.browseError(error)
        }
    }

    /// Inline catalog search. An empty query returns to the library sections.
    func search(_ rawQuery: String) async {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        guard !query.isEmpty else {
            catalogSongs = []
            catalogAlbums = []
            catalogArtists = []
            isSearching = false
            return
        }
        guard isAuthorized else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            var request = MusicCatalogSearchRequest(
                term: query, types: [Song.self, MusicKit.Album.self, MusicKit.Artist.self])
            request.limit = 25
            let response = try await request.response()
            guard !Task.isCancelled else { return }
            catalogSongs = Array(response.songs)
            catalogAlbums = Array(response.albums)
            catalogArtists = Array(response.artists)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = Self.browseError(error)
        }
    }

    /// All songs already loaded for the library, filtered by album title.
    /// Tapping an album queues the complete album without a second catalog
    /// relationship request (library listings already carry the songs).
    func songs(for album: MusicKit.Album) -> [Song] {
        let title = Self.normalized(album.title)
        let known = librarySongs.filter { Self.normalized($0.albumTitle ?? "") == title }
        if !known.isEmpty { return known }
        let searched = catalogSongs.filter { Self.normalized($0.albumTitle ?? "") == title }
        return searched
    }

    func songs(for artist: MusicKit.Artist) -> [Song] {
        let name = Self.normalized(artist.name)
        let known = librarySongs.filter { Self.normalized($0.artistName ?? "") == name }
        if !known.isEmpty { return known }
        return catalogSongs.filter { Self.normalized($0.artistName ?? "") == name }
    }

    // MARK: - Unified queue integration

    /// Adds one or more resolved MusicKit songs to Platterhead's queue through
    /// the normal hidden-row upsert. Returns the number of items accepted.
    @discardableResult
    func addToQueue(_ songs: [Song]) async -> Int {
        let references = songs.map(Self.reference)
        let rows = await AppState.shared?.addAppleMusicTracks(references) ?? []
        return rows.count
    }

    @discardableResult
    func addToPlaylist(_ songs: [Song], playlist: TonearmCore.Playlist) async -> Int {
        let references = songs.map(Self.reference)
        return await AppState.shared?.addAppleMusicTracks(references, to: playlist) ?? 0
    }

    // MARK: - AppleMusicPlaybackEngine

    var appleMusicIsAuthorized: Bool { isAuthorized }
    var appleMusicCanPlayCatalogContent: Bool { canPlayCatalogContent }

    func playAppleMusic(_ reference: AppleMusicTrackReference, startAt: Double) async throws {
        authorizationStatus = MusicAuthorization.currentStatus
        guard isAuthorized else { throw AppleMusicPlaybackError.notAuthorized }
        errorMessage = nil
        isPreparing = true
        defer { isPreparing = false }

        if !didCheckSubscription {
            await refreshSubscription()
        }

        let resolution: SongResolution
        do {
            resolution = try await resolve(reference)
        } catch {
            throw AppleMusicPlaybackError.playbackFailed(Self.errorDescription(error))
        }

        let availability = AppleMusicAvailabilityPolicy.availability(
            isAuthorized: isAuthorized,
            canPlayCatalogContent: canPlayCatalogContent,
            resolvedFromCatalog: resolution.fromCatalog,
            resolvedFromLibrary: resolution.fromLibrary)
        switch availability {
        case .notAuthorized:
            throw AppleMusicPlaybackError.notAuthorized
        case .subscriptionRequired:
            throw AppleMusicPlaybackError.subscriptionRequired
        case .unavailable:
            throw AppleMusicPlaybackError.trackUnavailable
        case .playable:
            break
        }

        let song = resolution.song
        isStopping = false
        hasObservedPlaying = false
        lastKnownTime = max(0, startAt)
        currentSong = song
        player.stop()
        player.queue = ApplicationMusicPlayer.Queue(for: [song], startingAt: song)
        if startAt > 0 {
            player.playbackTime = startAt
        }

        do {
            try await player.prepareToPlay()
            try await player.play()
            refreshPlayerSnapshot()
            startProgressUpdates()
        } catch {
            let mapped: AppleMusicPlaybackError
            if !canPlayCatalogContent {
                mapped = .subscriptionRequired
            } else {
                mapped = .playbackFailed(Self.errorDescription(error))
            }
            stopAppleMusic()
            throw mapped
        }
    }

    func pauseAppleMusic() {
        player.pause()
        refreshPlayerSnapshot()
    }

    func resumeAppleMusic() async throws {
        authorizationStatus = MusicAuthorization.currentStatus
        guard isAuthorized else { throw AppleMusicPlaybackError.notAuthorized }
        do {
            try await player.play()
            refreshPlayerSnapshot()
            startProgressUpdates()
        } catch {
            let mapped: AppleMusicPlaybackError = canPlayCatalogContent
                ? .playbackFailed(Self.errorDescription(error))
                : .subscriptionRequired
            stopAppleMusic()
            throw mapped
        }
    }

    func stopAppleMusic() {
        isStopping = true
        progressTask?.cancel()
        progressTask = nil
        player.stop()
        refreshPlayerSnapshot()
        isStopping = false
        hasObservedPlaying = false
        lastKnownTime = 0
    }

    func seekAppleMusic(to seconds: Double) {
        let clamped = seconds.isFinite ? max(0, seconds) : 0
        player.playbackTime = clamped
        lastKnownTime = clamped
        refreshPlayerSnapshot()
    }

    // MARK: - Resolution

    private struct SongResolution {
        var song: Song
        var fromCatalog: Bool
        var fromLibrary: Bool
    }

    private func resolve(_ reference: AppleMusicTrackReference) async throws -> SongResolution {
        let id = MusicItemID(reference.songID)

        var catalogRequest = MusicCatalogResourceRequest<Song>(
            matching: \.id, equalTo: id)
        catalogRequest.limit = 1
        if let song = try? await catalogRequest.response().items.first {
            return SongResolution(song: song, fromCatalog: true, fromLibrary: false)
        }

        // A library-only song may not resolve through the catalog. Fetching the
        // library response is the bounded fallback; the result is still matched
        // strictly by the stored MusicItemID.
        var libraryRequest = MusicLibraryRequest<Song>()
        libraryRequest.limit = 500
        if let song = try await libraryRequest.response().items.first(where: { $0.id == id }) {
            return SongResolution(song: song, fromCatalog: false, fromLibrary: true)
        }

        throw AppleMusicPlaybackError.trackUnavailable
    }

    private static func reference(for song: Song) -> AppleMusicTrackReference {
        AppleMusicTrackReference(
            songID: song.id.rawValue,
            title: song.title,
            artistName: song.artistName,
            albumTitle: song.albumTitle,
            artworkURL: song.artwork?.url(width: 600, height: 600)?.absoluteString,
            duration: song.duration)
    }

    // MARK: - Player observation

    private func observePlayerState() {
        player.state.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.playerStateChanged() }
            }
            .store(in: &cancellables)
    }

    private func playerStateChanged() {
        let previous = playbackStatus
        refreshPlayerSnapshot()
        guard playbackStatus != previous || isPlaying else { return }
        applyPlaybackStatus()
    }

    private func applyPlaybackStatus() {
        switch playbackStatus {
        case .playing, .seekingForward, .seekingBackward:
            hasObservedPlaying = true
            AudioPlayer.shared.appleMusicPlaybackStateChanged(isPlaying: true)
        case .paused, .interrupted:
            AudioPlayer.shared.appleMusicPlaybackStateChanged(isPlaying: false)
        case .stopped:
            guard !isStopping else { return }
            if hasObservedPlaying {
                hasObservedPlaying = false
                AudioPlayer.shared.appleMusicPlaybackStateChanged(isPlaying: false)
                finishOrReportStoppedPlayback()
            }
        @unknown default:
            break
        }
    }

    private func finishOrReportStoppedPlayback() {
        let expected = currentSong?.duration ?? AudioPlayer.shared.duration
        let reachedEnd = expected <= 0 || lastKnownTime == 0 || lastKnownTime >= max(0, expected - 2)
        if reachedEnd {
            AudioPlayer.shared.appleMusicPlaybackEnded()
        } else if let row = AudioPlayer.shared.currentTrack {
            AudioPlayer.shared.failAppleMusicPlayback(
                AppleMusicPlaybackError.playbackFailed(
                    String(localized: "Apple Music stopped before the track finished.")),
                row: row)
        }
    }

    private func startProgressUpdates() {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.isPlaying {
                    let time = self.player.playbackTime
                    self.lastKnownTime = max(self.lastKnownTime, time)
                    let duration = self.currentSong?.duration ?? AudioPlayer.shared.duration
                    AudioPlayer.shared.appleMusicPlaybackProgress(
                        time: time, duration: duration)
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func refreshPlayerSnapshot() {
        playbackStatus = player.state.playbackStatus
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

    // MARK: - Helpers

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func errorDescription(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private static func browseError(_ error: Error) -> String {
        String(localized: "Apple Music couldn't load your library. \(errorDescription(error))")
    }
}

extension AppleMusicController: AppleMusicPlaybackEngine {}
