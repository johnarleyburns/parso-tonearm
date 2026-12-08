import Foundation
import Testing

@testable import TonearmCore

/// The owner's field reports, pinned as source contracts because this package
/// cannot run SwiftUI in CI:
/// - Find taps play immediately and grow the source's automatic playlist.
/// - Live Music Archive is gone; Radio & Talk and one Classical umbrella exist.
/// - Now Playing's title/artist block opens About Track.
/// - The toolbar menu is isolated from playback ticks.
@Suite struct FindPlaybackAndRadioClassicalContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testFindSurfacesPlayInsteadOfOpeningTheActionDialog() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("remoteTap: .play"))
        #expect(!find.contains("remoteTap: .actions"))

        for path in [
            "Sources/Features/Find/ArchiveCollectionsFindView.swift",
            "Sources/Features/Find/CuratedCollectionsFindView.swift",
            "Sources/Features/Find/CreativeCommonsFindView.swift",
            "Sources/Features/Find/RadioTalkFindView.swift",
        ] {
            let view = try source(path)
            #expect(!view.contains("remoteFindActionDialog"),
                    "\(path) still opens the old save/playlist dialog on tap")
            #expect(view.contains("RemoteFindActions.play"),
                    "\(path) must start playback on tap")
        }

        let actions = try source("Sources/Features/Find/RemoteFindItem.swift")
        #expect(actions.contains("addToAutomaticSourcePlaylist"))
        #expect(actions.contains("prefetchBytes: false"),
                "tap-to-play must not wait for the whole download")
    }

    @Test func testRadioAndClassicalUseOnePillEachWithTheRequestedShows() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("\"Radio & Talk\""))
        #expect(find.contains("\"Classical\""))
        #expect(find.contains("RadioTalkFindView("))
        #expect(find.contains("ClassicalFindView("))

        let radio = try source("Sources/Features/Find/RadioTalkFindView.swift")
        for show in ["Radio Ecoshock", "Michael Slate", "All Things Cage", "Art Waves"] {
            #expect(radio.contains(show), "missing \(show)")
        }
        #expect(radio.contains(".publicDomainOrAttribution"))
        #expect(radio.contains("collection:radio4all_net"))
        #expect(radio.contains("collection:artwaves"))
        #expect(radio.contains("playlistName: show.title"))

        let classical = try source("Sources/Features/Find/ClassicalFindView.swift")
        #expect(classical.contains("CuratedCollection.all"))
        #expect(classical.contains("playlistName: group.collection.collectionTitle"))
        #expect(classical.contains("matchingNodes"))
        #expect(classical.contains("localizedCaseInsensitiveContains"),
                "Classical must still find individual tracks by text")
    }

    @Test func testLiveMusicArchiveIsGoneFromEveryFindSurface() throws {
        for path in [
            "Sources/Features/Find/FindView.swift",
            "Sources/Features/Find/ArchiveCollectionsFindView.swift",
        ] {
            let view = try source(path)
            #expect(!view.contains("live-music-archive"))
            #expect(!view.contains("Live Music Archive"))
            #expect(!view.contains("etree"))
        }
    }

    @Test func testAboutTrackIsReachedFromTheNowPlayingMetadata() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        #expect(nowPlaying.contains("aboutTrack = player.currentTrack"))
        #expect(nowPlaying.contains("AboutTrackView(row: track)"))
        #expect(nowPlaying.contains("np.aboutTrack"))

        let about = try source("Sources/Features/NowPlaying/AboutTrackView.swift")
        for field in ["Album", "Artist", "Recording date", "Duration", "License", "Library", "Format"] {
            #expect(about.contains(field), "About Track is missing \(field)")
        }
        #expect(about.contains("licenseText"))
        #expect(about.contains("PlaybackDisplayPolicy.providerName"))
    }

    @Test func testNowPlayingMenuHasNoPlaybackInputsThatCouldFlash() throws {
        let nowPlaying = try source("Sources/Features/NowPlaying/NowPlayingView.swift")
        let start = try #require(nowPlaying.range(of: "private struct NowPlayingActionsMenu: View"))
        let end = try #require(nowPlaying.range(of: "extension NowPlayingActionsMenu: @MainActor Equatable"))
        let menu = nowPlaying[start.lowerBound..<end.lowerBound]
        #expect(!menu.contains("let repeatTitle"))
        #expect(!menu.contains("let phoneDownloadTitle"))
        #expect(!menu.contains("let sleepTitle"))
        #expect(menu.contains("AudioPlayer.shared"))
        #expect(menu.contains("AppState.shared"))
        #expect(nowPlaying.contains("transaction.disablesAnimations = true"))
        #expect(nowPlaying.contains("private struct NowPlayingToolbarHost: View"),
                "the toolbar itself must be isolated from the playback-observing body")
        #expect(nowPlaying.contains("extension NowPlayingToolbarHost: @MainActor Equatable"))
        #expect(nowPlaying.contains("lhs.hasArtwork == rhs.hasArtwork && lhs.version == rhs.version"),
                "playback ticks must not change the toolbar host's equality")
        #expect(!nowPlaying.contains("let repeatTitle"),
                "menu labels must be read live from shared state, not passed in per tick")
    }
}
