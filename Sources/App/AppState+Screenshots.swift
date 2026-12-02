import Foundation
import TonearmCore

#if DEBUG
@MainActor
extension AppState {
    /// Debug-only deterministic corpus for App Store screenshots. Never
    /// compiled into Release; called only with `-PlatterheadScreenshotSeed`.
    func prepareScreenshotsIfRequested() async {
        guard ScreenshotAutomation.seedLibraryRequested else { return }
        let marker = ScreenshotAutomation.seedMarkerURL
        try? FileManager.default.removeItem(at: marker)

        var builtIn = allTracks.filter { $0.asset?.kind == .builtIn }
        if builtIn.isEmpty {
            await seedBuiltInLibraryContentIfNeeded()
            await reload()
            builtIn = allTracks.filter { $0.asset?.kind == .builtIn }
        }
        guard !builtIn.isEmpty else {
            try? Data("seeded".utf8).write(to: marker)
            return
        }

        // The bundled starter database can carry its ambient tracks without
        // artist rows; repair them from the real CC0 credits so the seeded
        // Listen shelves do not collapse everything into "Unknown Artist".
        await backfillBuiltInScreenshotArtists(builtIn)
        await reload()
        builtIn = allTracks.filter { $0.asset?.kind == .builtIn }

        let ids = builtIn.compactMap(\.track.id)

        let jamendoIDs = await seedScreenshotJamendoTracks()
        await reload()
        let jamendoRows = allTracks.filter {
            $0.track.id.map(jamendoIDs.contains) ?? false
        }
        if jamendoRows.isEmpty {
            // Offline fallback only: still give the screenshot some real
            // history rather than an empty Listen page. Online runs always
            // prefer the live Creative Commons tracks. These are simulated
            // full listens, so credit the track duration rather than a
            // zero-second legacy play.
            let durations = builtIn.compactMap { row -> (Int64, TimeInterval)? in
                guard let id = row.track.id else { return nil }
                return (id, max(0, row.track.durationSec ?? 0))
            }
            for index in 0..<10 {
                let (id, duration) = durations[index % durations.count]
                try? await store.recordPlay(trackId: id, listenedSeconds: duration)
            }
        } else {
            for row in jamendoRows {
                guard let id = row.track.id else { continue }
                let duration = max(0, row.track.durationSec ?? 0)
                for _ in 0..<5 {
                    try? await store.recordPlay(trackId: id, listenedSeconds: duration)
                }
            }
            for row in jamendoRows.prefix(2) {
                await toggleFavorite(row)
            }
        }

        if !jamendoIDs.isEmpty {
            let playlists = (try? await store.allPlaylists()) ?? []
            if !playlists.contains(where: { $0.title == "Creative Commons Picks" }) {
                _ = try? await store.createManualPlaylist(
                    title: "Creative Commons Picks",
                    trackIds: jamendoIDs)
            }
        }

        await reload()
        let queue = jamendoRows + builtIn
        AudioPlayer.shared.play(tracks: queue, startAt: 0, source: .library)
        try? await Task.sleep(for: .seconds(1))
        AudioPlayer.shared.pausePlayback()
        try? Data("seeded".utf8).write(to: marker)
    }

    /// The starter DB is built from a bundled SQLite file, so its ambient rows
    /// may predate the code that creates artist rows. Match them by title and
    /// write the real credit before recording screenshot plays.
    private func backfillBuiltInScreenshotArtists(_ rows: [TrackRow]) async {
        for row in rows {
            guard let id = row.track.id,
                  let ambient = BuiltInContentProvider.tracks.first(where: {
                      $0.title.caseInsensitiveCompare(row.track.title) == .orderedSame
                  })
            else { continue }
            _ = try? await store.updateTrackMetadata(
                trackId: id, title: row.track.title, artistName: ambient.artist)
        }
    }

    /// Adds a handful of real current Jamendo chart tracks to the screenshot
    /// library. This runs only in DEBUG screenshot mode and uses the same
    /// chart endpoint as Listen's Creative Commons Top 40.
    private func seedScreenshotJamendoTracks() async -> [Int64] {
        let api = JamendoAPI(clientID: JamendoAppConfig.clientID)
        guard !api.clientID.isEmpty else { return [] }
        let chart = (try? await api.chartTracks(limit: 20)) ?? []
        guard !chart.isEmpty else { return [] }
        let nodes = JamendoGenreProvider.nodes(from: chart)
        guard !nodes.isEmpty else { return [] }

        let source: Source
        if let existing = (try? await store.allSources())?.first(where: {
            $0.kind == .jamendoGenre && $0.iaIdentifier == "screenshot-jamendo"
        }) {
            source = existing
        } else {
            guard let inserted = try? await store.insertSource(Source(
                id: nil, kind: .jamendoGenre, iaIdentifier: "screenshot-jamendo",
                originalURL: nil, title: "Jamendo — Creative Commons",
                addedAt: Date(), lastResolvedAt: Date(), followUpdates: false,
                licenseText: "Creative Commons", memberCapHit: false)) else { return [] }
            source = inserted
        }

        let provider = JamendoGenreProvider(clientID: api.clientID)
        let result = await RemotePlaylistIngest.persist(
            nodes: nodes,
            resolve: { try await provider.resolve(node: $0) },
            source: source,
            store: store)
        return result.trackIDs
    }
}
#endif
