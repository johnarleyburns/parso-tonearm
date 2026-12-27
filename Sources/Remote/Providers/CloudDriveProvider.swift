import Foundation

/// Captures the `Location` target of a Box content-endpoint redirect without following it — so
/// resolving the real dl.boxcloud.com URL costs one declined redirect, never a downloaded body.
/// `@unchecked Sendable`: `URLSessionTaskDelegate`'s redirect callback can land on any thread: the
/// `NSLock` below is the explicit, auditable synchronization that makes shared mutable state across
/// that callback and the awaiting task safe (CLAUDE.md requires an explained escape hatch, not an
/// unexplained one).
final class BoxRedirectCapture: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _redirectedURL: URL?

    var redirectedURL: URL? {
        lock.lock()
        defer { lock.unlock() }
        return _redirectedURL
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                     willPerformHTTPRedirection response: HTTPURLResponse,
                     newRequest: URLRequest,
                     completionHandler: @escaping (URLRequest?) -> Void) {
        lock.lock()
        _redirectedURL = newRequest.url
        lock.unlock()
        completionHandler(nil)
    }
}

public struct CloudDriveServerPolicy {
    public static func credentialAccount(sourceID: Int64, provider: CloudDriveAPI.Provider) -> String {
        "\(provider.rawValue):\(sourceID)"
    }

    public static func displayName(provider: CloudDriveAPI.Provider) -> String {
        switch provider {
        case .dropbox: return "Dropbox"
        case .googleDrive: return "Google Drive"
        case .oneDrive: return "OneDrive"
        case .pCloud: return "pCloud"
        case .box: return "Box"
        case .yandexDisk: return "Yandex.Disk"
        }
    }
}

public struct CloudDriveAccess: Equatable, Sendable {
    public var accessToken: String
    public var environment: CloudDriveAPI.Environment

    public init(accessToken: String, environment: CloudDriveAPI.Environment) {
        self.accessToken = accessToken
        self.environment = environment
    }
}

public protocol CloudDriveAccessProviding: Sendable {
    func access() async throws -> CloudDriveAccess
}

public struct StaticCloudDriveAccessProvider: CloudDriveAccessProviding, Sendable {
    public var accessToken: String
    public var environment: CloudDriveAPI.Environment

    public init(accessToken: String, environment: CloudDriveAPI.Environment) {
        self.accessToken = accessToken
        self.environment = environment
    }

    public func access() async throws -> CloudDriveAccess {
        CloudDriveAccess(accessToken: accessToken, environment: environment)
    }
}

public actor OAuthCloudDriveAccessProvider: CloudDriveAccessProviding {
    private var token: OAuthToken
    private let sourceID: Int64?
    private let tokenStore: OAuthTokenStore
    private let tokenClient: OAuthTokenClient

    public init(token: OAuthToken,
                sourceID: Int64? = nil,
                tokenStore: OAuthTokenStore = OAuthTokenStore(),
                tokenClient: OAuthTokenClient = OAuthTokenClient()) {
        self.token = token
        self.sourceID = sourceID
        self.tokenStore = tokenStore
        self.tokenClient = tokenClient
    }

    public func access() async throws -> CloudDriveAccess {
        if token.isExpired {
            token = try await tokenClient.refresh(token)
            if let sourceID {
                try tokenStore.save(token, sourceID: sourceID)
            }
        }
        return CloudDriveAccess(accessToken: token.accessToken, environment: token.apiEnvironment)
    }
}

public struct CloudDriveProvider: RemoteLibraryProvider, RemoteSearchProviding {
    public var provider: CloudDriveAPI.Provider
    public var accessProvider: any CloudDriveAccessProviding
    public var session: URLSession = .shared

    public var sourceKind: SourceKind { provider.sourceKind }

    public init(provider: CloudDriveAPI.Provider,
                accessToken: String,
                session: URLSession = .shared,
                environment: CloudDriveAPI.Environment? = nil) {
        self.init(
            provider: provider,
            accessProvider: StaticCloudDriveAccessProvider(
                accessToken: accessToken,
                environment: environment ?? .production(provider: provider)
            ),
            session: session
        )
    }

    public init(provider: CloudDriveAPI.Provider,
                accessProvider: any CloudDriveAccessProviding,
                session: URLSession = .shared) {
        self.provider = provider
        self.accessProvider = accessProvider
        self.session = session
    }

    public func browse(path rawPath: String) async throws -> [RemoteNode] {
        let path = try RemotePathPolicy.normalize(rawPath)
        let containerID: String?
        switch path.segments.count {
        case 0:
            containerID = nil
        case 2 where path.segments[0] == "folder":
            containerID = path.segments[1]
        default:
            throw URLError(.badURL)
        }

        let access = try await accessProvider.access()
        let request = try CloudDriveAPI.request(
            provider: provider,
            endpoint: .list(containerID: containerID),
            accessToken: access.accessToken,
            environment: access.environment
        )
        let (data, response) = try await session.data(for: request)
        try RemoteHTTPError.validate(response)
        let page = RemotePathPolicy.cappedPage(try CloudDriveAPI.decodeListing(provider: provider, data: data))
        return page.items.compactMap(remoteNode)
    }

    public func search(query rawQuery: String, limit: Int = 40) async throws -> [RemoteSearchHit] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let access = try await accessProvider.access()
        async let folders = searchesFoldersSeparately
            ? items(for: .searchFolders(query: query, limit: Self.folderLimit), access: access) : []
        let files = try await items(for: .search(query: query, limit: limit), access: access)
        // A failed folder search must not hide the songs that were found.
        let matches = ((try? await folders) ?? []).filter { $0.kind == .folder }
            + files.filter { $0.kind == .file || !searchesFoldersSeparately }
        let hits = matches.compactMap { item -> RemoteSearchHit? in
            guard let node = remoteNode(from: item) else { return nil }
            let credit = [item.tags?.artist, item.tags?.album].compactMap { $0 }.filter { !$0.isEmpty }
            return RemoteSearchHit(
                id: node.id, kind: node.kind == .directory ? .folder : .song,
                title: item.tags?.title ?? item.name,
                subtitle: credit.isEmpty ? item.folderName : credit.joined(separator: " · "), node: node)
        }
        return Array(hits.filter { $0.kind == .folder }.prefix(Self.folderLimit))
            + Array(hits.filter { $0.kind == .song }.prefix(limit))
    }

    /// A handful is enough to spot the artist without pushing the songs off the screen.
    private static let folderLimit = 8

    private var searchesFoldersSeparately: Bool { provider == .box || provider == .dropbox }

    private func items(for endpoint: CloudDriveAPI.Endpoint, access: CloudDriveAccess) async throws -> [CloudDriveItem] {
        let request = try CloudDriveAPI.request(
            provider: provider, endpoint: endpoint,
            accessToken: access.accessToken, environment: access.environment)
        let (data, response) = try await session.data(for: request)
        try RemoteHTTPError.validate(response)
        return try CloudDriveAPI.decodeSearch(provider: provider, data: data)
    }

    public func resolve(node: RemoteNode) async throws -> ResolvedAsset {
        guard node.kind == .audio,
              let fileID = node.path.split(separator: "/").dropFirst().first.map(String.init) else {
            throw URLError(.badURL)
        }
        let decodedID = fileID.removingPercentEncoding ?? fileID
        let access = try await accessProvider.access()
        let request = try CloudDriveAPI.request(
            provider: provider,
            endpoint: .resolveFile(id: decodedID, path: nil),
            accessToken: access.accessToken,
            environment: access.environment
        )

        switch provider {
        case .googleDrive, .oneDrive:
            // Neither API redirects cross-host for its content endpoint, so handing back this
            // bearer-authed request URL directly is safe: AVPlayer/URLSession re-sends the same
            // header on every later byte-range request against the SAME host that issued it.
            guard let url = request.url else { throw URLError(.badURL) }
            return ResolvedAsset(
                url: url,
                headers: authHeaders(access.accessToken),
                supportsByteRanges: true,
                sizeBytes: node.sizeBytes
            )
        case .box:
            // Box's /2.0/files/{id}/content 302-redirects to a pre-signed, self-authenticating
            // dl.boxcloud.com URL on success — a DIFFERENT host than api.box.com. Real report:
            // "100% cached, never plays" even on a build with the Dropbox/Google Drive fix.
            // Root cause: this used to be grouped with Google Drive/OneDrive above, handing back
            // the api.box.com URL + a Box OAuth bearer header; `CachingResourceLoader` resolves
            // that redirect once, then reattaches the SAME bearer header to every later
            // byte-range request against dl.boxcloud.com — a header that CDN URL never expects
            // and can reject. Resolve the redirect once, here, and hand back the boxcloud.com
            // URL alone with no headers — the same self-contained shape Dropbox/pCloud already
            // use. `BoxRedirectCapture` declines the redirect (so no audio bytes are downloaded
            // just to resolve a URL) and reports the `Location` target instead.
            let capture = BoxRedirectCapture()
            let (_, response) = try await session.data(for: request, delegate: capture)
            if let redirectedURL = capture.redirectedURL {
                return ResolvedAsset(
                    url: redirectedURL,
                    headers: [:],
                    supportsByteRanges: true,
                    sizeBytes: node.sizeBytes
                )
            }
            // Box didn't redirect (unexpected, but not impossible) — fall back to the direct
            // response URL with the original bearer header, same as before this fix.
            guard let url = response.url ?? request.url else { throw URLError(.badURL) }
            return ResolvedAsset(
                url: url,
                headers: authHeaders(access.accessToken),
                supportsByteRanges: true,
                sizeBytes: node.sizeBytes
            )
        case .dropbox, .pCloud:
            let (data, response) = try await session.data(for: request)
            try RemoteHTTPError.validate(response)
            return try CloudDriveAPI.decodeResolvedAsset(
                provider: provider,
                data: data,
                fallbackSize: node.sizeBytes
            )
        case .yandexDisk:
            let (data, response) = try await session.data(for: request)
            try RemoteHTTPError.validate(response)
            let decoded = try CloudDriveAPI.decodeResolvedAsset(
                provider: provider,
                data: data,
                fallbackSize: node.sizeBytes
            )
            // Unlike Dropbox/pCloud's self-contained temp links, Yandex's own docs say the
            // returned href still needs the original OAuth token on the follow-up GET.
            return ResolvedAsset(
                url: decoded.url,
                headers: authHeaders(access.accessToken),
                supportsByteRanges: decoded.supportsByteRanges,
                sizeBytes: decoded.sizeBytes,
                metadata: decoded.metadata
            )
        }
    }

    public func refresh() async throws {
        _ = try await browse(path: "")
    }

    /// Best-effort stable account identity (email / provider account id) from
    /// the provider's own account endpoint. Used to persist a Source account
    /// label so detach/reattach reuses the same library instead of duplicating
    /// every track. Returns nil (browse still works) if the provider has not
    /// granted the account scope or the endpoint fails.
    public func accountLabel() async throws -> String? {
        let access = try await accessProvider.access()
        guard let request = CloudDriveAPI.accountRequest(
            provider: provider, accessToken: access.accessToken,
            environment: access.environment) else { return nil }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return CloudDriveAPI.decodeAccountLabel(provider: provider, data: data)
    }

    public static func from(source: Source,
                     credentialStore: CredentialStore = CredentialStore()) throws -> CloudDriveProvider {
        guard let sourceID = source.id,
              let provider = CloudDriveAPI.Provider(sourceKind: source.kind),
              let tokenData = try credentialStore.read(
                account: CloudDriveServerPolicy.credentialAccount(sourceID: sourceID, provider: provider)
              ) else {
            throw URLError(.userAuthenticationRequired)
        }
        if let token = try? JSONDecoder().decode(OAuthToken.self, from: tokenData) {
            return CloudDriveProvider(
                provider: provider,
                accessProvider: OAuthCloudDriveAccessProvider(
                    token: token,
                    sourceID: sourceID,
                    tokenStore: OAuthTokenStore(credentialStore: credentialStore)
                )
            )
        }
        guard let legacyToken = String(data: tokenData, encoding: .utf8) else {
            throw URLError(.userAuthenticationRequired)
        }
        return CloudDriveProvider(provider: provider, accessToken: legacyToken)
    }

    private func remoteNode(from item: CloudDriveItem) -> RemoteNode? {
        switch item.kind {
        case .folder:
            return RemoteNode(
                id: "folder:\(item.id)",
                title: item.name,
                path: "folder/\(pathComponent(item.id))",
                kind: .directory
            )
        case .file:
            guard item.isAudio else { return nil }
            return RemoteNode(
                id: "file:\(item.id)",
                title: item.name,
                path: "file/\(pathComponent(item.id))",
                kind: .audio,
                sizeBytes: item.sizeBytes,
                contentType: item.contentType
            )
        }
    }

    private func authHeaders(_ accessToken: String) -> [String: String] {
        ["Authorization": "Bearer \(accessToken)"]
    }

    private func pathComponent(_ raw: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/\\"))
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
