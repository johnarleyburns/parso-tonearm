import Foundation
import Testing

@testable import TonearmCore

@Suite struct RemoteLibraryOpenPolicyTests {
    private func source(_ kind: SourceKind, lastBrowsedPath: String?) -> Source {
        Source(
            id: 1,
            kind: kind,
            iaIdentifier: nil,
            originalURL: "https://media.example.com",
            title: "Library",
            addedAt: Date(),
            lastResolvedAt: Date(),
            followUpdates: false,
            licenseText: nil,
            memberCapHit: false,
            lastBrowsedPath: lastBrowsedPath)
    }

    @Test func testMusicServerLibrariesAlwaysOpenAtTheirRoot() {
        for kind in [SourceKind.subsonic, .jellyfin, .emby, .plex, .webDAV] {
            let library = source(kind, lastBrowsedPath: "album/old-album")
            #expect(RemoteLibraryOpenPolicy.opensAtRoot(kind),
                    "\(kind.rawValue) must not restore a stale deep path")
            #expect(RemoteLibraryOpenPolicy.resumedPath(for: library).isEmpty,
                    "\(kind.rawValue) must open at the library root")
        }
    }

    @Test func testFolderStyleSourcesKeepTheirResumePath() {
        let drive = source(.dropbox, lastBrowsedPath: "folder/albums")
        #expect(!RemoteLibraryOpenPolicy.opensAtRoot(.dropbox))
        #expect(RemoteLibraryOpenPolicy.resumedPath(for: drive) == "folder/albums")
    }
}
