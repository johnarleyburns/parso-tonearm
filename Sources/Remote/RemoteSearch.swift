import Foundation

/// A provider-native search result. Providers return these without knowing
/// which persisted `Source` row they belong to; `AppState` attaches the source
/// when it builds the app-wide unified list.
public struct RemoteSearchHit: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case song
        case artist
        case album
        /// A cloud-drive folder, often named after an artist or album.
        case folder
    }

    /// The provider-native node identity (`track:123`, `artist:9`, `album:4`,
    /// or a provider-specific equivalent). Stable within a source.
    public var id: String
    public var kind: Kind
    public var title: String
    public var subtitle: String?
    /// The node to resolve for playback, or to browse for artist/album hits.
    public var node: RemoteNode
    public var artwork: RemoteArtwork?

    public init(id: String,
                kind: Kind,
                title: String,
                subtitle: String? = nil,
                node: RemoteNode,
                artwork: RemoteArtwork? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.node = node
        self.artwork = artwork
    }
}

/// The library kinds that participate in My Music/Find unified search. These
/// providers expose a true server-side search that covers the whole library,
/// not just the album/folder currently being browsed. pCloud and Yandex Disk
/// document no name search, WebDAV has none, and Google Drive's `drive.file`
/// permission only reaches files the user picked.
public enum RemoteSearchPolicy {
    public static let searchableSourceKinds: Set<SourceKind> = [
        .subsonic, .jellyfin, .emby, .plex,
        .box, .dropbox, .oneDrive,
    ]
}

/// One provider that could not answer a unified search. Find used to expose
/// only a count ("2 remote libraries couldn't be searched"), which was
/// impossible to act on when every connection indicator was green. This keeps
/// the source's name and the real error; `RemoteSearchFix` picks the action to offer.
public struct RemoteSearchFailure: Identifiable, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case signInRejected
        case accessDenied
        case unreachable
        case timedOut
        case offline
        case serverProblem
        case other

        init(_ error: any Error) {
            if let http = error as? RemoteHTTPError {
                switch http.statusCode {
                case 401: self = .signInRejected
                case 403: self = .accessDenied
                case 500...: self = .serverProblem
                default: self = .other
                }
                return
            }
            // Subsonic answers 200 and puts "wrong username or password" in the body.
            if case .remote(code: 40, message: _)? = error as? SubsonicAPI.Error {
                self = .signInRejected
                return
            }
            if case .refreshRequired? = error as? OAuthError {
                self = .signInRejected
                return
            }
            switch (error as? URLError)?.code {
            case .timedOut: self = .timedOut
            case .cannotConnectToHost, .cannotFindHost: self = .unreachable
            case .notConnectedToInternet, .networkConnectionLost: self = .offline
            case .userAuthenticationRequired, .userCancelledAuthentication: self = .signInRejected
            default: self = .other
            }
        }
    }

    public var sourceID: Int64?
    public var sourceTitle: String
    public var sourceKind: SourceKind
    public var reason: Reason
    public var message: String

    public var id: String {
        "\(sourceID ?? -1):\(sourceKind.rawValue):\(sourceTitle)"
    }

    public init(source: Source, error: Error) {
        sourceID = source.id
        sourceTitle = source.title
        sourceKind = source.kind

        reason = Reason(error)
        switch reason {
        case .timedOut:
            message = String(localized: "Timed out after six seconds.", bundle: .module)
        case .unreachable:
            message = String(localized: "Could not reach the server.", bundle: .module)
        case .offline:
            message = String(localized: "The network connection was lost.", bundle: .module)
        case .signInRejected where !(error is RemoteHTTPError):
            message = String(localized: "The server rejected the saved credentials.", bundle: .module)
        default:
            message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message = String(localized: "Search failed without an error message.", bundle: .module)
        }
    }
}

/// Providers that expose a server-side search API. `CloudDriveProvider` conforms
/// for every drive but throws for those without one, so `RemoteSearchPolicy`
/// decides which kinds are asked.
public protocol RemoteSearchProviding: Sendable {
    func search(query: String, limit: Int) async throws -> [RemoteSearchHit]
}

public extension RemoteSearchProviding {
    func search(query: String) async throws -> [RemoteSearchHit] {
        try await search(query: query, limit: 40)
    }
}
