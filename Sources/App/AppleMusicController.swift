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
    /// Latches this attempt's natural end so the 500 ms poll and MusicKit's
    /// own status changes can never advance the unified queue twice.
    private var hasReportedEnd = false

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

    /// Songs for an album. Library listings already carry their songs, and a
    /// catalog search response carries matches. A catalog album can otherwise
    /// arrive with no loaded tracks, so fetch its track relationship on demand.
    func songs(for album: MusicKit.Album) async -> [Song] {
        let title = Self.normalized(album.title)
        let known = librarySongs.filter { Self.normalized($0.albumTitle ?? "") == title }
        if !known.isEmpty { return known }
        let searched = catalogSongs.filter { Self.normalized($0.albumTitle ?? "") == title }
        if !searched.isEmpty { return searched }

        var request = MusicCatalogResourceRequest<MusicKit.Album>(
            matching: \.id, equalTo: album.id)
        request.properties = [.tracks]
        guard let full = try? await request.response().items.first,
              let tracks = full.tracks else { return [] }
        return tracks.compactMap { track in
            if case .song(let song) = track { return song }
            return nil
        }
    }

    func songs(for artist: MusicKit.Artist) -> [Song] {
        let name = Self.normalized(artist.name)
        let known = librarySongs.filter { Self.normalized($0.artistName ?? "") == name }
        if !known.isEmpty { return known }
        return catalogSongs.filter { Self.normalized($0.artistName ?? "") == name }
    }

    // MARK: - Unified queue integration

    /// Play Now from the shared Find detail sheet. The selection becomes a
    /// fresh Platterhead queue.
    @discardableResult
    func playNow(_ songs: [Song]) async -> Int {
        let references = await references(for: songs)
        let rows = await AppState.shared?.playAppleMusicTracks(references) ?? []
        return rows.count
    }

    /// Play Next from the shared Find detail sheet. The selection goes directly
    /// after the current queue item without interrupting playback.
    @discardableResult
    func playNext(_ songs: [Song]) async -> Int {
        let references = await references(for: songs)
        let rows = await AppState.shared?.playAppleMusicTracksNext(references) ?? []
        return rows.count
    }

    /// Add to Queue from the shared Find detail sheet. The selection goes to
    /// the end of the existing Platterhead queue.
    @discardableResult
    func addToQueue(_ songs: [Song]) async -> Int {
        let references = await references(for: songs)
        let rows = await AppState.shared?.addAppleMusicTracks(references) ?? []
        return rows.count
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
            resolvedFromCatalog: resolution.fromCatalog,
            resolvedFromLibrary: resolution.fromLibrary)
        switch availability {
        case .notAuthorized:
            throw AppleMusicPlaybackError.notAuthorized
        case .subscriptionRequired:
            // A library match may play even without catalog capability
            // (purchases/downloads); only the real player call can decide.
            break
        case .unavailable:
            throw AppleMusicPlaybackError.trackUnavailable
        case .playable:
            break
        }

        let song = resolution.song
        isStopping = false
        hasObservedPlaying = false
        hasReportedEnd = false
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
        hasReportedEnd = false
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

        // Library first, matched exactly by ID. Purchased tracks in the user's
        // library can play without a catalog subscription, and the library
        // song is the value MusicKit can actually authorize. A 500-item
        // library listing missed large libraries; this filter is exact.
        var libraryRequest = MusicLibraryRequest<Song>()
        libraryRequest.filter(matching: \.id, equalTo: id)
        if let song = try? await libraryRequest.response().items.first {
            return SongResolution(song: song, fromCatalog: false, fromLibrary: true)
        }

        var catalogRequest = MusicCatalogResourceRequest<Song>(
            matching: \.id, equalTo: id)
        catalogRequest.limit = 1
        if let song = try? await catalogRequest.response().items.first {
            return SongResolution(song: song, fromCatalog: true, fromLibrary: false)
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

    /// Library listings sometimes omit `Song.artwork` even though the same
    /// item has a public cover. Resolve the full item before persisting so Now
    /// Playing and the miniplayer have `asset.persistedArtworkURL`; the artwork
    /// service still has an iTunes fallback if MusicKit genuinely has none.
    private func references(for songs: [Song]) async -> [AppleMusicTrackReference] {
        var references: [AppleMusicTrackReference] = []
        // A library listing can omit artwork on every row. Cap the synchronous
        // full-item lookups so choosing a 30-track album does not wait on 30
        // requests; the artwork service's artist/album iTunes fallback covers
        // any row that still has no stored URL.
        var artworkLookups = 0
        for song in songs {
            var reference = Self.reference(for: song)
            if reference.artworkURL == nil, artworkLookups < 4 {
                artworkLookups += 1
                reference.artworkURL = await artworkURL(for: song)
            }
            references.append(reference)
        }
        return references
    }

    private func artworkURL(for song: Song) async -> String? {
        if let url = song.artwork?.url(width: 900, height: 900) {
            return url.absoluteString
        }

        var libraryRequest = MusicLibraryRequest<Song>()
        libraryRequest.filter(matching: \.id, equalTo: song.id)
        libraryRequest.limit = 1
        if let full = try? await libraryRequest.response().items.first,
           let url = full.artwork?.url(width: 900, height: 900) {
            return url.absoluteString
        }

        var catalogRequest = MusicCatalogResourceRequest<Song>(
            matching: \.id, equalTo: song.id)
        catalogRequest.limit = 1
        if let full = try? await catalogRequest.response().items.first,
           let url = full.artwork?.url(width: 900, height: 900) {
            return url.absoluteString
        }
        return nil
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
            guard !isStopping, hasObservedPlaying else { return }
            AudioPlayer.shared.appleMusicPlaybackStateChanged(isPlaying: false)
        @unknown default:
            break
        }
        evaluatePlaybackEnd()
        if playbackStatus == .stopped { hasObservedPlaying = false }
    }

    /// Standard MusicKit workaround: infer the natural end from the progress
    /// poll and the reported duration instead of waiting for a status change
    /// that may never arrive. Called from every status update and every 500 ms
    /// tick; `hasReportedEnd` makes the decision idempotent.
    private func evaluatePlaybackEnd() {
        let decision = AppleMusicEndOfTrackPolicy.decision(for: AppleMusicEndSnapshot(
            status: Self.policyStatus(for: playbackStatus),
            time: player.playbackTime,
            lastKnownTime: lastKnownTime,
            duration: resolvedDuration,
            hasObservedPlaying: hasObservedPlaying,
            hasReportedEnd: hasReportedEnd,
            isStopping: isStopping || isPreparing))
        switch decision {
        case .ignore:
            return
        case .ended:
            finishCurrentSong()
        case .stoppedEarly:
            reportStoppedBeforeEnd()
        }
    }

    private var resolvedDuration: Double {
        if let duration = currentSong?.duration, duration.isFinite, duration > 0 {
            return duration
        }
        return AudioPlayer.shared.duration
    }

    /// Advances the unified queue exactly once for this MusicKit attempt and
    /// lets `AudioPlayer` decide where playback continues (the user's manual
    /// queue first, then Keep Playing).
    private func finishCurrentSong() {
        guard !hasReportedEnd else { return }
        hasReportedEnd = true
        hasObservedPlaying = false
        AudioPlayer.shared.appleMusicPlaybackEnded()
    }

    /// A stop that is genuinely early stays a visible failure instead of a
    /// silent skip, so it is never mistaken for the end of the song.
    private func reportStoppedBeforeEnd() {
        guard !hasReportedEnd else { return }
        hasReportedEnd = true
        hasObservedPlaying = false
        guard let row = AudioPlayer.shared.currentTrack else { return }
        AudioPlayer.shared.failAppleMusicPlayback(
            AppleMusicPlaybackError.playbackFailed(
                String(localized: "Apple Music stopped before the track finished.")),
            row: row)
    }

    private static func policyStatus(
        for status: MusicPlayer.PlaybackStatus
    ) -> AppleMusicEndStatus {
        switch status {
        case .playing: return .playing
        case .paused: return .paused
        case .interrupted: return .interrupted
        case .stopped: return .stopped
        case .seekingForward: return .seekingForward
        case .seekingBackward: return .seekingBackward
        @unknown default: return .unknown
        }
    }

    private func startProgressUpdates() {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isStopping, !self.isPreparing {
                    let time = self.player.playbackTime
                    // Track the highest position even while a transient pause
                    // is reported: the last 500 ms of a song must still count
                    // as "reached the end" when MusicKit then stops.
                    if time.isFinite, time > 0 {
                        self.lastKnownTime = max(self.lastKnownTime, time)
                    }
                    if self.isPlaying {
                        AudioPlayer.shared.appleMusicPlaybackProgress(
                            time: time, duration: self.resolvedDuration)
                    }
                }
                self.evaluatePlaybackEnd()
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
