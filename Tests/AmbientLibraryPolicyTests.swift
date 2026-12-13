import Foundation
import Testing
@testable import TonearmCore

@Suite struct AmbientLibraryPolicyTests {
    private func row(_ title: String, builtIn: Bool, kind: SourceKind = .local) -> TrackRow {
        let source = Source(
            id: 1, kind: kind, iaIdentifier: nil, originalURL: nil,
            title: builtIn ? "Built-in Sounds" : "Music", addedAt: Date(),
            lastResolvedAt: nil, followUpdates: false, licenseText: nil,
            memberCapHit: false)
        let track = Track(
            id: Int64(title.hashValue), albumId: nil, sourceId: 1, title: title,
            trackNo: nil, discNo: nil, durationSec: 10, codec: nil,
            sampleRate: nil, bitDepthOrBitrate: nil, sortKey: title.lowercased())
        let asset = Asset(
            id: nil, trackId: 0, kind: builtIn ? .builtIn : .managedCopy,
            bookmark: nil, relPath: builtIn ? "ambient-rain" : nil,
            remoteURL: nil, altRemoteURL: nil, sizeBytes: nil,
            unsupportedReason: nil)
        return TrackRow(track: track, album: nil, source: source, asset: asset)
    }

    @Test func testAmbientRowsAreSplitFromNormalMusic() {
        let rows = [row("Ocean Waves", builtIn: true), row("Song", builtIn: false)]
        #expect(AmbientLibraryPolicy.visibleRows(rows).map(\.track.title) == ["Song"])
        #expect(AmbientLibraryPolicy.ambientRows(rows).map(\.track.title) == ["Ocean Waves"])
    }

    @Test func testPodcastEpisodesStayOutOfMusicBrowseButKeepSharedRows() {
        let song = row("Song", builtIn: false)
        let episode = row("Episode", builtIn: false, kind: .podcast)
        #expect(AmbientLibraryPolicy.isPodcast(episode))
        #expect(AmbientLibraryPolicy.musicRows([song, episode]).map(\.track.title) == ["Song"])
        #expect(AmbientLibraryPolicy.visibleRows([song, episode]).map(\.track.title) == ["Song", "Episode"])
    }

    @Test func testAmbientOnlySectionsAreDropped() {
        let ambient = row("Rainy Day", builtIn: true)
        let music = row("Song", builtIn: false)
        let sections = LibraryBrowse.sections(for: .songs, rows: [ambient, music])
        let filtered = AmbientLibraryPolicy.visibleSections(sections)
        #expect(filtered.flatMap(\.entries).flatMap(\.rows).map(\.track.title) == ["Song"])
    }

    @Test func testMyMusicHasADedicatedAmbientScopeAndOtherTabsFilterIt() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let myMusic = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/MyMusic/MyMusicView.swift"),
            encoding: .utf8)
        #expect(myMusic.contains("case ambient = \"Ambient\""))
        #expect(myMusic.contains("mymusic.content.ambient"))
        #expect(myMusic.contains("AmbientLibraryPolicy.visibleRows(appState.recentlyPlayed)"))
        #expect(myMusic.contains("AmbientLibraryPolicy.visibleRows(appState.favoriteRows)"))
        #expect(myMusic.contains("AmbientPlaylistView(showsBackButton: false)"),
                "the Ambient tab hosts the animated ambient surface")

        let ambientView = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Playlists/AmbientPlaylistView.swift"),
            encoding: .utf8)
        #expect(ambientView.contains("LoopingVideoView(url: videoURL, isPlaying: true)"),
                "ambient tiles animate their bundled loops")
        #expect(!ambientView.contains(".disabled(true)"))
        #expect(ambientView.contains("AudioPlayer.shared.playAmbient(channelId: ambient.channelId)"))

        let playlists = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Playlists/PlaylistsView.swift"),
            encoding: .utf8)
        #expect(!playlists.contains("playlist.ambient"),
                "the old Ambient playlist row is replaced by the Ambient tab")
        #expect(!playlists.contains("AmbientPlaylistView()"))

        let library = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Library/LibraryView.swift"),
            encoding: .utf8)
        #expect(library.contains("AmbientLibraryPolicy.musicRows("))
        #expect(library.contains("UIDevice.current.userInterfaceIdiom == .pad"))
        #expect(library.contains("LazyVGrid"))
    }
}
