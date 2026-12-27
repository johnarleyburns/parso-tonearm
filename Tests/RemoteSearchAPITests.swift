import Foundation
import Testing

@testable import TonearmCore

@Suite struct RemoteSearchAPITests {
    private func data(_ string: String) -> Data { Data(string.utf8) }
    private func query(_ request: URLRequest) -> [String: String] {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map {
            ($0.name, $0.value ?? "")
        })
    }

    @Test func testUnifiedSearchCoverageIncludesEverySearchableServerKind() {
        #expect(RemoteSearchPolicy.searchableSourceKinds
            == Set([.subsonic, .jellyfin, .emby, .plex, .box, .dropbox, .oneDrive]))
        #expect(RemoteSearchPolicy.searchableSourceKinds.contains(.plex),
                "My Music search must query the full Plex library")
    }

    @Test func testSubsonicSearch3DecodesArtistsAlbumsAndSongs() throws {
        let result = try SubsonicAPI.decodeSearch(data("""
        {
          "subsonic-response": {
            "status": "ok",
            "searchResult3": {
              "artist": [{ "id": "a1", "name": "Nova", "albumCount": 2 }],
              "album": [{ "id": "al1", "name": "Neon", "artist": "Nova", "songCount": 8 }],
              "song": [{ "id": "s1", "title": "Night Drive", "artist": "Nova",
                         "album": "Neon", "duration": 240, "suffix": "flac" }]
            }
          }
        }
        """), format: .json)

        #expect(result.artists == [SubsonicArtist(id: "a1", name: "Nova", albumCount: 2)])
        #expect(result.albums.first?.name == "Neon")
        #expect(result.songs.first?.title == "Night Drive")
        #expect(result.songs.first?.duration == 240)
    }

    @Test func testSubsonicSearch3DecodesXML() throws {
        let result = try SubsonicAPI.decodeSearch(data("""
        <subsonic-response status="ok" version="1.16.1">
          <searchResult3>
            <artist id="a1" name="Nova" albumCount="2" />
            <album id="al1" name="Neon" artist="Nova" songCount="8" />
            <song id="s1" title="Night Drive" artist="Nova" album="Neon" duration="240" />
          </searchResult3>
        </subsonic-response>
        """), format: .xml)

        #expect(result.artists.map(\.name) == ["Nova"])
        #expect(result.albums.map(\.name) == ["Neon"])
        #expect(result.songs.map(\.title) == ["Night Drive"])
    }

    @Test func testJellyfinSearchRequestUsesItemsSearchTerm() throws {
        let request = try JellyfinAPI.request(
            baseURL: try JellyfinAPI.normalizeBaseURL("https://media.example.com"),
            endpoint: .search(userID: "u1", query: "night drive", limit: 25),
            token: "token")
        #expect(request.url?.path == "/Users/u1/Items")
        let query = query(request)
        #expect(query["searchTerm"] == "night drive")
        #expect(query["Recursive"] == "true")
        #expect(query["IncludeItemTypes"] == "Audio,MusicAlbum,MusicArtist")
        #expect(query["Limit"] == "25")
    }

    @Test func testEmbySearchRequestUsesItemsSearchTerm() throws {
        let request = try EmbyAPI.request(
            baseURL: try EmbyAPI.normalizeBaseURL("https://media.example.com"),
            endpoint: .search(userID: "u1", query: "night", limit: 10),
            token: "token")
        #expect(request.url?.path == "/Users/u1/Items")
        let query = query(request)
        #expect(query["searchTerm"] == "night")
        #expect(query["IncludeItemTypes"] == "Audio,MusicAlbum,MusicArtist")
        #expect(query["Limit"] == "10")
    }

    @Test func testPlexSearchRequestAndMetadataParsing() throws {
        let request = try PlexAPI.request(
            baseURL: try PlexAPI.normalizeBaseURL("https://plex.example.com"),
            endpoint: .search(query: "night", limit: 20),
            token: "token")
        #expect(request.url?.path == "/search")
        let query = query(request)
        #expect(query["query"] == "night")
        #expect(query["type"] == "8,9,10",
                "Plex omits tracks from global search unless all three music types are requested")
        #expect(query["limit"] == "20")

        let items = try PlexAPI.decodeItems(data("""
        <MediaContainer size="3">
          <Hub title="Tracks">
            <Metadata type="track" ratingKey="300" title="Night Drive"
                      grandparentTitle="Nova" parentTitle="Neon" duration="240000" />
          </Hub>
          <Hub title="Artists">
            <Metadata type="artist" ratingKey="100" title="Nova" />
          </Hub>
          <Hub title="Albums">
            <Metadata type="album" ratingKey="200" title="Neon" />
          </Hub>
        </MediaContainer>
        """))
        #expect(items.map(\.kind) == [.track, .artist, .album])
        #expect(items.first?.title == "Night Drive")
        #expect(items.first?.durationSec == 240)
    }
}
