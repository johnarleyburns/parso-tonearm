import Foundation
import Testing

@testable import TonearmCore

@Suite struct RemoteSearchFailureTests {
    private func source(_ kind: SourceKind, title: String = "Living Room Plex") -> Source {
        Source(
            id: 7, kind: kind, iaIdentifier: nil, originalURL: nil,
            title: title, addedAt: Date(), lastResolvedAt: nil,
            followUpdates: false, licenseText: nil, memberCapHit: false)
    }

    @Test func testFailureNamesTheSourceAndOffersAConcreteFix() {
        let failure = RemoteSearchFailure(
            source: source(.plex),
            error: URLError(.timedOut))
        #expect(failure.sourceTitle == "Living Room Plex")
        #expect(failure.sourceKind == .plex)
        #expect(failure.message.contains("Timed out"))
        #expect(failure.recovery.contains("Refresh"))
        #expect(failure.recovery.contains("Plex"))
    }

    @Test func testEachSearchableServerKindGetsRelevantRecoveryCopy() {
        for kind in RemoteSearchPolicy.searchableSourceKinds {
            let failure = RemoteSearchFailure(
                source: source(kind, title: "Server"),
                error: URLError(.cannotConnectToHost))
            #expect(!failure.message.isEmpty)
            #expect(!failure.recovery.isEmpty)
            #expect(failure.recovery.contains("Libraries"))
        }
    }

    @Test func testFindShowsNamesErrorsAndFixesInsteadOfOnlyACount() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let find = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Find/FindView.swift"),
            encoding: .utf8)
        #expect(find.contains("remoteFailures: appState.remoteSearchFailures"))
        #expect(!find.contains("remoteFailureCount: appState.remoteSearchFailureCount"))

        let view = try String(
            contentsOf: root.appendingPathComponent("Sources/Features/MyMusic/UnifiedSearchResultsView.swift"),
            encoding: .utf8)
        #expect(view.contains("let remoteFailures: [RemoteSearchFailure]"))
        #expect(view.contains("failure.sourceTitle"))
        #expect(view.contains("failure.message"))
        #expect(view.contains("failure.recovery"))
        #expect(view.contains("Connected, but"))
    }
}
