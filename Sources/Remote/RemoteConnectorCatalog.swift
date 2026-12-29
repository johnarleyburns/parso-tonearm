import Foundation

public enum RemoteConnectorTier: String, Codable, Equatable, Sendable {
    case guided
    case advanced

    public var title: String {
        switch self {
        case .guided: return String(localized: "Guided", bundle: .module)
        case .advanced: return String(localized: "Advanced", bundle: .module)
        }
    }
}

public enum RemoteConnectorAuthKind: String, Codable, Equatable, Sendable {
    case oauth
    case usernamePassword
    case token
    case urlOnly
}

public struct RemoteConnectorGuide: Equatable, Codable, Sendable {
    public struct Section: Equatable, Codable, Sendable {
        public var title: String
        public var body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    public var title: String
    public var sections: [Section]

    public init(title: String, sections: [Section]) {
        self.title = title
        self.sections = sections
    }
}

public struct RemoteConnector: Identifiable, Equatable, Codable, Sendable {
    public var id: String { connectorID }
    public var sourceKinds: [SourceKind]
    public var connectorID: String
    public var title: String
    public var proDisplayName: String
    public var subtitle: String
    public var tier: RemoteConnectorTier
    public var authKind: RemoteConnectorAuthKind
    public var icon: String
    /// Optional official website/app icon used for the provider's library
    /// rows and detail hero. Nil means use the branded SF Symbol fallback.
    public var artworkURL: String? = nil
    public var guide: RemoteConnectorGuide

    public init(sourceKinds: [SourceKind],
                connectorID: String,
                title: String,
                proDisplayName: String? = nil,
                subtitle: String,
                tier: RemoteConnectorTier,
                authKind: RemoteConnectorAuthKind,
                icon: String,
                artworkURL: String? = nil,
                guide: RemoteConnectorGuide) {
        self.sourceKinds = sourceKinds
        self.connectorID = connectorID
        self.title = title
        self.proDisplayName = proDisplayName ?? title
        self.subtitle = subtitle
        self.tier = tier
        self.authKind = authKind
        self.icon = icon
        self.artworkURL = artworkURL
        self.guide = guide
    }

    /// The single source kind used by the non-archive connectors.
    ///
    /// Archive.org deliberately serves several source kinds through one
    /// connector, so callers that need the kind selected by a URL should use
    /// the resolved source instead of this convenience value.
    public var sourceKind: SourceKind {
        sourceKinds.sorted { $0.rawValue < $1.rawValue }.first ?? .local
    }

    /// Shown beside the sign-in button, so it has to match the consent page the user sees next.
    public var signInAccessNote: String {
        // Box refuses downloads without the write scope.
        connectorID == "box"
            ? String(localized: "Box asks for read and write access because it requires both for downloads. Platterhead never changes your files.", bundle: .module)
            : String(localized: "Platterhead requests read-only access for browsing and streaming.", bundle: .module)
    }

    /// Bundled provider mark for the Libraries list and the provider detail
    /// page. Nil means the connector keeps its branded SF Symbol (WebDAV is a
    /// protocol, not a service with a single official mark).
    public var logoAsset: String? {
        switch connectorID {
        case "dropbox": return "ProviderDropbox"
        case "googleDrive": return "ProviderGoogleDrive"
        case "oneDrive": return "ProviderOneDrive"
        case "pCloud": return "ProviderPCloud"
        case "box": return "ProviderBox"
        case "subsonic": return "ProviderSubsonic"
        case "jellyfin": return "ProviderJellyfin"
        case "emby": return "ProviderEmby"
        case "plex": return "ProviderPlex"
        case "iaPublicList", "iaPrivateList": return "ProviderArchiveOrg"
        default: return nil
        }
    }
}

public enum LibraryCatalogOrder {
    /// Case-insensitive user-visible title order, with a deterministic raw-string tie-break so
    /// two otherwise-equal titles never reorder between renders. Used by Libraries for both
    /// sections (local folders and remote services) instead of insertion/catalog order.
    public static func titlePrecedes(_ lhs: String, _ rhs: String) -> Bool {
        let comparison = lhs.localizedCaseInsensitiveCompare(rhs)
        if comparison == .orderedSame { return lhs < rhs }
        return comparison == .orderedAscending
    }

    public static func sortedSources(_ sources: [Source]) -> [Source] {
        sources.sorted { titlePrecedes($0.title, $1.title) }
    }

    public static func sortedConnectors(_ connectors: [RemoteConnector]) -> [RemoteConnector] {
        connectors.sorted { titlePrecedes($0.title, $1.title) }
    }
}

public enum RemoteConnectorCatalog {
    public static let all: [RemoteConnector] = [
        RemoteConnector(
            sourceKinds: [.subsonic],
            connectorID: "subsonic",
            title: "Subsonic",
            proDisplayName: "Subsonic/Navidrome",
            subtitle: String(localized: "Navidrome, Ampache, or Funkwhale", bundle: .module),
            tier: .guided,
            authKind: .usernamePassword,
            icon: "server.rack",
            guide: guide(
                String(localized: "Connect Subsonic or Navidrome", bundle: .module),
                prerequisites: String(localized: "A reachable Subsonic-compatible server URL, username, and password. On Ampache, use the account's generated API key as the password, not the regular account password — Ampache hashes the two differently. On Funkwhale, use the separate Subsonic password from the pod's settings page, not the main account password; a pod admin can also disable Subsonic access entirely.", bundle: .module),
                steps: String(localized: "Enter the server URL, username, and password. Platterhead pings the server, then browses artists, albums, and tracks through the Subsonic API.", bundle: .module),
                troubleshooting: String(localized: "If connection fails, confirm the URL includes the correct path and port, HTTPS certificate trust is valid, and the account can stream music. On Ampache, re-check that the password field holds the API key, not the account password. On Funkwhale, confirm Subsonic access is enabled for the account and that the dedicated Subsonic password is current. A server that connects but whose library always appears empty likely only partially implements the Subsonic API (common on Funkwhale) rather than being misconfigured.", bundle: .module),
                privacy: String(localized: "Credentials are stored locally in Apple Keychain. Platterhead asks for stream URLs only when browsing or playing.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.webDAV],
            connectorID: "webDAV",
            title: "WebDAV",
            subtitle: String(localized: "Nextcloud, ownCloud, rclone", bundle: .module),
            tier: .guided,
            authKind: .usernamePassword,
            icon: "externaldrive.connected.to.line.below",
            guide: guide(
                String(localized: "Connect WebDAV", bundle: .module),
                prerequisites: String(localized: "A WebDAV HTTPS URL and an account or app password with read access to your music folder.", bundle: .module),
                steps: String(localized: "Enter the WebDAV endpoint, username, and password. Platterhead lists folders with PROPFIND and streams audio files in place.", bundle: .module),
                troubleshooting: String(localized: "Use an app password when your provider has two-factor authentication. Check that the URL points at the actual WebDAV root.", bundle: .module),
                privacy: String(localized: "Credentials are stored locally in Apple Keychain. Files are listed and streamed only from the server you add.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.jellyfin],
            connectorID: "jellyfin",
            title: "Jellyfin",
            subtitle: String(localized: "Music library server", bundle: .module),
            tier: .guided,
            authKind: .usernamePassword,
            icon: "server.rack",
            guide: guide(
                String(localized: "Connect Jellyfin", bundle: .module),
                prerequisites: String(localized: "A Jellyfin server URL and account with access to the music library.", bundle: .module),
                steps: String(localized: "Enter the server URL, username, and password. Platterhead authenticates with Jellyfin and browses album artists, albums, and tracks.", bundle: .module),
                troubleshooting: String(localized: "Check reverse proxy paths and HTTPS certificate trust if authentication works in a browser but not in Platterhead.", bundle: .module),
                privacy: String(localized: "Platterhead stores the Jellyfin access token locally in Apple Keychain and sends it only to the server you add.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.emby],
            connectorID: "emby",
            title: "Emby",
            subtitle: String(localized: "Music library server", bundle: .module),
            tier: .guided,
            authKind: .usernamePassword,
            icon: "server.rack",
            artworkURL: "https://emby.media/android-chrome-192x192.png",
            guide: guide(
                String(localized: "Connect Emby", bundle: .module),
                prerequisites: String(localized: "An Emby server URL and account with access to the music library.", bundle: .module),
                steps: String(localized: "Enter the server URL, username, and password. Platterhead authenticates with Emby and browses album artists, albums, and tracks.", bundle: .module),
                troubleshooting: String(localized: "Check reverse proxy paths and HTTPS certificate trust if authentication works in a browser but not in Platterhead. Emby Premiere unlocks client extras like Live TV/DVR and hardware transcoding — basic library browsing and streaming should work on a free server, but confirm against your own server if something unexpected is blocked.", bundle: .module),
                privacy: String(localized: "Platterhead stores the Emby access token locally in Apple Keychain and sends it only to the server you add.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.plex],
            connectorID: "plex",
            title: "Plex",
            subtitle: String(localized: "Plex music section", bundle: .module),
            tier: .advanced,
            authKind: .token,
            icon: "server.rack",
            artworkURL: "https://www.plex.tv/icons/icon-192x192.png",
            guide: guide(
                String(localized: "Connect Plex", bundle: .module),
                prerequisites: String(localized: "A reachable Plex server URL and a Plex token for the account that can access the music library.", bundle: .module),
                steps: String(localized: "Enter the Plex server URL and token. Platterhead browses music sections, artists, albums, and tracks through the Plex server API.", bundle: .module),
                troubleshooting: String(localized: "If no music appears, confirm the token belongs to a user with library access and that the URL reaches the Plex Media Server directly.", bundle: .module),
                privacy: String(localized: "The Plex token is stored locally in Apple Keychain and sent only to the Plex server URL you add.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.dropbox],
            connectorID: "dropbox",
            title: "Dropbox",
            subtitle: String(localized: "Sign in with read-only access", bundle: .module),
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("Dropbox", permission: "read-only file metadata and content access")
        ),
        RemoteConnector(
            sourceKinds: [.googleDrive],
            connectorID: "googleDrive",
            title: "Google Drive",
            subtitle: String(localized: "Choose the exact files you want", bundle: .module),
            tier: .guided,
            authKind: .oauth,
            icon: "checklist",
            guide: guide(
                String(localized: "Connect Google Drive", bundle: .module),
                prerequisites: String(localized: "A Google Drive account with audio files. Platterhead uses the narrow drive.file scope and Google Picker; it can only read the files you explicitly select.", bundle: .module),
                steps: String(localized: "Tap Sign In, approve access, then choose one or more audio files in Google Picker. Platterhead remembers those file IDs and streams only those files.", bundle: .module),
                troubleshooting: String(localized: "If Google Picker does not appear, the Picker API or the OAuth trigger_onepick redirect is not configured. If the Picker list is empty, select files rather than a folder — drive.file does not grant a folder’s children. Reconnect to choose more files.", bundle: .module),
                privacy: String(localized: "Only the files you select are shared with Platterhead. Tokens are stored locally in Apple Keychain; no folder-wide Drive access is requested.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.oneDrive],
            connectorID: "oneDrive",
            title: "OneDrive",
            subtitle: String(localized: "Sign in with Files.Read", bundle: .module),
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("OneDrive", permission: String(localized: "Microsoft Graph Files.Read access", bundle: .module))
        ),
        RemoteConnector(
            sourceKinds: [.pCloud],
            connectorID: "pCloud",
            title: "pCloud",
            subtitle: String(localized: "Sign in with pCloud", bundle: .module),
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("pCloud", permission: String(localized: "pCloud file listing and download access", bundle: .module))
        ),
        RemoteConnector(
            sourceKinds: [.box],
            connectorID: "box",
            title: "Box",
            subtitle: String(localized: "Sign in with Box", bundle: .module),
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("Box", permission: String(localized: "Box read and write access (Platterhead only reads)", bundle: .module))
        ),
        // "Jamendo genres" connector removed from Add Library/onboarding
        // per the user's request — Jamendo's real API has no personal/
        // private-collection concept to build an "add your own login" path
        // on top of (researched this session: OAuth exists but only
        // personalizes favorites/likes within the same public catalog this
        // connector already browsed anonymously), and a dedicated
        // genre-browse connector for one specific public CC catalog was
        // judged not worth the onboarding real estate. `JamendoGenreProvider`,
        // `JamendoBrowseView`, and the onboarding genre-picker
        // (`GenrePickerModel`/`GenrePickerView`) are left in place but
        // unreachable from the UI, not deleted outright, to keep this
        // change small and reversible.
        RemoteConnector(
            sourceKinds: [.iaItem, .iaList, .iaCollection, .iaFavorites],
            connectorID: "iaPublicList",
            title: "archive.org",
            proDisplayName: String(localized: "archive.org (public lists, items, collections)", bundle: .module),
            subtitle: String(localized: "Public list, item, or collection — URL only", bundle: .module),
            tier: .guided,
            authKind: .urlOnly,
            icon: "link",
            guide: guide(
                String(localized: "Add archive.org Library", bundle: .module),
                prerequisites: String(localized: "An archive.org URL: item, public user list, favorites page, or collection.", bundle: .module),
                steps: String(localized: "Paste the URL. Platterhead resolves the metadata and streams audio files in place.", bundle: .module),
                troubleshooting: String(localized: "Collections are capped at 100 members. Favorites pages and public lists should resolve within a few seconds. If a URL does not resolve, confirm the item or list is public.", bundle: .module),
                privacy: String(localized: "No credentials needed for public lists. Platterhead streams audio only from the URLs you add.", bundle: .module)
            )
        ),
        RemoteConnector(
            sourceKinds: [.iaList],
            connectorID: "iaPrivateList",
            title: String(localized: "archive.org (Private List)", bundle: .module),
            proDisplayName: String(localized: "archive.org (private lists)", bundle: .module),
            subtitle: String(localized: "Private list — URL, username, and password", bundle: .module),
            tier: .guided,
            authKind: .usernamePassword,
            icon: "lock.doc",
            guide: guide(
                String(localized: "Add archive.org Private List", bundle: .module),
                prerequisites: String(localized: "An archive.org private list URL and the archive.org username/password that can access it.", bundle: .module),
                steps: String(localized: "Enter the list URL, archive.org username, and password. Platterhead validates access before saving.", bundle: .module),
                troubleshooting: String(localized: "Private lists require the correct archive.org account credentials. If access is denied, confirm the username and password and that the account has access to the list.", bundle: .module),
                privacy: String(localized: "Credentials are stored locally in Apple Keychain. Platterhead sends credentials only to archive.org when resolving the list.", bundle: .module)
            )
        ),
    ]

    private static let byID: [String: RemoteConnector] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static var productSourceKinds: [SourceKind] {
        let allKinds = all.flatMap(\.sourceKinds)
        // Deduplicate while preserving order
        var seen = Set<String>()
        return allKinds.filter { seen.insert($0.rawValue).inserted }
    }

    public static var proDisplayList: String {
        // Deduplicate proDisplayNames
        var seen = Set<String>()
        let unique = all.compactMap { connector -> String? in
            let name = connector.proDisplayName
            guard seen.insert(name).inserted else { return nil }
            return name
        }
        return unique.joined(separator: ", ")
    }

    public static func displayName(_ kind: SourceKind) -> String {
        connector(for: kind)?.proDisplayName ?? kind.rawValue
    }

    public static func connector(for kind: SourceKind) -> RemoteConnector? {
        connectors(for: kind).first
    }

    public static func connectors(for kind: SourceKind) -> [RemoteConnector] {
        all.filter { $0.sourceKinds.contains(kind) }
    }

    public static func connector(byID id: String) -> RemoteConnector? {
        byID[id]
    }

    public static func requireConnector(for kind: SourceKind) throws -> RemoteConnector {
        guard let connector = connector(for: kind) else {
            throw URLError(.unsupportedURL)
        }
        return connector
    }

    private static func guide(_ title: String,
                              prerequisites: String,
                              steps: String,
                              troubleshooting: String,
                              privacy: String) -> RemoteConnectorGuide {
        RemoteConnectorGuide(title: title, sections: [
            .init(title: String(localized: "Prerequisites", bundle: .module), body: prerequisites),
            .init(title: String(localized: "Setup", bundle: .module), body: steps),
            .init(title: String(localized: "Troubleshooting", bundle: .module), body: troubleshooting),
            .init(title: String(localized: "Privacy", bundle: .module), body: privacy),
        ])
    }

    private static func cloudGuide(_ provider: String, permission: String) -> RemoteConnectorGuide {
        guide(
            String(localized: "Connect \(provider)", bundle: .module),
            prerequisites: String(localized: "A \(provider) account with music files stored in folders Platterhead can read.", bundle: .module),
            steps: String(localized: "Tap Sign In, approve \(permission), then choose music by browsing folders in Platterhead.", bundle: .module),
            troubleshooting: String(localized: "If sign-in does not return to Platterhead, confirm the OAuth redirect URL is registered for this app build and try again.", bundle: .module),
            privacy: String(localized: "OAuth tokens are stored locally in Apple Keychain. Platterhead requests file lists and stream URLs only from \(provider) when you browse or play.", bundle: .module)
        )
    }
}
