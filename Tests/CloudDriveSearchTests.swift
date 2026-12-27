import Foundation
import Testing

@testable import TonearmCore

/// Customer request: "Is there a way for the search/find function to search the songs I have
/// connected on my box.com cloud account?" Box, Dropbox and OneDrive all search by file name
/// under the permissions the app already asks for.
///
/// Serialized because the stub's response is process-wide.
@Suite(.serialized) struct CloudDriveSearchTests {
    private func query(_ request: URLRequest) throws -> [String: String] {
        let url = try #require(request.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    private func request(_ provider: CloudDriveAPI.Provider, _ text: String, limit: Int = 24) throws -> URLRequest {
        try CloudDriveAPI.request(provider: provider, endpoint: .search(query: text, limit: limit),
                                  accessToken: "token")
    }

    @Test func testFindCoversTheCloudDrivesWithANameSearch() {
        let kinds = RemoteSearchPolicy.searchableSourceKinds
        #expect(kinds.isSuperset(of: [.box, .dropbox, .oneDrive]))
        // No documented name search (pCloud, Yandex), or only hand-picked files (Google Drive).
        #expect(kinds.isDisjoint(with: [.pCloud, .yandexDisk, .googleDrive, .webDAV]))
    }

    @Test func testBoxSearchesAudioFileNamesOnly() throws {
        let request = try request(.box, "Milkshake")
        #expect(request.url?.path == "/2.0/search")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer token")
        let query = try query(request)
        #expect(query["query"] == "milkshake")
        #expect(query["type"] == "file")
        #expect(query["content_types"] == "name")
        #expect(query["limit"] == "24")
        let extensions = Set((query["file_extensions"] ?? "").split(separator: ",").map(String.init))
        #expect(extensions == RemotePathPolicy.audioExtensions)
        #expect(query["fields"]?.contains("parent") == true)
    }

    /// Box reads uppercase AND/OR/NOT and double quotes as operators; a song title is not one.
    @Test func testBoxTreatsTheTitleAsPlainWords() throws {
        #expect(try query(request(.box, #"Rock AND "Roll""#))["query"] == "rock and roll")
    }

    @Test func testDropboxSearchesAudioFileNamesOnly() throws {
        let request = try request(.dropbox, "milkshake")
        #expect(request.url?.absoluteString == "https://api.dropboxapi.com/2/files/search_v2")
        #expect(request.httpMethod == "POST")
        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let options = try #require(body["options"] as? [String: Any])
        #expect(body["query"] as? String == "milkshake")
        #expect(options["filename_only"] as? Bool == true)
        #expect(options["file_status"] as? String == "active")
        #expect(options["max_results"] as? Int == 24)
        #expect(Set(options["file_extensions"] as? [String] ?? []) == RemotePathPolicy.audioExtensions)
    }

    @Test func testOneDriveSearchEscapesTheQueryInThePath() throws {
        let url = try #require(try request(.oneDrive, "Don't / Stop").url)
        #expect(url.absoluteString.hasPrefix(
            "https://graph.microsoft.com/v1.0/me/drive/root/search(q='Don%27%27t%20%2F%20Stop')?"),
            "\(url.absoluteString)")
        // OneDrive cannot filter by type, so ask for more than the app needs and filter here.
        #expect(try query(request(.oneDrive, "x"))["$top"] == "200")
    }

    @Test func testProvidersWithoutASearchAPIRefuse() {
        for provider in [CloudDriveAPI.Provider.pCloud, .yandexDisk, .googleDrive] {
            #expect(throws: CloudDriveAPI.Error.unsupportedProvider) { try request(provider, "x") }
        }
    }

    @Test func testBoxHitsPlayAndMatchTheSameSongAddedFromAFolder() async throws {
        let hits = try await search(.box, """
        {"total_count":2,"entries":[
          {"type":"file","id":"222","name":"Milkshake.flac","size":7890,"parent":{"type":"folder","id":"1","name":"Kids"}},
          {"type":"folder","id":"9","name":"Milkshake"}]}
        """)
        let hit = try #require(hits.first { $0.kind == .song })
        #expect(hits.filter { $0.kind == .song }.count == 1)
        #expect(hit.title == "Milkshake.flac")
        #expect(hit.subtitle == "Kids")
        // Browsing uses "file:<id>" too, which is what "Already in library" compares.
        #expect(hit.id == "file:222")
        #expect(hit.node.path == "file/222")
        #expect(hit.node.kind == .audio)
        #expect(hit.node.contentType == "audio/flac")
    }

    @Test func testDropboxHitsAreUnwrappedFromTheirMatches() async throws {
        let hits = try await search(.dropbox, """
        {"has_more":false,"matches":[{"metadata":{".tag":"metadata","metadata":
          {".tag":"file","id":"id:abc","name":"Milkshake.mp3","size":12,
           "path_lower":"/music/kids/milkshake.mp3","path_display":"/Music/Kids/Milkshake.mp3"}}}]}
        """)
        #expect(hits.map(\.title) == ["Milkshake.mp3"])
        #expect(hits.first?.subtitle == "Kids")
        #expect(hits.first?.id == "file:id:abc")
    }

    @Test func testOneDriveHitsKeepAudioAndDropEverythingElse() async throws {
        let hits = try await search(.oneDrive, """
        {"value":[
          {"id":"1","name":"Milkshake.pdf","size":3,"file":{"mimeType":"application/pdf"}},
          {"id":"2","name":"Milkshake.m4a","size":4,"file":{"mimeType":"audio/mp4"},"parentReference":{"name":"Kids"}},
          {"id":"3","name":"Milkshake","folder":{"childCount":1}}]}
        """)
        #expect(hits.map(\.id) == ["folder:3", "file:2"])
        #expect(hits.last?.subtitle == "Kids")
    }

    /// Most drives are organised as Artist/Album/song, so the artist is a folder name.
    @Test func testAnArtistsFolderIsFoundAndOpens() async throws {
        let box = try query(CloudDriveAPI.request(
            provider: .box, endpoint: .searchFolders(query: "Kelis", limit: 8), accessToken: "token"))
        #expect(box["type"] == "folder")
        #expect(box["content_types"] == "name")
        #expect(box["file_extensions"] == nil)

        let dropbox = try CloudDriveAPI.request(
            provider: .dropbox, endpoint: .searchFolders(query: "Kelis", limit: 8), accessToken: "token")
        let data = try #require(dropbox.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let options = try #require(body["options"] as? [String: Any])
        #expect(options["file_categories"] as? [String] == ["folder"])
        #expect(options["file_extensions"] == nil)
        #expect(options["filename_only"] as? Bool == true)

        let hits = try await search(.box, """
        {"entries":[{"type":"folder","id":"9","name":"Kelis","parent":{"type":"folder","id":"1","name":"Music"}},
          {"type":"file","id":"2","name":"kelis.mp3"}]}
        """)
        #expect(hits.map(\.kind) == [.folder, .song])
        #expect(hits.first?.node.path == "folder/9")
        #expect(hits.first?.node.kind == .directory)
        #expect(hits.first?.subtitle == "Music")
    }

    /// OneDrive reads song tags itself and matches them, so show why a file matched.
    @Test func testOneDriveShowsTheTagsItMatched() async throws {
        #expect(try query(request(.oneDrive, "x"))["$select"]?.contains("audio") == true)
        let hits = try await search(.oneDrive, """
        {"value":[{"id":"2","name":"01.m4a","file":{"mimeType":"audio/mp4"},"parentReference":{"name":"Kids"},
          "audio":{"title":"Milkshake","artist":"Kelis","album":"Tasty"}}]}
        """)
        #expect(hits.first?.title == "Milkshake")
        #expect(hits.first?.subtitle == "Kelis · Tasty")
        #expect(hits.first?.node.title == "01.m4a")
    }

    @Test func testAnExpiredCloudSignInAsksToSignInAgain() {
        let box = Source(id: 1, kind: .box, iaIdentifier: nil, originalURL: nil, title: "Box",
                         addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
                         licenseText: nil, memberCapHit: false)
        let failure = RemoteSearchFailure(source: box, error: OAuthError.refreshRequired)
        #expect(failure.reason == .signInRejected)
        #expect(RemoteSearchFix(for: box, reason: failure.reason) == .signInAgain)
    }

    private func search(_ provider: CloudDriveAPI.Provider, _ json: String) async throws -> [RemoteSearchHit] {
        CloudSearchStub.body = Data(json.utf8)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CloudSearchStub.self]
        let drive = CloudDriveProvider(provider: provider, accessToken: "token",
                                       session: URLSession(configuration: config))
        let searcher: any RemoteSearchProviding = drive
        return try await searcher.search(query: "milkshake", limit: 24)
    }
}

private final class CloudSearchStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                       httpVersion: "HTTP/1.1", headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}
