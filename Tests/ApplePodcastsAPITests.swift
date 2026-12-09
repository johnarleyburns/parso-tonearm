import Foundation
import Testing
@testable import TonearmCore

private final class ApplePodcastsStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var statusCode = 200
    nonisolated(unsafe) static var body = ""

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: Self.statusCode,
            httpVersion: "1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Serialized because `URLProtocol` registration and the stub's recorded
/// requests are process-wide, exactly like the Jamendo API tests.
@Suite(.serialized) struct ApplePodcastsAPITests {
    private func makeAPI(country: String = "US") -> ApplePodcastsAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ApplePodcastsStubProtocol.self]
        ApplePodcastsStubProtocol.requests = []
        ApplePodcastsStubProtocol.statusCode = 200
        ApplePodcastsStubProtocol.body = ""
        return ApplePodcastsAPI(
            session: URLSession(configuration: config),
            country: country)
    }

    private func queryItems() throws -> [String: String] {
        let request = try #require(ApplePodcastsStubProtocol.requests.last)
        let url = try #require(request.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })
    }

    private static let searchJSON = #"""
    {
      "resultCount": 2,
      "results": [
        {
          "wrapperType": "track",
          "kind": "podcast",
          "collectionId": 123,
          "collectionName": "Show One",
          "artistName": "Publisher One",
          "feedUrl": "https://feeds.example.com/show-one",
          "artworkUrl600": "https://is1-ssl.mzstatic.com/image/thumb/show-one/600x600bb.jpg",
          "primaryGenreName": "Society & Culture",
          "trackCount": 42,
          "collectionViewUrl": "https://podcasts.apple.com/us/podcast/id123",
          "contentAdvisoryRating": "Explicit"
        },
        {
          "wrapperType": "track",
          "kind": "song",
          "collectionId": 99,
          "collectionName": "Not A Podcast"
        }
      ]
    }
    """#

    private static let episodesJSON = #"""
    {
      "resultCount": 6,
      "results": [
        {
          "wrapperType": "podcast",
          "collectionId": 123,
          "collectionName": "Show One"
        },
        {
          "wrapperType": "podcastEpisode",
          "kind": "podcast-episode",
          "collectionId": 123,
          "collectionName": "Show One",
          "trackId": 1002,
          "trackName": "Second Episode",
          "artistName": "Publisher One",
          "episodeUrl": "https://cdn.example.com/second.mp3",
          "episodeContentType": "audio",
          "episodeGuid": "guid-second",
          "trackTimeMillis": 1830000,
          "releaseDate": "2026-12-01T10:00:00Z",
          "description": "<p>Second <b>notes</b> &amp; more</p>",
          "artworkUrl160": "https://is1-ssl.mzstatic.com/image/thumb/second/160x160bb.jpg"
        },
        {
          "wrapperType": "podcastEpisode",
          "kind": "podcast-episode",
          "collectionId": 123,
          "trackId": 1003,
          "trackName": "Video Episode",
          "episodeContentType": "video",
          "episodeUrl": "https://cdn.example.com/video.mp4"
        },
        {
          "wrapperType": "podcastEpisode",
          "kind": "podcast-episode",
          "collectionId": 123,
          "trackId": 1004,
          "trackName": "No Public Audio",
          "episodeContentType": "audio"
        },
        {
          "wrapperType": "podcastEpisode",
          "kind": "podcast-episode",
          "collectionId": 123,
          "trackId": 1005,
          "trackName": "Insecure Enclosure",
          "episodeContentType": "audio",
          "episodeUrl": "http://cdn.example.com/insecure.mp3"
        },
        {
          "wrapperType": "podcastEpisode",
          "kind": "podcast-episode",
          "collectionId": 123,
          "trackId": 1006,
          "trackName": "Unlabeled Video File",
          "episodeFileExtension": "mp4",
          "episodeUrl": "https://cdn.example.com/unlabeled-video.mp4"
        },
        {
          "wrapperType": "podcastEpisode",
          "kind": "podcast-episode",
          "collectionId": 123,
          "trackId": 1001,
          "trackName": "First Episode",
          "artistName": "Publisher One",
          "episodeUrl": "https://cdn.example.com/first.mp3",
          "episodeContentType": "audio",
          "trackTimeMillis": 600000,
          "releaseDate": "2026-11-01T10:00:00Z",
          "description": "First notes"
        }
      ]
    }
    """#

    @Test func testSearchDecodesPublicCatalogShows() async throws {
        let api = makeAPI()
        ApplePodcastsStubProtocol.body = Self.searchJSON

        let shows = try await api.searchShows(term: "  Show One  ")

        #expect(shows.count == 1)
        let show = try #require(shows.first)
        #expect(show.id == "123")
        #expect(show.title == "Show One")
        #expect(show.publisher == "Publisher One")
        #expect(show.feedURL?.absoluteString == "https://feeds.example.com/show-one")
        #expect(show.genre == "Society & Culture")
        #expect(show.episodeCount == 42)
        #expect(show.isExplicit)
        #expect(show.artworkURL?.absoluteString.contains("600x600bb") == true)

        let query = try queryItems()
        #expect(query == [
            "media": "podcast",
            "entity": "podcast",
            "term": "Show One",
            "country": "US",
            "limit": "25",
        ])
    }

    @Test func testBlankSearchDoesNotMakeARequest() async throws {
        let api = makeAPI()
        let shows = try await api.searchShows(term: "   ")
        #expect(shows.isEmpty)
        #expect(ApplePodcastsStubProtocol.requests.isEmpty)
    }

    @Test func testEpisodesOnlyKeepPublicHTTPSAudioAndSortNewestFirst() async throws {
        let api = makeAPI()
        ApplePodcastsStubProtocol.body = Self.episodesJSON

        let episodes = try await api.episodes(showID: "123")

        #expect(episodes.map(\.title) == ["Second Episode", "First Episode"])
        #expect(episodes.map(\.id) == ["guid-second", "1001"])
        let newest = try #require(episodes.first)
        #expect(newest.showID == "123")
        #expect(newest.showTitle == "Show One")
        #expect(newest.audioURL.absoluteString == "https://cdn.example.com/second.mp3")
        #expect(newest.durationSec == 1830)
        #expect(newest.notes == "Second notes & more")
        #expect(newest.artworkURL?.absoluteString.contains("160x160bb") == true)
        #expect(!newest.isExplicit)
        #expect(episodes.allSatisfy { $0.audioURL.scheme == "https" })

        let query = try queryItems()
        #expect(query == [
            "id": "123",
            "entity": "podcastEpisode",
            "country": "US",
            "limit": "200",
        ])
    }

    @Test func testEpisodeLookupClampsLimitToAppleMaximum() async throws {
        let api = makeAPI()
        ApplePodcastsStubProtocol.body = Self.episodesJSON
        _ = try await api.episodes(showID: "123", limit: 5_000)
        let query = try queryItems()
        #expect(query["limit"] == "200")
    }

    @Test func testHTTPFailureSurfacesStatus() async throws {
        let api = makeAPI()
        ApplePodcastsStubProtocol.statusCode = 403
        ApplePodcastsStubProtocol.body = "{}"

        do {
            _ = try await api.searchShows(term: "anything")
            Issue.record("expected an ApplePodcastsError")
        } catch let error as ApplePodcastsError {
            #expect(error == .httpStatus(403))
        }
    }

    @Test func testMalformedResponseSurfacesDecodingError() async throws {
        let api = makeAPI()
        ApplePodcastsStubProtocol.body = "not json"

        do {
            _ = try await api.searchShows(term: "anything")
            Issue.record("expected an ApplePodcastsError")
        } catch let error as ApplePodcastsError {
            guard case .decoding = error else {
                Issue.record("expected .decoding, got \(error)")
                return
            }
        }
    }

    @Test func testPodcastProviderResolvesPublicEnclosure() async throws {
        let provider = ApplePodcastsProvider()
        #expect(provider.sourceKind == .podcast)

        let node = RemoteNode(
            id: "episode-1",
            title: "Episode",
            path: "https://cdn.example.com/episode.mp3",
            kind: .audio,
            sizeBytes: 4_200,
            durationSec: 600)
        let resolved = try await provider.resolve(node: node)
        #expect(resolved.url.absoluteString == "https://cdn.example.com/episode.mp3")
        #expect(resolved.supportsByteRanges)
        #expect(resolved.sizeBytes == 4_200)

        let invalid = RemoteNode(id: "bad", title: "Bad", path: "not a url", kind: .audio)
        do {
            _ = try await provider.resolve(node: invalid)
            Issue.record("expected an invalid-URL error")
        } catch is URLError {
            // Expected: node.path is not an absolute URL.
        }
    }

    @Test func testPodcastSourceFactoryIdentityAndFallbackIcon() throws {
        let source = Source(
            id: 7,
            kind: .podcast,
            iaIdentifier: "394775318",
            originalURL: "https://feeds.example.com/show",
            title: "99% Invisible",
            addedAt: Date(),
            lastResolvedAt: nil,
            followUpdates: true,
            licenseText: "Apple Podcasts catalog",
            memberCapHit: false)

        let provider = try RemoteLibraryProviderFactory.provider(for: source)
        #expect(provider is ApplePodcastsProvider)
        #expect(RemoteSourceIdentity.canonicalKey(for: source) == "podcast|id:394775318")
        #expect(source.fallbackIcon == "mic")

        let decoded = try JSONDecoder().decode(
            Source.self,
            from: JSONEncoder().encode(source))
        #expect(decoded.kind == .podcast)
        #expect(decoded.iaIdentifier == "394775318")
    }
}
