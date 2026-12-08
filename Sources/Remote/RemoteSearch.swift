import Foundation

/// A provider-native search result. Providers return these without knowing
/// which persisted `Source` row they belong to; `AppState` attaches the source
/// when it builds the app-wide unified list.
public struct RemoteSearchHit: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case song
        case artist
        case album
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

/// The server kinds that participate in My Music/Find unified search. These
/// providers expose a true server-side search that covers the whole library,
/// not just the album/folder currently being browsed.
public enum RemoteSearchPolicy {
    public static let searchableSourceKinds: Set<SourceKind> = [
        .subsonic, .jellyfin, .emby, .plex,
    ]
}

/// One provider that could not answer a unified search. Find used to expose
/// only a count ("2 remote libraries couldn't be searched"), which was
/// impossible to act on when every connection indicator was green. This keeps
/// the source's name, the real error, and a concrete recovery step.
public struct RemoteSearchFailure: Identifiable, Equatable, Sendable {
    public var sourceID: Int64?
    public var sourceTitle: String
    public var sourceKind: SourceKind
    public var message: String
    public var recovery: String

    public var id: String {
        "\(sourceID ?? -1):\(sourceKind.rawValue):\(sourceTitle)"
    }

    public init(source: Source, error: Error) {
        sourceID = source.id
        sourceTitle = source.title
        sourceKind = source.kind

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorTimedOut:
                message = String(localized: "Timed out after six seconds.", bundle: .module)
            case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
                message = String(localized: "Could not reach the server.", bundle: .module)
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                message = String(localized: "The network connection was lost.", bundle: .module)
            case NSURLErrorUserAuthenticationRequired, NSURLErrorUserCancelledAuthentication:
                message = String(localized: "The server rejected the saved credentials.", bundle: .module)
            default:
                message = nsError.localizedDescription
            }
        } else {
            message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
        if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message = String(localized: "Search failed without an error message.", bundle: .module)
        }

        switch source.kind {
        case .plex:
            recovery = String(localized: "Open Libraries, tap this Plex server, then Refresh. If it still fails, check that the server is awake and reachable on your network.", bundle: .module)
        case .jellyfin, .emby:
            recovery = String(localized: "Open Libraries, refresh this server, and confirm its URL and API key under Settings. The connection badge can be green while a search request is rejected.", bundle: .module)
        case .subsonic:
            recovery = String(localized: "Open Libraries, refresh this server, and re-enter its username/password if the server is rejecting searches.", bundle: .module)
        default:
            recovery = String(localized: "Open Libraries, refresh this source, and check its address and credentials.", bundle: .module)
        }
    }
}

/// Providers that expose a server-side search API. Subsonic, Jellyfin, Emby
/// and Plex implement this; browse-only providers simply do not conform.
public protocol RemoteSearchProviding: Sendable {
    func search(query: String, limit: Int) async throws -> [RemoteSearchHit]
}

public extension RemoteSearchProviding {
    func search(query: String) async throws -> [RemoteSearchHit] {
        try await search(query: query, limit: 40)
    }
}
