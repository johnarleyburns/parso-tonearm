import Foundation
import Testing

@testable import TonearmCore

/// Search results come first; libraries that could not be searched become one quiet line that
/// opens a list with a single fix per library.
@Suite struct RemoteSearchStatusTests {
    private func source(_ id: Int64, _ kind: SourceKind, _ title: String, url: String? = nil) -> Source {
        Source(id: id, kind: kind, iaIdentifier: nil, originalURL: url, title: title,
               addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
               licenseText: nil, memberCapHit: false)
    }

    @Test func testReportListsFailuresFirstAndKeepsSearchedLibraries() {
        let plex = source(1, .plex, "Home Plex")
        let navidrome = source(2, .subsonic, "Navidrome")
        let report = RemoteSearchReport(entries: [
            .init(source: navidrome, status: .searched(results: 3, signedInAgain: false)),
            .init(source: plex, status: .failed(
                RemoteSearchFailure(source: plex, error: RemoteHTTPError(statusCode: 401)))),
        ])
        #expect(report.entries.map(\.source.title) == ["Home Plex", "Navidrome"])
        #expect(report.failureCount == 1)
        #expect(report.needsNotice)
    }

    @Test func testACleanSearchShowsNoNotice() {
        let clean = RemoteSearchReport(entries: [
            .init(source: source(1, .plex, "Plex"), status: .searched(results: 0, signedInAgain: false)),
        ])
        #expect(!clean.needsNotice)
        #expect(!RemoteSearchReport().needsNotice)
    }

    @Test func testAnAutomaticSignInIsStillReported() {
        let renewed = RemoteSearchReport(entries: [
            .init(source: source(1, .jellyfin, "Demo"), status: .searched(results: 2, signedInAgain: true)),
        ])
        #expect(renewed.failureCount == 0)
        #expect(renewed.needsNotice)
    }

    @Test func testEachFailureOffersTheOneFixThatFits() {
        func fix(_ source: Source, _ error: any Error) -> RemoteSearchFix {
            RemoteSearchFix(for: source, reason: RemoteSearchFailure(source: source, error: error).reason)
        }
        let rejected = RemoteHTTPError(statusCode: 401)
        #expect(fix(source(1, .plex, "P"), rejected) == .reconnect)
        #expect(fix(source(1, .jellyfin, "J", url: "https://media.example.com"), rejected) == .signInAgain)
        #expect(fix(source(1, .subsonic, "S"), rejected) == .signInAgain)
        #expect(fix(source(1, .plex, "P"), RemoteHTTPError(statusCode: 403)) == .reconnect)
        #expect(fix(source(1, .plex, "P"), URLError(.timedOut)) == .retry)
        #expect(fix(source(1, .plex, "P"), RemoteHTTPError(statusCode: 502)) == .retry)
        #expect(fix(source(1, .jellyfin, "Demo", url: "https://demo.jellyfin.org/stable"), rejected) == .retry,
                "the demo signs itself in; a password form would be wrong")
    }

    @Test func testResultsComeBeforeTheNoticeAndTheSheetOwnsTheFixes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let list = try read("Sources/Features/MyMusic/UnifiedSearchResultsView.swift")
        let rows = try #require(list.range(of: "ForEach(results)"))
        let notice = try #require(list.range(of: "RemoteSearchNotice("))
        #expect(rows.lowerBound < notice.lowerBound, "a failed library must not push results off screen")

        #expect(list.contains("RemoteSearchStatusSheet()"),
                "the list presents the sheet, so Retry clearing the notice cannot close it")

        let sheet = try read("Sources/Features/MyMusic/RemoteSearchStatusSheet.swift")
        #expect(sheet.contains("AddServerSheet(fixedConnector: connector, reconnectingSource: source)"))
        #expect(sheet.contains("runUnifiedSearch()"))

        for path in ["Sources/Features/Find/FindView.swift", "Sources/Features/MyMusic/MyMusicView.swift"] {
            #expect(try read(path).contains("report: appState.remoteSearchReport"))
        }
    }
}
