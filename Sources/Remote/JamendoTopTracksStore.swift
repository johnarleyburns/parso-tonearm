import Foundation

/// A cached Creative Commons chart. `isStale` means the daily refresh failed
/// and the UI is showing the previous successful chart.
public struct JamendoTopTracksSnapshot: Equatable, Sendable {
    public var tracks: [JamendoTrack]
    public var fetchedAt: Date
    public var isStale: Bool
}

/// Daily cache for Listen's Creative Commons recommendations fallback (the
/// current chart's top 10). Jamendo is fetched at most once per local calendar
/// day; later calls in the same day are disk-only.
/// A failed refresh keeps the previous chart rather than blanking the section.
public actor JamendoTopTracksStore {
    private struct Cache: Codable, Equatable {
        var tracks: [JamendoTrack]
        var fetchedAt: Date
        /// Also advances on a failed refresh, so a bad network day does not
        /// retry Jamendo every time Listen appears.
        var lastAttemptAt: Date?
    }

    public static let shared = JamendoTopTracksStore()

    private let cacheURL: URL
    private let calendar: Calendar
    private let now: @Sendable () -> Date
    private let fetchTopTracks: @Sendable () async throws -> [JamendoTrack]
    private var refreshTask: Task<JamendoTopTracksSnapshot, Error>?

    public init(
        api: JamendoAPI = JamendoAPI(clientID: JamendoAppConfig.clientID),
        cacheURL: URL = JamendoTopTracksStore.defaultCacheURL(),
        calendar: Calendar = .current,
        now: @escaping @Sendable () -> Date = Date.init,
        fetchTopTracks: (@Sendable () async throws -> [JamendoTrack])? = nil
    ) {
        self.cacheURL = cacheURL
        self.calendar = calendar
        self.now = now
        self.fetchTopTracks = fetchTopTracks ?? { try await api.topTracks(limit: 40) }
    }

    public func snapshot(forceRefresh: Bool = false) async throws -> JamendoTopTracksSnapshot {
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await self.load(forceRefresh: forceRefresh) }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func load(forceRefresh: Bool) async throws -> JamendoTopTracksSnapshot {
        let current = now()
        let cached = readCache()
        if !forceRefresh,
           let cached,
           calendar.isDate(cached.lastAttemptAt ?? cached.fetchedAt, inSameDayAs: current) {
            return JamendoTopTracksSnapshot(
                tracks: cached.tracks,
                fetchedAt: cached.fetchedAt,
                isStale: cached.lastAttemptAt.map { $0 > cached.fetchedAt } ?? false)
        }

        do {
            let tracks = try await fetchTopTracks()
            guard !tracks.isEmpty else { throw JamendoGenreError.catalogue("empty top tracks") }
            let cache = Cache(tracks: tracks, fetchedAt: current, lastAttemptAt: current)
            writeCache(cache)
            return JamendoTopTracksSnapshot(
                tracks: cache.tracks, fetchedAt: cache.fetchedAt, isStale: false)
        } catch {
            if let cached {
                writeCache(Cache(
                    tracks: cached.tracks,
                    fetchedAt: cached.fetchedAt,
                    lastAttemptAt: current))
                return JamendoTopTracksSnapshot(
                    tracks: cached.tracks, fetchedAt: cached.fetchedAt, isStale: true)
            }
            throw error
        }
    }

    private func readCache() -> Cache? {
        guard let data = try? Data(contentsOf: cacheURL),
              let cache = try? JSONDecoder().decode(Cache.self, from: data)
        else { return nil }
        return cache
    }

    private func writeCache(_ cache: Cache) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }

    public nonisolated static func defaultCacheURL() -> URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("Tonearm", isDirectory: true)
            .appendingPathComponent("jamendo-top-40.json")
    }
}
