import Testing
@testable import TonearmCore

/// Commit 0.4 removes the last purchase gate — `ProFeature.remoteLibraries`
/// (FR-LIB-7). Remote libraries are free for everyone, and
/// `RemoteLibraryAccessPolicy` no longer makes a purchase decision at all; it
/// only classifies. These tests pin that classification so every one of the ten
/// providers keeps a real code path and the free flip cannot silently drop one.
@Suite struct RemoteLibraryFreeTierTests {

    @Test func testEveryNonLocalSourceKindIsClassifiedAsRemoteLibrary() {
        // `.jamendoGenre` deliberately opted out of the catalog (see
        // RemoteConnectorCatalogTests.testEveryRemoteSourceKindResolvesToAConnector
        // for why) — it's no longer a reachable remote-library connector.
        // `.podcast` is a remote provider and source kind, but it is
        // intentionally not a RemoteConnector: discovery lives in Find's
        // Podcasts pill and the followed-show library lives in My Music,
        // never in the Libraries add-a-server list.
        // `.yandexDisk` is retained only for legacy databases; its catalog
        // connector was removed after repeated authorization failures.
        for kind in SourceKind.allCases
            where kind != .jamendoGenre && kind != .podcast
                && kind != .yandexDisk && kind != .smb && kind != .appleMusic {
            #expect(
                RemoteLibraryAccessPolicy.isRemoteLibrary(kind) ==
                (kind != .local),
                "\(kind)"
            )
        }
    }

    @Test func testEveryCatalogProviderIsAReachableRemoteLibraryKind() {
        let catalogKinds = Set(RemoteLibraryAccessPolicy.productSourceKinds)
        for kind in SourceKind.allCases
            where kind != .local && kind != .jamendoGenre && kind != .podcast
                && kind != .yandexDisk && kind != .smb && kind != .appleMusic {
            #expect(catalogKinds.contains(kind),
                          "\(kind) must resolve to a remote-library connector")
        }
    }

    @Test func testEveryCatalogKindHasAnAppProviderPath() {
        for kind in RemoteLibraryAccessPolicy.productSourceKinds {
            #expect(RemoteLibraryProviderFactory.supports(kind), "\(kind)")
        }
    }
}
