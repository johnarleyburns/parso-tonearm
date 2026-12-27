import Foundation

public struct JellyfinServerPolicy {
    public static func normalizeBaseURL(_ raw: String) throws -> URL {
        try JellyfinAPI.normalizeBaseURL(raw)
    }

    public static func canSubmit(url: String, username: String, password: String) -> Bool {
        (try? normalizeBaseURL(url)) != nil
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            // Jellyfin demo accounts may intentionally have no password; the
            // API request encodes the empty value as `Pw: ""`.
    }

    public static func displayName(baseURL: URL) -> String {
        baseURL.host ?? baseURL.absoluteString
    }

    public static func credentialAccount(sourceID: Int64) -> String {
        "jellyfin:\(sourceID)"
    }
}

public struct JellyfinProvider: RemoteLibraryProvider, RemoteSearchProviding {
    public var baseURL: URL
    public var userID: String
    public var accessToken: String
    public var session: URLSession = .shared
    public var client: JellyfinAPI.Client = JellyfinAPI.defaultClient

    public var sourceKind: SourceKind { .jellyfin }

    public init(baseURL: URL,
                userID: String,
                accessToken: String,
                session: URLSession = .shared,
                client: JellyfinAPI.Client = JellyfinAPI.defaultClient) {
        self.baseURL = baseURL
        self.userID = userID
        self.accessToken = accessToken
        self.session = session
        self.client = client
    }

    public func browse(path rawPath: String) async throws -> [RemoteNode] {
        let path = try RemotePathPolicy.normalize(rawPath)
        switch path.segments.count {
        case 0:
            let page = try await itemPage(for: .albumArtists(userID: userID))
            return page.items.filter { $0.type == .artist }.map { item in
                RemoteNode(
                    id: "artist:\(item.id)",
                    title: item.name,
                    path: "artist/\(pathComponent(item.id))",
                    kind: .directory
                )
            }

        case 2 where path.segments[0] == "artist":
            let page = try await itemPage(for: .albums(userID: userID, artistID: path.segments[1]))
            return page.items.filter { $0.type == .album }.map { item in
                RemoteNode(
                    id: "album:\(item.id)",
                    title: item.name,
                    path: "album/\(pathComponent(item.id))",
                    kind: .collection,
                    durationSec: item.durationSec
                )
            }

        case 2 where path.segments[0] == "album":
            let page = try await itemPage(for: .albumSongs(userID: userID, albumID: path.segments[1]))
            return page.items.filter { $0.type == .audio }.map { item in
                RemoteNode(
                    id: "track:\(item.id)",
                    title: item.name,
                    path: "track/\(pathComponent(item.id))",
                    kind: .audio,
                    sizeBytes: item.sizeBytes,
                    durationSec: item.durationSec,
                    metadata: metadata(for: item)
                )
            }

        default:
            throw URLError(.badURL)
        }
    }

    public func resolve(node: RemoteNode) async throws -> ResolvedAsset {
        guard node.kind == .audio,
              let itemID = node.path.split(separator: "/").dropFirst().first.map(String.init) else {
            throw URLError(.badURL)
        }
        let request = try JellyfinAPI.request(
            baseURL: baseURL,
            endpoint: .stream(itemID: itemID.removingPercentEncoding ?? itemID),
            token: accessToken,
            client: client
        )
        return ResolvedAsset(
            url: try requestURL(request),
            headers: authHeaders(),
            supportsByteRanges: true,
            sizeBytes: node.sizeBytes,
            metadata: node.metadata
        )
    }

    public func refresh() async throws {
        _ = try await itemPage(for: .albumArtists(userID: userID))
    }

    public func search(query rawQuery: String, limit: Int = 40) async throws -> [RemoteSearchHit] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let page = try await itemPage(for: .search(userID: userID, query: query, limit: limit))
        var hits: [RemoteSearchHit] = []
        hits.reserveCapacity(page.items.count)
        for item in page.items {
            switch item.type {
            case .audio:
                let artwork = artwork(for: item)
                hits.append(RemoteSearchHit(
                    id: "track:\(item.id)",
                    kind: .song,
                    title: item.name,
                    subtitle: [item.artists.first ?? item.albumArtist, item.album]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "),
                    node: RemoteNode(
                        id: "track:\(item.id)",
                        title: item.name,
                        path: "track/\(pathComponent(item.id))",
                        kind: .audio,
                        sizeBytes: item.sizeBytes,
                        durationSec: item.durationSec,
                        metadata: metadata(for: item)),
                    artwork: artwork))
            case .album:
                let artwork = artwork(for: item)
                hits.append(RemoteSearchHit(
                    id: "album:\(item.id)",
                    kind: .album,
                    title: item.name,
                    subtitle: [item.albumArtist, item.productionYear.map(String.init)]
                        .compactMap { $0 }
                        .joined(separator: " · "),
                    node: RemoteNode(
                        id: "album:\(item.id)",
                        title: item.name,
                        path: "album/\(pathComponent(item.id))",
                        kind: .collection,
                        durationSec: item.durationSec,
                        metadata: artwork.map { RemoteTrackMetadata(artwork: $0) }),
                    artwork: artwork))
            case .artist:
                let artwork = artwork(for: item)
                hits.append(RemoteSearchHit(
                    id: "artist:\(item.id)",
                    kind: .artist,
                    title: item.name,
                    node: RemoteNode(
                        id: "artist:\(item.id)",
                        title: item.name,
                        path: "artist/\(pathComponent(item.id))",
                        kind: .directory,
                        metadata: artwork.map { RemoteTrackMetadata(artwork: $0) }),
                    artwork: artwork))
            case .folder, .unknown:
                continue
            }
        }
        return Array(hits.prefix(limit))
    }

    public static func from(source: Source,
                     credentialStore: CredentialStore = CredentialStore()) throws -> JellyfinProvider {
        guard source.kind == .jellyfin,
              let sourceID = source.id,
              let rawURL = source.originalURL,
              let userID = source.iaIdentifier,
              let tokenData = try credentialStore.read(
                account: JellyfinServerPolicy.credentialAccount(sourceID: sourceID)
              ),
              let token = String(data: tokenData, encoding: .utf8) else {
            throw URLError(.userAuthenticationRequired)
        }
        let demo = try? JSONDecoder().decode(JellyfinDemoSession.SavedSession.self, from: tokenData)
        return JellyfinProvider(
            baseURL: try JellyfinAPI.normalizeBaseURL(rawURL),
            userID: demo?.userID ?? userID,
            accessToken: demo?.accessToken ?? token
        )
    }

    private func itemPage(for endpoint: JellyfinAPI.Endpoint) async throws -> JellyfinItemPage {
        let request = try JellyfinAPI.request(
            baseURL: baseURL,
            endpoint: endpoint,
            token: accessToken,
            client: client
        )
        let (data, response) = try await session.data(for: request)
        try RemoteHTTPError.validate(response)
        return try JellyfinAPI.decodeItems(data)
    }

    private func authHeaders() -> [String: String] {
        [
            "Authorization": JellyfinAPI.authorizationHeader(client: client, token: accessToken),
            "X-Emby-Token": accessToken,
        ]
    }

    private func requestURL(_ request: URLRequest) throws -> URL {
        guard let url = request.url else { throw URLError(.badURL) }
        return url
    }

    private func metadata(for item: JellyfinItem) -> RemoteTrackMetadata {
        RemoteTrackMetadata(
            title: item.name,
            artist: item.artists.first ?? item.albumArtist,
            album: item.album,
            albumArtist: item.albumArtist,
            trackNumber: item.indexNumber,
            discNumber: item.parentIndexNumber,
            durationSec: item.durationSec,
            codec: (item.codec ?? item.container)?.uppercased(),
            sampleRate: item.sampleRate,
            bitRateKbps: item.bitRate.map { max(1, $0 / 1000) },
            genre: nil,
            year: item.productionYear,
            artwork: artwork(for: item)
        )
    }

    private func artwork(for item: JellyfinItem) -> RemoteArtwork? {
        let artworkItemID = item.albumID ?? item.id
        let tag = item.albumPrimaryImageTag ?? item.primaryImageTag
        guard tag?.isEmpty == false || artworkItemID != item.id || item.primaryImageTag != nil else {
            return nil
        }
        let url = try? JellyfinAPI.imageURL(baseURL: baseURL, itemID: artworkItemID, tag: tag)
        return RemoteArtwork(
            id: stableArtworkID(remoteID: artworkItemID, tag: tag),
            url: url,
            headers: authHeaders()
        )
    }

    private func stableArtworkID(remoteID: String, tag: String?) -> String {
        let host = baseURL.host ?? baseURL.absoluteString
        return ["jellyfin", host, remoteID, tag].compactMap { value in
            guard let value, !value.isEmpty else { return nil }
            return value
        }.joined(separator: ":")
    }

    private func pathComponent(_ raw: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/\\"))
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
