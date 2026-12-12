import Foundation
import Testing
@testable import TonearmCore

private final class JamendoStubProtocol: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var body = ""
    /// Consumed in order, one per request, for tests that need a DIFFERENT response each call
    /// (e.g. the empty-then-non-empty retry sequence) — falls back to repeating the last entry
    /// (or `body`, if this is empty) once exhausted.
    nonisolated(unsafe) static var bodySequence: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let index = Self.requests.count
        Self.requests.append(request)
        let responseBody: String
        if !Self.bodySequence.isEmpty {
            responseBody = Self.bodySequence[min(index, Self.bodySequence.count - 1)]
        } else {
            responseBody = Self.body
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(responseBody.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func trackJSON(_ id: String) -> String {
    #"{"id":"\#(id)","name":"T\#(id)","duration":100,"audio":"https://example.test/\#(id).mp3"}"#
}

private func envelope(_ ids: [String]) -> String {
    #"{"headers":{"status":"success","code":0,"error_message":""},"results":[\#(ids.map(trackJSON).joined(separator: ","))]}"#
}

private func chartEnvelope(_ ids: [String]) -> String {
    let entries = ids.enumerated().map { index, id in
        #"{"id":\#(id),"artistId":"1","position":\#(index + 1),"type":"track"}"#
    }
    return #"{"headers":{"status":"success","code":0,"error_message":"","results_count":\#(ids.count)},"results":[\#(entries.joined(separator: ","))]}"#
}

private func artistTracksEnvelope(_ ids: [String]) -> String {
    #"{"headers":{"status":"success","code":0,"error_message":"","results_count":1},"results":[{"id":"1","name":"Artist","tracks":[\#(ids.map(trackJSON).joined(separator: ","))]}]}"#
}

private func artistMusicInfoEnvelope(_ ids: [String]) -> String {
    let results = ids.map {
        #"{"id":"\#($0)","musicinfo":{"tags":["rock"]}}"#
    }.joined(separator: ",")
    return #"{"headers":{"status":"success","code":0,"error_message":"","results_count":\#(ids.count)},"results":[\#(results)]}"#
}

@MainActor
/// Serialized because `URLProtocol` registration is process-wide and
/// `JamendoStubProtocol` records each request in static storage shared by every
/// test in this suite; concurrent async tests would otherwise see each other's
/// requests and responses.
@Suite(.serialized) struct JamendoAPITests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [JamendoStubProtocol.self]
        JamendoStubProtocol.requests = []
        JamendoStubProtocol.bodySequence = []
        return URLSession(configuration: config)
    }

    private func makeAPI() -> JamendoAPI {
        JamendoAPI(clientID: "cid", session: makeSession())
    }

    private func rawQuery() throws -> String {
        let url = try #require(JamendoStubProtocol.requests.last?.url)
        return try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
    }

    @Test func testMultipleIDsUseTheWorkingArtistDetailEndpoint() async throws {
        JamendoStubProtocol.body = artistTracksEnvelope(["1884163"])
        let tracks = try await makeAPI().tracks(ids: ["1884163", "1876521", "1892244"])
        let url = try #require(JamendoStubProtocol.requests.last?.url)
        let query = try rawQuery()
        #expect(url.path.hasSuffix("/artists/tracks"), "\(url)")
        #expect(query.contains("track_id=1884163%2B1876521%2B1892244"), "\(query)")
        #expect(!query.contains("id=1884163+1876521+1892244"), "\(query)")
        #expect(!query.contains("%20"), "\(query)")
        #expect(tracks.first?.audio == "https://example.test/1884163.mp3")
    }

    @Test func testSingleIDHasNoSeparator() async throws {
        JamendoStubProtocol.body = artistTracksEnvelope(["1892244"])
        _ = try await makeAPI().tracks(ids: ["1892244"])
        let query = try rawQuery()
        #expect(query.contains("track_id=1892244"), "\(query)")
        #expect(!query.contains("%2B"), "\(query)")
        #expect(!query.contains("+"), "\(query)")
    }

    @Test func testEmptyIDsMakeNoRequest() async throws {
        let result = try await makeAPI().tracks(ids: [])
        #expect(result.isEmpty)
        #expect(JamendoStubProtocol.requests.isEmpty)
    }

    /// The playback locator must refresh through the same working endpoint;
    /// this is the path that runs before AVFoundation opens a Jamendo item.
    @Test func testLocatorRefreshGetsPlayableAudioFromArtistEndpoint() async throws {
        JamendoStubProtocol.body = artistTracksEnvelope(["42"])
        let session = makeSession()
        let resolver = JamendoLocatorResolver.configured(clientID: "cid", session: session)
        let fresh = try await resolver.refreshOnly(
            .jamendo(trackID: "42", cachedURL: nil, expiry: nil))
        #expect(fresh.url.absoluteString == "https://example.test/42.mp3")
        let url = try #require(JamendoStubProtocol.requests.last?.url)
        #expect(url.path.hasSuffix("/artists/tracks"), "\(url)")
    }

    @Test func testOtherQueryParametersArePreserved() async throws {
        // A non-empty, matching result — an empty one would now (correctly) trigger the
        // empty-lookup retry below and just slow this test down for no reason.
        JamendoStubProtocol.body = artistTracksEnvelope(["1"])
        _ = try await makeAPI().tracks(ids: ["1", "2"])
        let query = try rawQuery()
        for part in ["client_id=cid", "format=json", "limit=2",
                     "audioformat=mp32", "audiodlformat=mp32"] {
            #expect(query.contains(part), "\(part) missing from \(query)")
        }
    }

    @Test func testResponseKeepsRequestedOrderWhenSomeIDsAreMissing() async throws {
        let ids = ["10", "11", "12", "13", "14"]
        // Only three of the requested tracks come back, in reverse order.
        let available = [ids[4], ids[2], ids[0]]
        JamendoStubProtocol.body = artistTracksEnvelope(available)
        let decoded = try await makeAPI().tracks(ids: ids)
        #expect(decoded.map(\.id) == [ids[0], ids[2], ids[4]])
        #expect(decoded.first?.audio == "https://example.test/\(ids[0]).mp3")
    }

    // MARK: - tracks(ids:) empty-lookup retry

    /// Real report: "Find -> Genre" Jamendo tracks wouldn't play at all. Root cause: the
    /// play-time locator refresh (`JamendoLocatorRefresh`) calls `tracks(ids: [trackID])` with no
    /// retry of its own, and treats any failure as immediately fatal — so a single instance of
    /// this same confirmed-live upstream flake (a well-formed `success` envelope with zero
    /// matching rows) permanently failed that one play attempt.
    @Test func testEmptyIDLookupRetriesBeforeSucceeding() async throws {
        // makeAPI() resets bodySequence, so it must be set AFTER constructing the API, not before.
        let api = makeAPI()
        JamendoStubProtocol.bodySequence = [
            artistTracksEnvelope([]), artistTracksEnvelope(["42"]),
        ]
        let tracks = try await api.tracks(ids: ["42"])
        #expect(tracks.map(\.id) == ["42"])
        #expect(JamendoStubProtocol.requests.count == 2, "initial attempt + 1 retry")
    }

    /// A genuinely gone/invalid id must still resolve to an empty array (the caller decides what
    /// that means) rather than retrying forever. After the artist-detail retries, one legacy
    /// lookup gets the final word.
    @Test func testEmptyIDLookupGivesUpAfterExhaustingRetries() async throws {
        JamendoStubProtocol.body = artistTracksEnvelope([])
        let tracks = try await makeAPI().tracks(ids: ["999999"])
        #expect(tracks.isEmpty)
        #expect(JamendoStubProtocol.requests.count == 4,
                "3 artist-detail attempts + 1 legacy fallback, then stop")
    }

    /// A partial match (some requested ids came back, some didn't) is not retried — only a
    /// complete miss is treated as the transient-flake case.
    @Test func testPartiallyMatchingIDLookupIsNotRetried() async throws {
        JamendoStubProtocol.body = artistTracksEnvelope(["1"])
        let tracks = try await makeAPI().tracks(ids: ["1", "2"])
        #expect(tracks.map(\.id) == ["1"])
        #expect(JamendoStubProtocol.requests.count == 1)
    }

    // MARK: - tags(tag:offset:limit:) empty-first-page retry

    /// Real report, confirmed live against the real API: an identical `tags=dance` request
    /// returned a real, non-empty page on one attempt and then zero on the next TWO consecutive
    /// attempts moments later — a single retry isn't always enough.
    @Test func testEmptyFirstPageRetriesUpToTwiceBeforeSucceeding() async throws {
        // makeAPI() resets bodySequence, so it must be set AFTER constructing the API, not before.
        let api = makeAPI()
        JamendoStubProtocol.bodySequence = [envelope([]), envelope([]), envelope(["1"])]
        let page = try await api.tracks(tag: "dance", offset: 0, limit: 10)
        #expect(page.tracks.map(\.id) == ["1"])
        #expect(JamendoStubProtocol.requests.count == 3, "initial attempt + 2 retries")
    }

    /// A tag that's genuinely empty (not just transiently flaky) must still resolve to an empty
    /// page rather than throwing or retrying forever — exactly 3 attempts, then give up quietly.
    @Test func testEmptyFirstPageGivesUpAfterExhaustingRetries() async throws {
        JamendoStubProtocol.body = envelope([])
        let page = try await makeAPI().tracks(tag: "nonexistent-tag", offset: 0, limit: 10)
        #expect(page.tracks.isEmpty)
        #expect(JamendoStubProtocol.requests.count == 3, "initial attempt + 2 retries, then stop")
    }

    /// Only the first page gets the retry treatment — a real end of a non-empty list (offset > 0)
    /// must never be mistaken for the transient-empty-first-page flake.
    @Test func testEmptyLaterPageIsNeverRetried() async throws {
        JamendoStubProtocol.body = envelope([])
        let page = try await makeAPI().tracks(tag: "dance", offset: 50, limit: 10)
        #expect(page.tracks.isEmpty)
        #expect(JamendoStubProtocol.requests.count == 1, "no retry past the first page")
    }

    @Test func testTopTracksUsesTheTrendingChartAndResolvesDetails() async throws {
        let api = makeAPI()
        JamendoStubProtocol.bodySequence = [
            chartEnvelope((0..<40).map(String.init)),
            artistTracksEnvelope((0..<40).map(String.init)),
        ]
        let tracks = try await api.topTracks()
        let chartURL = try #require(JamendoStubProtocol.requests.first?.url)
        let chartQuery = try #require(
            URLComponents(url: chartURL, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
        for part in ["order=trending", "limit=40"] {
            #expect(chartQuery.contains(part), "\(part) missing from \(chartQuery)")
        }
        #expect(chartURL.path.hasSuffix("/charts/track"), "\(chartURL)")
        let detailURL = try #require(JamendoStubProtocol.requests.dropFirst().first?.url)
        #expect(detailURL.path.hasSuffix("/artists/tracks"), "\(detailURL)")
        #expect(tracks.count == 40)
    }

    @Test func testTopTracksRetriesATransientEmptyChart() async throws {
        let api = makeAPI()
        JamendoStubProtocol.bodySequence = [
            chartEnvelope([]), chartEnvelope(["1", "2"]), artistTracksEnvelope(["1", "2"]),
        ]
        let tracks = try await api.topTracks(limit: 2)
        #expect(tracks.map(\.id) == ["1", "2"])
        #expect(JamendoStubProtocol.requests.count == 3,
                "one empty chart attempt, one retry, then the detail lookup")
    }

    @Test func testTopTracksFallsBackToNewestReleases() async throws {
        let api = makeAPI()
        // Chart empty for all retries; the fallback newest-tracks page has rows.
        JamendoStubProtocol.bodySequence = [
            chartEnvelope([]), chartEnvelope([]), chartEnvelope([]), envelope(["1"]),
        ]
        let tracks = try await api.topTracks(limit: 1)
        let last = try #require(JamendoStubProtocol.requests.last?.url)
        #expect(tracks.map(\.id) == ["1"])
        #expect(last.absoluteString.contains("order=id_desc"))
    }

    @Test func testArtistTrackDurationStringDecodes() throws {
        let json = #"{"album_id":"1","album_name":"A","id":"2330946","name":"Broken Heart","duration":"183","audio":"https://example.test/a.mp3"}"#
        let track = try JSONDecoder().decode(JamendoTrack.self, from: Data(json.utf8))
        #expect(track.duration == 183)
        #expect(track.id == "2330946")
    }

    @Test func testJamendoMetadataDecodesHTMLEntitiesOnce() throws {
        let json = #"{"id":"1","name":"Eric Klip &amp; Alwaro","artist_name":"A &amp; B &quot;C&quot; &#39;D&#39; &lt;E&gt; F&nbsp;G","album_name":"C &amp; D","duration":100,"audio":"https://example.test/1.mp3"}"#
        let track = try JSONDecoder().decode(JamendoTrack.self, from: Data(json.utf8))
        #expect(track.name == "Eric Klip & Alwaro")
        #expect(track.artistName == "A & B \"C\" 'D' <E> F G")
        #expect(track.albumName == "C & D")
    }

    @Test func testJamendoInheritedArtistNameDecodesHTMLEntities() throws {
        let json = #"{"id":"1","name":"Track","duration":100,"audio":"https://example.test/1.mp3"}"#
        let track = try JSONDecoder().decode(JamendoTrack.self, from: Data(json.utf8))
        let inherited = track.withArtist(inheritedID: "9", name: "Eric Klip &amp; Alwaro")
        #expect(inherited.artistName == "Eric Klip & Alwaro")
    }

    @Test func testChartDetailsInheritArtistIDForGenreLookups() async throws {
        JamendoStubProtocol.body = artistTracksEnvelope(["1", "2"])
        let tracks = try await makeAPI().chartTrackDetails(ids: ["1", "2"])
        #expect(tracks.map(\.id) == ["1", "2"])
        #expect(tracks.allSatisfy { $0.artistID == "1" })
        #expect(tracks.allSatisfy { $0.artistName == "Artist" })
        let query = try rawQuery()
        #expect(query.contains("track_id=1%2B2"), "\(query)")
    }

    @Test func testChartDetailsBatchPastTheServerIDLimit() async throws {
        let api = makeAPI()
        let ids = (0..<60).map(String.init)
        JamendoStubProtocol.bodySequence = [
            artistTracksEnvelope(Array(ids[0..<50])),
            artistTracksEnvelope(Array(ids[50..<60])),
        ]
        let tracks = try await api.chartTrackDetails(ids: ids)
        #expect(tracks.map(\.id) == ids)
        #expect(JamendoStubProtocol.requests.count == 2,
                "more than 50 ids must be split into bounded batches")
    }

    @Test func testArtistGenresBatchesPastTheServerIDLimit() async throws {
        let api = makeAPI()
        let ids = (0..<60).map(String.init)
        JamendoStubProtocol.bodySequence = [
            artistMusicInfoEnvelope(Array(ids[0..<50])),
            artistMusicInfoEnvelope(Array(ids[50..<60])),
        ]
        let tags = try await api.artistGenres(ids: ids)
        #expect(tags.count == 60)
        #expect(tags.values.allSatisfy { $0 == ["rock"] })
        #expect(JamendoStubProtocol.requests.count == 2,
                "artist tag lookup must use the same bounded batches")
    }

    @Test func testArtistGenresRequestsAllIDsWithALimit() async throws {
        let body = #"{"headers":{"status":"success","code":0,"error_message":"","results_count":2},"results":[{"id":"1","musicinfo":{"tags":["electronic","house"]}},{"id":"2","musicinfo":{"tags":["rock"]}}]}"#
        JamendoStubProtocol.body = body
        let tags = try await makeAPI().artistGenres(ids: ["1", "2", "1"])
        #expect(tags["1"] == ["electronic", "house"])
        #expect(tags["2"] == ["rock"])
        let query = try rawQuery()
        #expect(query.contains("id=1%2B2") || query.contains("id=2%2B1"), "\(query)")
        #expect(query.contains("limit=2"), "\(query)")
    }

    @Test func testLanguageTracksSendTheLanguageAndReturnResults() async throws {
        JamendoStubProtocol.body = envelope(["1", "2"])
        let tracks = try await makeAPI().tracks(language: "de", limit: 5)
        let query = try rawQuery()
        #expect(query.contains("lang=de"), "\(query)")
        #expect(query.contains("limit=5"), "\(query)")
        #expect(tracks.map(\.id) == ["1", "2"])
    }

    @Test func testBrazilianPortugueseLanguageUsesTheTwoLetterCode() async throws {
        JamendoStubProtocol.body = envelope(["3"])
        _ = try await makeAPI().tracks(language: "pt-BR", limit: 3)
        let query = try rawQuery()
        #expect(query.contains("lang=pt"), "\(query)")
        #expect(!query.contains("lang=pt-br"), "\(query)")
    }

    @Test func testTopTracksRejectsAnEmptyClientID() async throws {
        JamendoStubProtocol.requests = []
        let api = JamendoAPI(clientID: "")
        do {
            _ = try await api.topTracks()
            Issue.record("an empty client id must not make a Jamendo request")
        } catch {
            #expect(error as? JamendoGenreError == .notConfigured)
        }
        #expect(JamendoStubProtocol.requests.isEmpty)
    }
}
