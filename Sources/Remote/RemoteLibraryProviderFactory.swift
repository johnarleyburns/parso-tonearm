import Foundation

public enum RemoteLibraryProviderFactory {
    /// Reauthenticate in place. Failed validation leaves the existing credential intact.
    public static func reconnect(source: Source, credential: Data,
                                 provider: any RemoteLibraryProvider,
                                 credentialStore: CredentialStore = CredentialStore()) async throws {
        guard provider.sourceKind == source.kind,
              let sourceID = source.id,
              let account = credentialAccounts(for: sourceID, kind: source.kind).first,
              !credential.isEmpty else { throw URLError(.userAuthenticationRequired) }
        try await provider.refresh()
        try credentialStore.save(credential, account: account)
    }

    public static func supports(_ kind: SourceKind) -> Bool {
        RemoteLibraryAccessPolicy.isRemoteLibrary(kind)
    }

    public static func provider(for source: Source,
                         credentialStore: CredentialStore = CredentialStore()) throws -> any RemoteLibraryProvider {
        switch source.kind {
        case .subsonic:
            return try SubsonicProvider.from(source: source, credentialStore: credentialStore)
        case .webDAV:
            return try WebDAVProvider.from(source: source, credentialStore: credentialStore)
        case .smb:
            // SMB is retained only so legacy database rows still decode; it is
            // no longer offered or playable. Users should reconnect the folder
            // through WebDAV or another supported connector.
            throw URLError(.unsupportedURL)
        case .jellyfin:
            return try JellyfinProvider.from(source: source, credentialStore: credentialStore)
        case .emby:
            return try EmbyProvider.from(source: source, credentialStore: credentialStore)
        case .plex:
            return try PlexProvider.from(source: source, credentialStore: credentialStore)
        case .dropbox, .oneDrive, .pCloud, .box, .yandexDisk:
            return try CloudDriveProvider.from(source: source, credentialStore: credentialStore)
        case .googleDrive:
            return try GoogleDrivePickerProvider.from(source: source, credentialStore: credentialStore)
        case .jamendoGenre:
            return JamendoGenreProvider(clientID: JamendoAppConfig.clientID,
                                        sourcePath: source.iaIdentifier)
        case .podcast:
            return ApplePodcastsProvider()
        case .iaItem, .iaList, .iaCollection, .iaFavorites:
            // Real bug found auditing the remote-indexing backfill fix:
            // `RemoteLibraryAccessPolicy.isRemoteLibrary` (what `supports`
            // above reports) already counts these kinds as remote
            // libraries, but this factory fell through to the `default`
            // throw for every one of them — silently breaking both
            // `RemoteSparseAssetResolver`'s analysis-time re-
            // authentication AND any live browse of an IA source through
            // the generic remote-provider path, for what is very likely
            // this app's single largest remote-library source type.
            return IARemoteLibraryProvider(preferFLAC: false)
        default:
            throw URLError(.unsupportedURL)
        }
    }

    public static func credentialAccounts(for sourceID: Int64, kind: SourceKind) -> [String] {
        switch kind {
        case .subsonic:
            return [SubsonicServerPolicy.credentialAccount(sourceID: sourceID)]
        case .webDAV:
            return [WebDAVServerPolicy.credentialAccount(sourceID: sourceID)]
        case .smb:
            // Legacy Keychain cleanup only. No SMB provider is offered.
            return ["smb:\(sourceID)"]
        case .jellyfin:
            return [JellyfinServerPolicy.credentialAccount(sourceID: sourceID)]
        case .emby:
            return [EmbyServerPolicy.credentialAccount(sourceID: sourceID)]
        case .plex:
            return [PlexServerPolicy.credentialAccount(sourceID: sourceID)]
        case .dropbox, .oneDrive, .pCloud, .box, .yandexDisk:
            guard let provider = CloudDriveAPI.Provider(sourceKind: kind) else { return [] }
            return [CloudDriveServerPolicy.credentialAccount(sourceID: sourceID, provider: provider)]
        case .googleDrive:
            return [GoogleDrivePickerServerPolicy.credentialAccount(sourceID: sourceID)]
        case .iaItem, .iaList, .iaCollection, .iaFavorites:
            // Real bug found auditing the IA provider fix: a private IA
            // list's password (`AppState.addIASource`, account
            // "ia-private:<sourceID>") was never returned here, so
            // `AppState.removeLibrary` never cleaned it up — a deleted
            // source's password stayed in the Keychain forever.
            return ["ia-private:\(sourceID)"]
        default:
            return []
        }
    }
}
