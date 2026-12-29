import Foundation
import Testing

@testable import TonearmCore

@MainActor
@Suite struct RemoteConnectorCatalogTests {
    @Test func testCatalogListsExactlyTheSupportedRemoteConnectors() {
        #expect(RemoteConnectorCatalog.productSourceKinds == [
            .subsonic,
            .webDAV,
            .jellyfin,
            .emby,
            .plex,
            .dropbox,
            .googleDrive,
            .oneDrive,
            .pCloud,
            .box,
            .iaItem,
            .iaList,
            .iaCollection,
            .iaFavorites,
        ])
    }

    /// Field report: Yandex.Disk could never complete authorization, so it should no longer be
    /// offered as a library. The `SourceKind` case and provider stay for legacy databases, but
    /// there must be no catalog connector, no row in Libraries, and no add-menu/privacy listing.
    @Test func testYandexDiskIsNoLongerOfferedAsALibrary() {
        #expect(RemoteConnectorCatalog.all.allSatisfy { !$0.sourceKinds.contains(.yandexDisk) })
        #expect(RemoteConnectorCatalog.connector(for: .yandexDisk) == nil)
        #expect(!RemoteConnectorCatalog.proDisplayList.contains("Yandex"))
        #expect(!RemoteLibraryAccessPolicy.productSourceKinds.contains(.yandexDisk))
    }

    @Test func testArchiveConnectorsAreLastInAddRemoteLibraryPickerOrder() {
        #expect(Array(RemoteConnectorCatalog.all.map(\.id).suffix(2)) == [
            "iaPublicList",
            "iaPrivateList",
        ])
    }

    @Test func testEveryRemoteSourceKindResolvesToAConnector() {
        // `.jamendoGenre` deliberately has no connector: the "Jamendo
        // genres" onboarding/Add-Library entry was removed (Jamendo's real
        // API has no personal/private-collection concept to build an
        // "add your own login" path on top of, and a dedicated genre-browse
        // connector for one public CC catalog wasn't judged worth the
        // onboarding real estate). The underlying provider/source kind is
        // left in place, unreachable, for any library that already has one.
        //
        // `.podcast` also has no connector: Apple Podcasts is discovered
        // through Find's catalog pill and followed shows live in My Music,
        // so it must never appear in the Libraries add-a-server list.
        //
        // `.yandexDisk` is also retained only for legacy databases: the
        // field-tested account could never authorize, so its catalog
        // connector was removed (see `testYandexDiskIsNoLongerOfferedAsALibrary`).
        for kind in SourceKind.allCases
            where kind != .local && kind != .jamendoGenre && kind != .podcast
                && kind != .yandexDisk && kind != .smb && kind != .appleMusic {
            #expect(
                !RemoteConnectorCatalog.connectors(for: kind).isEmpty,
                "Missing connector for \(kind.rawValue)"
            )
        }
    }

    /// SMB was removed from the product because it depends on iOS Files'
    /// insecure share handling. The source kind stays decodable for legacy
    /// databases, but it must never appear as an addable/connector option.
    @Test func testSMBIsNoLongerOfferedAsALibrary() {
        #expect(RemoteConnectorCatalog.all.allSatisfy { !$0.sourceKinds.contains(.smb) })
        #expect(RemoteConnectorCatalog.connector(for: .smb) == nil)
        #expect(!RemoteConnectorCatalog.proDisplayList.contains("SMB"))
        #expect(!RemoteLibraryAccessPolicy.productSourceKinds.contains(.smb))
    }

    @Test func testPublicArchiveConnectorServesEveryArchiveSourceKind() {
        #expect(
            RemoteConnectorCatalog.connector(byID: "iaPublicList")?.sourceKinds ==
            [.iaItem, .iaList, .iaCollection, .iaFavorites]
        )
    }

    @Test func testTierSplitMatchesSupportPlan() {
        let guided = Set(RemoteConnectorCatalog.all.filter { $0.tier == .guided }.flatMap(\.sourceKinds))
        let advanced = Set(RemoteConnectorCatalog.all.filter { $0.tier == .advanced }.flatMap(\.sourceKinds))

        #expect(guided == Set([.dropbox, .googleDrive, .oneDrive, .pCloud, .box, .subsonic, .webDAV, .jellyfin, .emby, .iaItem, .iaList, .iaCollection, .iaFavorites]))
        #expect(advanced == Set([.plex]))
    }

    @Test func testEveryConnectorHasGuideContent() {
        for connector in RemoteConnectorCatalog.all {
            #expect(!connector.guide.title.isEmpty, "\(connector.title) guide needs a title")
            #expect(connector.guide.sections.map(\.title) == [
                "Prerequisites",
                "Setup",
                "Troubleshooting",
                "Privacy",
            ])
            #expect(connector.guide.sections.allSatisfy { !$0.body.isEmpty })
        }
    }

    @Test func testReadmeRemoteConnectorSectionListsEveryConnector() throws {
        let testURL = URL(fileURLWithPath: #filePath)
        let readmeURL = testURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("README.md")
        let readme = try String(contentsOf: readmeURL, encoding: .utf8)

        for connector in RemoteConnectorCatalog.all {
            #expect(readme.contains(connector.proDisplayName), "\(connector.proDisplayName) missing from README")
        }
    }

    /// Box only lets an app download files if it also asks for write access, so its consent page says
    /// "read and write". Promising read-only there contradicts what the user is about to approve.
    @Test func testBoxSaysItAsksForReadAndWriteAccess() throws {
        let box = try #require(RemoteConnectorCatalog.connector(byID: "box"))
        #expect(!box.signInAccessNote.contains("read-only"))
        #expect(box.signInAccessNote.contains("read and write access"))
        #expect(box.signInAccessNote.contains("never changes your files"))
        let setup = try #require(box.guide.sections.first { $0.title == "Setup" })
        #expect(setup.body.contains("read and write access"))
    }

    @Test func testReadOnlyDrivesStillSaySo() throws {
        for id in ["dropbox", "googleDrive", "oneDrive", "pCloud"] {
            let drive = try #require(RemoteConnectorCatalog.connector(byID: id))
            #expect(drive.signInAccessNote == "Platterhead requests read-only access for browsing and streaming.")
        }
    }

    @Test func testAddSheetShowsTheConnectorsOwnAccessNote() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sheet = try String(contentsOf: root.appendingPathComponent("Sources/Features/Ingest/AddServerSheet.swift"), encoding: .utf8)
        #expect(sheet.contains("Text(connector.signInAccessNote)"))
        #expect(!sheet.contains("requests read-only access"))
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let row = try #require(readme.split(separator: "\n").first { $0.hasPrefix("| Box |") })
        #expect(!row.contains("read-only"))
    }
}
