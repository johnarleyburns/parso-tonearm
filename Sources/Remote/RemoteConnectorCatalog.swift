import Foundation

public enum RemoteConnectorTier: String, Codable, Equatable, Sendable {
    case guided
    case advanced

    public var title: String {
        switch self {
        case .guided: return "Guided"
        case .advanced: return "Advanced"
        }
    }
}

public enum RemoteConnectorAuthKind: String, Codable, Equatable, Sendable {
    case oauth
    case usernamePassword
    case token
    case folderPicker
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
    public var guide: RemoteConnectorGuide

    public init(sourceKinds: [SourceKind],
                connectorID: String,
                title: String,
                proDisplayName: String? = nil,
                subtitle: String,
                tier: RemoteConnectorTier,
                authKind: RemoteConnectorAuthKind,
                icon: String,
                guide: RemoteConnectorGuide) {
        self.sourceKinds = sourceKinds
        self.connectorID = connectorID
        self.title = title
        self.proDisplayName = proDisplayName ?? title
        self.subtitle = subtitle
        self.tier = tier
        self.authKind = authKind
        self.icon = icon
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
}

public enum RemoteConnectorCatalog {
    public static let all: [RemoteConnector] = [
        RemoteConnector(
            sourceKinds: [.subsonic],
            connectorID: "subsonic",
            title: "Subsonic",
            proDisplayName: "Subsonic/Navidrome",
            subtitle: "Navidrome, Ampache, or Funkwhale",
            tier: .guided,
            authKind: .usernamePassword,
            icon: "server.rack",
            guide: guide(
                "Connect Subsonic or Navidrome",
                prerequisites: "A reachable Subsonic-compatible server URL, username, and password. On Ampache, use the account's generated API key as the password, not the regular account password — Ampache hashes the two differently. On Funkwhale, use the separate Subsonic password from the pod's settings page, not the main account password; a pod admin can also disable Subsonic access entirely.",
                steps: "Enter the server URL, username, and password. Platterhead pings the server, then browses artists, albums, and tracks through the Subsonic API.",
                troubleshooting: "If connection fails, confirm the URL includes the correct path and port, HTTPS certificate trust is valid, and the account can stream music. On Ampache, re-check that the password field holds the API key, not the account password. On Funkwhale, confirm Subsonic access is enabled for the account and that the dedicated Subsonic password is current. A server that connects but whose library always appears empty likely only partially implements the Subsonic API (common on Funkwhale) rather than being misconfigured.",
                privacy: "Credentials are stored locally in Apple Keychain. Platterhead asks for stream URLs only when browsing or playing."
            )
        ),
        RemoteConnector(
            sourceKinds: [.webDAV],
            connectorID: "webDAV",
            title: "WebDAV",
            subtitle: "Nextcloud, ownCloud, rclone",
            tier: .guided,
            authKind: .usernamePassword,
            icon: "externaldrive.connected.to.line.below",
            guide: guide(
                "Connect WebDAV",
                prerequisites: "A WebDAV HTTPS URL and an account or app password with read access to your music folder.",
                steps: "Enter the WebDAV endpoint, username, and password. Platterhead lists folders with PROPFIND and streams audio files in place.",
                troubleshooting: "Use an app password when your provider has two-factor authentication. Check that the URL points at the actual WebDAV root.",
                privacy: "Credentials are stored locally in Apple Keychain. Files are listed and streamed only from the server you add."
            )
        ),
        RemoteConnector(
            sourceKinds: [.smb],
            connectorID: "smb",
            title: "SMB",
            subtitle: "Folder shared through Files",
            tier: .advanced,
            authKind: .folderPicker,
            icon: "externaldrive.connected.to.line.below",
            guide: guide(
                "Connect SMB",
                prerequisites: "An SMB share already added in the iOS Files app.",
                steps: "Connect the server in Files first, then choose the shared music folder in Platterhead. Platterhead stores folder access as a security-scoped bookmark.",
                troubleshooting: "If the folder is unavailable, reopen Files and confirm the share is mounted before returning to Platterhead.",
                privacy: "Platterhead does not store SMB passwords. Access is mediated by Files and the bookmark granted by iOS."
            )
        ),
        RemoteConnector(
            sourceKinds: [.jellyfin],
            connectorID: "jellyfin",
            title: "Jellyfin",
            subtitle: "Music library server",
            tier: .guided,
            authKind: .usernamePassword,
            icon: "server.rack",
            guide: guide(
                "Connect Jellyfin",
                prerequisites: "A Jellyfin server URL and account with access to the music library.",
                steps: "Enter the server URL, username, and password. Platterhead authenticates with Jellyfin and browses album artists, albums, and tracks.",
                troubleshooting: "Check reverse proxy paths and HTTPS certificate trust if authentication works in a browser but not in Platterhead.",
                privacy: "Platterhead stores the Jellyfin access token locally in Apple Keychain and sends it only to the server you add."
            )
        ),
        RemoteConnector(
            sourceKinds: [.emby],
            connectorID: "emby",
            title: "Emby",
            subtitle: "Music library server",
            tier: .guided,
            authKind: .usernamePassword,
            icon: "server.rack",
            guide: guide(
                "Connect Emby",
                prerequisites: "An Emby server URL and account with access to the music library.",
                steps: "Enter the server URL, username, and password. Platterhead authenticates with Emby and browses album artists, albums, and tracks.",
                troubleshooting: "Check reverse proxy paths and HTTPS certificate trust if authentication works in a browser but not in Platterhead. Emby Premiere unlocks client extras like Live TV/DVR and hardware transcoding — basic library browsing and streaming should work on a free server, but confirm against your own server if something unexpected is blocked.",
                privacy: "Platterhead stores the Emby access token locally in Apple Keychain and sends it only to the server you add."
            )
        ),
        RemoteConnector(
            sourceKinds: [.plex],
            connectorID: "plex",
            title: "Plex",
            subtitle: "Plex music section",
            tier: .advanced,
            authKind: .token,
            icon: "server.rack",
            guide: guide(
                "Connect Plex",
                prerequisites: "A reachable Plex server URL and a Plex token for the account that can access the music library.",
                steps: "Enter the Plex server URL and token. Platterhead browses music sections, artists, albums, and tracks through the Plex server API.",
                troubleshooting: "If no music appears, confirm the token belongs to a user with library access and that the URL reaches the Plex Media Server directly.",
                privacy: "The Plex token is stored locally in Apple Keychain and sent only to the Plex server URL you add."
            )
        ),
        RemoteConnector(
            sourceKinds: [.dropbox],
            connectorID: "dropbox",
            title: "Dropbox",
            subtitle: "Sign in with read-only access",
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("Dropbox", permission: "read-only file metadata and content access")
        ),
        RemoteConnector(
            sourceKinds: [.googleDrive],
            connectorID: "googleDrive",
            title: "Google Drive",
            subtitle: "Sign in with Drive readonly",
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("Google Drive", permission: "Drive readonly access")
        ),
        RemoteConnector(
            sourceKinds: [.googleDrivePicker],
            connectorID: "googleDrivePicker",
            title: "Google Drive (Picker)",
            proDisplayName: "Google Drive (selected files, prototype)",
            subtitle: "Choose exact files — drive.file",
            tier: .guided,
            authKind: .oauth,
            icon: "checklist",
            guide: guide(
                "Connect Google Drive Picker",
                prerequisites: "A Google Drive account with audio files. This prototype uses the narrow drive.file scope and Google Picker; it can only read the files you explicitly select.",
                steps: "Tap Sign In, approve access, then choose one or more audio files in Google Picker. Platterhead remembers those file IDs and streams only those files.",
                troubleshooting: "If Google Picker does not appear, the Picker API or the OAuth trigger_onepick redirect is not configured. If the Pickers list is empty, select files rather than a folder — drive.file does not grant a folder’s children. Reconnect to choose more files.",
                privacy: "Only the files you select are shared with Platterhead. Tokens are stored locally in Apple Keychain; no folder-wide Drive access is requested."
            )
        ),
        RemoteConnector(
            sourceKinds: [.oneDrive],
            connectorID: "oneDrive",
            title: "OneDrive",
            subtitle: "Sign in with Files.Read",
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("OneDrive", permission: "Microsoft Graph Files.Read access")
        ),
        RemoteConnector(
            sourceKinds: [.pCloud],
            connectorID: "pCloud",
            title: "pCloud",
            subtitle: "Sign in with pCloud",
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("pCloud", permission: "pCloud file listing and download access")
        ),
        RemoteConnector(
            sourceKinds: [.box],
            connectorID: "box",
            title: "Box",
            subtitle: "Sign in with Box",
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("Box", permission: "Box file listing and download access")
        ),
        RemoteConnector(
            sourceKinds: [.yandexDisk],
            connectorID: "yandexDisk",
            title: "Yandex.Disk",
            subtitle: "Sign in with Yandex.Disk",
            tier: .guided,
            authKind: .oauth,
            icon: "externaldrive.connected.to.line.below",
            guide: cloudGuide("Yandex.Disk", permission: "Yandex.Disk read-only access")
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
            proDisplayName: "archive.org (public lists, items, collections)",
            subtitle: "Public list, item, or collection — URL only",
            tier: .guided,
            authKind: .urlOnly,
            icon: "link",
            guide: guide(
                "Add archive.org Library",
                prerequisites: "An archive.org URL: item, public user list, favorites page, or collection.",
                steps: "Paste the URL. Platterhead resolves the metadata and streams audio files in place.",
                troubleshooting: "Collections are capped at 100 members. Favorites pages and public lists should resolve within a few seconds. If a URL does not resolve, confirm the item or list is public.",
                privacy: "No credentials needed for public lists. Platterhead streams audio only from the URLs you add."
            )
        ),
        RemoteConnector(
            sourceKinds: [.iaList],
            connectorID: "iaPrivateList",
            title: "archive.org (Private List)",
            proDisplayName: "archive.org (private lists)",
            subtitle: "Private list — URL, username, and password",
            tier: .guided,
            authKind: .usernamePassword,
            icon: "lock.doc",
            guide: guide(
                "Add archive.org Private List",
                prerequisites: "An archive.org private list URL and the archive.org username/password that can access it.",
                steps: "Enter the list URL, archive.org username, and password. Platterhead validates access before saving.",
                troubleshooting: "Private lists require the correct archive.org account credentials. If access is denied, confirm the username and password and that the account has access to the list.",
                privacy: "Credentials are stored locally in Apple Keychain. Platterhead sends credentials only to archive.org when resolving the list."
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
            .init(title: "Prerequisites", body: prerequisites),
            .init(title: "Setup", body: steps),
            .init(title: "Troubleshooting", body: troubleshooting),
            .init(title: "Privacy", body: privacy),
        ])
    }

    private static func cloudGuide(_ provider: String, permission: String) -> RemoteConnectorGuide {
        guide(
            "Connect \(provider)",
            prerequisites: "A \(provider) account with music files stored in folders Platterhead can read.",
            steps: "Tap Sign In, approve \(permission), then choose music by browsing folders in Platterhead.",
            troubleshooting: "If sign-in does not return to Platterhead, confirm the OAuth redirect URL is registered for this app build and try again.",
            privacy: "OAuth tokens are stored locally in Apple Keychain. Platterhead requests file lists and stream URLs only from \(provider) when you browse or play."
        )
    }
}
