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

        let jamendoIDs = await seedScreenshotJamendoTracks()
        let localIDs = await seedRealScreenshotTrack()
        await reload()
        let jamendoRows = allTracks.filter {
            $0.track.id.map(jamendoIDs.contains) ?? false
        }
        let localRows = allTracks.filter {
            $0.track.id.map(localIDs.contains) ?? false
        }
        let seededRows = localRows + jamendoRows
        if seededRows.isEmpty {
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
            for row in seededRows {
                guard let id = row.track.id else { continue }
                let duration = max(0, row.track.durationSec ?? 0)
                for _ in 0..<5 {
                    try? await store.recordPlay(trackId: id, listenedSeconds: duration)
                }
            }
            for row in seededRows.prefix(2) {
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
        let queue = localRows + jamendoRows + builtIn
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

    /// One real recording injected into the DEBUG screenshot build. The
    /// fixtures are documented in `Tests/Fixtures/SCREENSHOT-MUSIC.md`; they
    /// are copied into the app bundle by the screenshot script and are never
    /// app-target resources.
    private struct BundledScreenshotTrack {
        let resource: String
        let artResource: String?
        let trackTitle: String
        let trackArtist: String
        let trackAlbum: String
        let duration: TimeInterval
    }

    /// Language-matched public-domain recordings. German screenshots get a
    /// small, deterministic 78 rpm library so the queue, My Music and Now
    /// Playing all show German titles without depending on a live Jamendo
    /// request (whose language index and quota are both unreliable).
    private func bundledScreenshotTracks(for language: String) -> [BundledScreenshotTrack] {
        switch language {
        case "de":
            return [
                .init(resource: "screenshot-music-de-allerseelen",
                      artResource: "screenshot-art-de-allerseelen",
                      trackTitle: "Allerseelen", trackArtist: "Rita Fornia",
                      trackAlbum: "Victor 78 rpm · 1912", duration: 22),
                .init(resource: "screenshot-music-de-des-maedchens-klage",
                      artResource: "screenshot-art-de-des-maedchens-klage",
                      trackTitle: "Des Mädchens Klage", trackArtist: "Frida Bennèche",
                      trackAlbum: "Victor 78 rpm · 1916", duration: 22),
                .init(resource: "screenshot-music-de-der-verliebte-seemann",
                      artResource: "screenshot-art-de-der-verliebte-seemann",
                      trackTitle: "Der verliebte Seemann", trackArtist: "Karl Koch",
                      trackAlbum: "Victor 78 rpm · 1923", duration: 22),
                .init(resource: "screenshot-music-de-es-hat-nicht-sollen-sein",
                      artResource: "screenshot-art-de-es-hat-nicht-sollen-sein",
                      trackTitle: "Es hat nicht sollen sein", trackArtist: "Carl Bernhart",
                      trackAlbum: "Victor 78 rpm · 1901", duration: 22),
                .init(resource: "screenshot-music-de-freiheit-die-ich-meine",
                      artResource: "screenshot-art-de-freiheit-die-ich-meine",
                      trackTitle: "Freiheit die ich meine", trackArtist: "Karl Groos",
                      trackAlbum: "Victor 78 rpm · 1908", duration: 22),
                .init(resource: "screenshot-music-de-geh-n-wir-mal-rueber-zum-schmitt",
                      artResource: "screenshot-art-de-geh-n-wir-mal-rueber-zum-schmitt",
                      trackTitle: "Geh'n wir mal Rueber zum Schmitt", trackArtist: "Paul Nelva",
                      trackAlbum: "Victor 78 rpm · 1923", duration: 22),
                .init(resource: "screenshot-music-de-im-gruenen-steierland",
                      artResource: "screenshot-art-de-im-gruenen-steierland",
                      trackTitle: "Im grünen Steierland", trackArtist: "Josef Pircher",
                      trackAlbum: "Victor 78 rpm · 1922", duration: 22),
                .init(resource: "screenshot-music-de-in-meiner-heimat",
                      artResource: "screenshot-art-de-in-meiner-heimat",
                      trackTitle: "In meiner Heimat", trackArtist: "Max Bloch",
                      trackAlbum: "Victor 78 rpm · 1921", duration: 22),
                .init(resource: "screenshot-music-de-mir-is-alles-eins",
                      artResource: "screenshot-art-de-mir-is-alles-eins",
                      trackTitle: "Mir is alles eins", trackArtist: "Karl Kreisel",
                      trackAlbum: "Victor 78 rpm · 1922", duration: 22),
                .init(resource: "screenshot-music-de-das-wandern",
                      artResource: "screenshot-art-de-das-wandern",
                      trackTitle: "Das Wandern", trackArtist: "Karl Jörn",
                      trackAlbum: "Victor 78 rpm · 1915", duration: 22),
                .init(resource: "screenshot-music-de-still-wie-die-nacht",
                      artResource: "screenshot-art-de-still-wie-die-nacht",
                      trackTitle: "Still wie die Nacht", trackArtist: "Ernestine Schumann-Heink",
                      trackAlbum: "Victor 78 rpm · 1921", duration: 22),
                .init(resource: "screenshot-music-de-treue-liebe",
                      artResource: "screenshot-art-de-treue-liebe",
                      trackTitle: "Treue Liebe", trackArtist: "Alma Gluck",
                      trackAlbum: "Victor 78 rpm · 1915", duration: 22),
            ]
        default:
            return []
        }
    }

    /// Adds real local managed copies for the App Store captures. The local
    /// file keeps playback deterministic; a live Jamendo stream can still be
    /// resolving when the screenshot fires. Returns every seeded track so the
    /// deterministic queue and listening history can include them.
    private func seedRealScreenshotTrack() async -> [Int64] {
        let language = ScreenshotAutomation.screenshotLanguage ?? "en"
        let bundled = bundledScreenshotTracks(for: language)
        if !bundled.isEmpty {
            var seeded: [Int64] = []
            for fixture in bundled {
                if let id = await seedBundledScreenshotTrack(fixture) {
                    seeded.append(id)
                }
            }
            if !seeded.isEmpty { return seeded }
        }
        if language != "en", let id = await seedLanguageScreenshotTrack(language: language) {
            return [id]
        }
        guard let bundled = Bundle.main.url(
            forResource: "real-music-watch-fixture", withExtension: "m4a") else { return [] }
        // App Store captures must show real artwork, not the keyword-art
        // placeholder. Use the public-domain 1914 sheet-music cover for this
        // exact recording, copied into the bundle by the screenshot script;
        // the keyword image remains a last-resort fallback for local runs
        // that do not stage the fixture.
        let artData = Bundle.main.url(
            forResource: "screenshot-art-en-st-louis-blues", withExtension: "jpg")
            .flatMap { try? Data(contentsOf: $0) }
            ?? Bundle.main.url(
                forResource: "night", withExtension: "jpg", subdirectory: "ArtworkKeywords")
                .flatMap { try? Data(contentsOf: $0) }
        let id = await seedLocalScreenshotTrack(
            audioURL: bundled,
            relPath: "ScreenshotMusic/st-louis-blues.m4a",
            artData: artData,
            sourceTitle: "Public Domain Recordings",
            albumTitle: "St. Louis Blues",
            trackArtist: "Handy's Memphis Blues Band",
            trackTitle: "St. Louis Blues",
            year: 1922,
            duration: 18,
            codec: "AAC")
        return id.map { [$0] } ?? []
    }

    private func seedBundledScreenshotTrack(
        _ fixture: BundledScreenshotTrack
    ) async -> Int64? {
        guard let audioURL = Bundle.main.url(
            forResource: fixture.resource, withExtension: "m4a") else { return nil }
        let artData = fixture.artResource.flatMap {
            Bundle.main.url(forResource: $0, withExtension: "jpg")
                .flatMap { try? Data(contentsOf: $0) }
        }
        return await seedLocalScreenshotTrack(
            audioURL: audioURL,
            relPath: "ScreenshotMusic/\(fixture.resource).m4a",
            artData: artData,
            sourceTitle: "National Jukebox — Public Domain",
            albumTitle: fixture.trackAlbum,
            trackArtist: fixture.trackArtist,
            trackTitle: fixture.trackTitle,
            year: nil,
            duration: fixture.duration,
            codec: "AAC")
    }

    private func seedLocalScreenshotTrack(
        audioURL: URL,
        relPath: String,
        artData: Data?,
        sourceTitle: String,
        albumTitle: String,
        trackArtist: String,
        trackTitle: String,
        year: Int?,
        duration: TimeInterval,
        codec: String
    ) async -> Int64? {
        let fm = FileManager.default
        guard let appSupport = try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true) else { return nil }
        let destination = appSupport.appendingPathComponent(relPath)
        try? fm.createDirectory(at: destination.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        if !fm.fileExists(atPath: destination.path) {
            try? fm.copyItem(at: audioURL, to: destination)
        }

        let source: Source
        if let existing = (try? await store.allSources())?.first(where: {
            $0.title == sourceTitle
        }) {
            source = existing
        } else if let inserted = try? await store.insertSource(Source(
            id: nil, kind: .local, iaIdentifier: nil, originalURL: nil,
            title: sourceTitle, addedAt: Date(), lastResolvedAt: Date(),
            followUpdates: false, licenseText: "Public domain", memberCapHit: false)) {
            source = inserted
        } else {
            return nil
        }
        guard let sourceID = source.id,
              let album = try? await store.insertAlbum(Album(
                  id: nil, sourceId: sourceID, title: albumTitle,
                  artist: trackArtist, year: year, artworkId: nil)),
              let albumID = album.id,
              let track = try? await store.insertTrack(Track(
                  id: nil, albumId: albumID, sourceId: sourceID, title: trackTitle,
                  trackNo: 1, discNo: 1, durationSec: duration, codec: codec,
                  sampleRate: 44_100, bitDepthOrBitrate: "128 kbps",
                  sortKey: trackTitle.lowercased())),
              let trackID = track.id else { return nil }
        _ = try? await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .managedCopy, bookmark: nil,
            relPath: relPath, remoteURL: nil, altRemoteURL: nil,
            sizeBytes: nil, unsupportedReason: nil))
        if let artData,
           let artworkID = await ArtworkStore.shared.store(artData) {
            try? await store.setCustomArtwork(trackId: trackID, artworkId: artworkID)
        }
        return trackID
    }

    /// Downloads one real Jamendo track whose lyrics match the screenshot
    /// language and stores it as a local managed copy. This gives a language
    /// without a bundled fixture (for example French or Japanese) a track in
    /// that language, while keeping playback deterministic.
    private func seedLanguageScreenshotTrack(language: String) async -> Int64? {
        let api = JamendoAPI(clientID: JamendoAppConfig.clientID)
        guard !api.clientID.isEmpty,
              let candidates = try? await api.tracks(language: language, limit: 20),
              let remote = candidates.first(where: {
                  $0.audio != nil && !$0.name.isEmpty && $0.albumImage?.isEmpty == false
              }) ?? candidates.first(where: { $0.audio != nil && !$0.name.isEmpty }),
              let audioString = remote.audio,
              let audioURL = URL(string: audioString) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: audioURL),
              let http = response as? HTTPURLResponse,
              (200 ..< 300).contains(http.statusCode),
              !data.isEmpty else { return nil }
        let fm = FileManager.default
        guard let appSupport = try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true) else { return nil }
        let relPath = "ScreenshotMusic/\(language)-screenshot.mp3"
        let destination = appSupport.appendingPathComponent(relPath)
        try? fm.createDirectory(at: destination.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        do { try data.write(to: destination, options: .atomic) } catch { return nil }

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
            let trackID = track.id else { return nil }
        _ = try? await store.insertAsset(Asset(
            id: nil, trackId: trackID, kind: .managedCopy, bookmark: nil,
            relPath: relPath, remoteURL: nil, altRemoteURL: nil,
            sizeBytes: Int64(data.count), unsupportedReason: nil))

        if let artString = remote.albumImage,
           let artURL = URL(string: artString),
           let art = try? await URLSession.shared.data(from: artURL),
           let artworkID = await ArtworkStore.shared.store(art.0) {
            try? await store.setCustomArtwork(trackId: trackID, artworkId: artworkID)
        }
        return trackID
    }

    /// Adds a handful of real Jamendo tracks to the screenshot library. This
    /// runs only in DEBUG screenshot mode and prefers tracks whose lyrics match
    /// the capture language, so the queue and My Music are language-appropriate
    /// too. It falls back to the global chart when the language filter is empty.
    private func seedScreenshotJamendoTracks() async -> [Int64] {
        let api = JamendoAPI(clientID: JamendoAppConfig.clientID)
        guard !api.clientID.isEmpty else { return [] }
        let language = ScreenshotAutomation.screenshotLanguage ?? "en"
        // German captures use the bundled public-domain 78 rpm library below;
        // keeping the live chart out avoids English rows in My Music and the
        // queue when Jamendo's language index is empty.
        if language == "de" { return [] }
        var chart = (try? await api.tracks(language: language, limit: 20)) ?? []
        if chart.isEmpty {
            chart = (try? await api.chartTracks(limit: 20)) ?? []
        }
        // Prefer rows Jamendo itself gives a cover for: App Store captures
        // should show real album art for every seeded row, not the keyword
        // placeholder used when a provider has no artwork.
        let withArtwork = chart.filter { $0.albumImage?.isEmpty == false }
        if !withArtwork.isEmpty { chart = withArtwork }
        let nodes = JamendoGenreProvider.nodes(from: chart)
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
