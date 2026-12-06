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
        await seedRealScreenshotTrack()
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

    /// Adds a small real public-domain recording as a local managed copy. The
    /// App Store Now Playing capture must show real music, and a local file is
    /// deterministic; a live Jamendo stream can still be resolving when the
    /// screenshot fires. The audio fixture is injected into the built app by
    /// `scripts/generate-app-store-screenshots.sh`.
    private func seedRealScreenshotTrack() async {
        let language = ScreenshotAutomation.screenshotLanguage ?? "en"
        if language != "en", await seedLanguageScreenshotTrack(language: language) {
            return
        }
        guard let bundled = Bundle.main.url(
            forResource: "real-music-watch-fixture", withExtension: "m4a") else { return }
        let fm = FileManager.default
        guard let appSupport = try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true) else { return }
        let directory = appSupport.appendingPathComponent("ScreenshotMusic", isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let relPath = "ScreenshotMusic/st-louis-blues.m4a"
        let destination = appSupport.appendingPathComponent(relPath)
        if !fm.fileExists(atPath: destination.path) {
            try? fm.copyItem(at: bundled, to: destination)
        }
        let sourceTitle = "Public Domain Recordings"
        let recordingTitle = "St. Louis Blues"

        guard let source = try? await store.insertSource(Source(
            id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
            title: sourceTitle, addedAt: Date(), lastResolvedAt: Date(),
            followUpdates: false, licenseText: "Public domain", memberCapHit: false)),
            let sourceID = source.id,
            let album = try? await store.insertAlbum(Album(
                id: nil, sourceId: sourceID, title: recordingTitle,
                artist: "Handy's Memphis Blues Band", year: 1922, artworkId: nil)),
            let albumID = album.id,
            let track = try? await store.insertTrack(Track(
                id: nil, albumId: albumID, sourceId: sourceID, title: recordingTitle,
                trackNo: 1, discNo: 1, durationSec: 18, codec: "AAC", sampleRate: 44_100,
                bitDepthOrBitrate: "128 kbps", sortKey: "st louis blues")),
            let trackID = track.id else { return }
        _ = try? await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .managedCopy, bookmark: nil,
            relPath: relPath, remoteURL: nil, altRemoteURL: nil,
            sizeBytes: nil, unsupportedReason: nil))

        if let artURL = Bundle.main.url(
            forResource: "night", withExtension: "jpg", subdirectory: "ArtworkKeywords"),
           let data = try? Data(contentsOf: artURL),
           let artworkID = await ArtworkStore.shared.store(data) {
            try? await store.setCustomArtwork(trackId: trackID, artworkId: artworkID)
        }
    }

    /// Downloads one real Jamendo track whose lyrics match the screenshot
    /// language and stores it as a local managed copy. This gives a German
    /// capture a German track, a French capture a French track, etc., while
    /// keeping playback deterministic (no live stream at capture time).
    private func seedLanguageScreenshotTrack(language: String) async -> Bool {
        let api = JamendoAPI(clientID: JamendoAppConfig.clientID)
        guard !api.clientID.isEmpty,
              let candidates = try? await api.tracks(language: language, limit: 20),
              let remote = candidates.first(where: { $0.audio != nil && !$0.name.isEmpty }),
              let audioString = remote.audio,
              let audioURL = URL(string: audioString),
              let response = try? await URLSession.shared.data(from: audioURL),
              let http = response.1 as? HTTPURLResponse,
              (200 ..< 300).contains(http.statusCode),
              !response.0.isEmpty else { return false }
        let fm = FileManager.default
        guard let appSupport = try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true) else { return false }
        let relPath = "ScreenshotMusic/\(language)-screenshot.mp3"
        let destination = appSupport.appendingPathComponent(relPath)
        try? fm.createDirectory(at: destination.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        do { try response.0.write(to: destination, options: .atomic) } catch { return false }

        let sourceTitle = "Jamendo — Creative Commons"
        let albumTitle = remote.albumName ?? sourceTitle
        let artist = remote.artistName ?? String(localized: "Unknown Artist")
        guard let source = try? await store.insertSource(Source(
            id: nil, kind: .jamendoGenre, iaIdentifier: "screenshot-jamendo-\(language)",
            originalURL: nil, title: sourceTitle, addedAt: Date(), lastResolvedAt: Date(),
            followUpdates: false, licenseText: remote.licenseCcurl ?? "Creative Commons",
            memberCapHit: false)),
            let sourceID = source.id,
            let album = try? await store.insertAlbum(Album(
                id: nil, sourceId: sourceID, title: albumTitle, artist: artist,
                year: nil, artworkId: nil)),
            let albumID = album.id,
            let track = try? await store.insertTrack(Track(
                id: nil, albumId: albumID, sourceId: sourceID, title: remote.name,
                trackNo: nil, discNo: nil,
                durationSec: remote.duration.map { TimeInterval($0) },
                codec: "MP3", sampleRate: 44_100, bitDepthOrBitrate: "128 kbps",
                sortKey: remote.name.lowercased())),
            let trackID = track.id else { return false }
        _ = try? await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .managedCopy, bookmark: nil,
            relPath: relPath, remoteURL: nil, altRemoteURL: nil,
            sizeBytes: Int64(response.0.count), unsupportedReason: nil))

        if let artString = remote.albumImage,
           let artURL = URL(string: artString),
           let art = try? await URLSession.shared.data(from: artURL),
           let artworkID = await ArtworkStore.shared.store(art.0) {
            try? await store.setCustomArtwork(trackId: trackID, artworkId: artworkID)
        }
        return true
    }

    /// Adds a handful of real Jamendo tracks to the screenshot library. This
    /// runs only in DEBUG screenshot mode and prefers tracks whose lyrics match
    /// the capture language, so the queue and My Music are language-appropriate
    /// too. It falls back to the global chart when the language filter is empty.
    private func seedScreenshotJamendoTracks() async -> [Int64] {
        let api = JamendoAPI(clientID: JamendoAppConfig.clientID)
        guard !api.clientID.isEmpty else { return [] }
        let language = ScreenshotAutomation.screenshotLanguage ?? "en"
        var chart = (try? await api.tracks(language: language, limit: 20)) ?? []
        var nodes = JamendoGenreProvider.nodes(from: chart)
        if nodes.isEmpty {
            chart = (try? await api.chartTracks(limit: 20)) ?? []
            nodes = JamendoGenreProvider.nodes(from: chart)
        }
        guard !chart.isEmpty, !nodes.isEmpty else { return [] }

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
