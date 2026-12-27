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

    @Test func testFailureNamesTheSourceAndTheRealError() {
        let failure = RemoteSearchFailure(
            source: source(.plex),
            error: URLError(.timedOut))
        #expect(failure.sourceTitle == "Living Room Plex")
        #expect(failure.sourceKind == .plex)
        #expect(failure.message.contains("Timed out"))
    }

    @Test func testEachSearchableServerKindExplainsAnUnreachableServer() {
        for kind in RemoteSearchPolicy.searchableSourceKinds {
            let failure = RemoteSearchFailure(
                source: source(kind, title: "Server"),
                error: URLError(.cannotConnectToHost))
            #expect(failure.reason == .unreachable)
            #expect(!failure.message.isEmpty)
        }
    }
}
