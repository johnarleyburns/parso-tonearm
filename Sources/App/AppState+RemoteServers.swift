import Foundation
import ParsoAudioStreaming
import SwiftUI
import TonearmCore
import UIKit

extension AppState {
    /// Validate replacement credentials before overwriting the existing Keychain item.
    /// The source ID, indexed tracks, playlists, artwork and browse location stay intact.
    func reconnectRemoteSource(_ source: Source, username: String = "", password: String = "",
                               token: String = "", oauthToken: OAuthToken? = nil,
                               folderBookmark: Data? = nil) async throws {
        let credential: Data
        let provider: any RemoteLibraryProvider
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        func requireSameAccount(_ replacement: String?) throws {
            if let original = source.iaIdentifier, !original.isEmpty, replacement != original {
                throw NSError(domain: "LibraryReconnect", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: String(localized: "Sign in to the same account to reconnect this library. Add a separate library to use another account.")
                ])
            }
        }
        switch source.kind {
        case .dropbox, .oneDrive, .pCloud, .box, .yandexDisk:
            guard let cloud = CloudDriveAPI.Provider(sourceKind: source.kind),
                  var oauthToken, oauthToken.provider == cloud else { throw OAuthError.refreshRequired }
            let cloudProvider = CloudDriveProvider(
                provider: cloud, accessProvider: OAuthCloudDriveAccessProvider(token: oauthToken))
            if oauthToken.accountLabel == nil {
                oauthToken.accountLabel = try? await cloudProvider.accountLabel()
            }
            try requireSameAccount(oauthToken.accountLabel)
            credential = try JSONEncoder().encode(oauthToken)
            provider = cloudProvider
        case .googleDrive:
            guard var oauthToken, oauthToken.provider == .googleDrive else { throw OAuthError.refreshRequired }
            let picker = GoogleDrivePickerProvider(
                fileIDs: GoogleDrivePickerServerPolicy.fileIDs(from: source.originalURL),
                accessProvider: OAuthCloudDriveAccessProvider(token: oauthToken, sourceID: source.id)
            )
            if oauthToken.accountLabel == nil {
                oauthToken.accountLabel = try? await picker.accountLabel()
            }
            try requireSameAccount(oauthToken.accountLabel)
            credential = try JSONEncoder().encode(oauthToken)
            provider = picker
        case .smb:
            guard let folderBookmark else { throw IngestError.failedToCreateBookmark }
            credential = folderBookmark
            provider = SMBProvider(rootBookmark: folderBookmark)
        case .subsonic, .webDAV, .jellyfin, .emby, .plex:
            guard let rawURL = source.originalURL, let baseURL = URL(string: rawURL) else { throw URLError(.badURL) }
            switch source.kind {
            case .subsonic:
                try requireSameAccount(user)
                credential = Data(password.utf8)
                provider = SubsonicProvider(baseURL: baseURL, username: user, password: password)
            case .webDAV:
                try requireSameAccount(user)
                credential = try JSONEncoder().encode(WebDAVCredential(username: user, password: password))
                provider = WebDAVProvider(baseURL: baseURL, username: user, password: password)
            case .jellyfin:
                let request = try JellyfinAPI.request(baseURL: baseURL, endpoint: .authenticate(username: user, password: password))
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.userAuthenticationRequired)
                }
                let auth = try JellyfinAPI.decodeAuthentication(data)
                try requireSameAccount(auth.userID)
                credential = Data(auth.accessToken.utf8)
                provider = JellyfinProvider(baseURL: baseURL, userID: auth.userID, accessToken: auth.accessToken)
            case .emby:
                let request = try EmbyAPI.request(baseURL: baseURL, endpoint: .authenticate(username: user, password: password))
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.userAuthenticationRequired)
                }
                let auth = try EmbyAPI.decodeAuthentication(data)
                try requireSameAccount(auth.userID)
                credential = Data(auth.accessToken.utf8)
                provider = EmbyProvider(baseURL: baseURL, userID: auth.userID, accessToken: auth.accessToken)
            default:
                let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
                credential = Data(value.utf8)
                provider = PlexProvider(baseURL: baseURL, token: value)
            }
        default: throw URLError(.unsupportedURL)
        }
        try await RemoteLibraryProviderFactory.reconnect(source: source, credential: credential, provider: provider)
        await reload()
    }

    func requestAddRemoteLibrary() {
        showAddRemoteLibrary = true
    }

    func addSubsonicServer(url rawURL: String, username rawUsername: String, password: String) async throws {
        let baseURL = try SubsonicServerPolicy.normalizeBaseURL(rawURL)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = SubsonicProvider(baseURL: baseURL, username: username, password: password)
        try await provider.refresh()

        var source = Source(
            id: nil,
            kind: .subsonic,
            iaIdentifier: username,
            originalURL: baseURL.absoluteString,
            title: SubsonicServerPolicy.displayName(baseURL: baseURL),
            addedAt: Date(),
            lastResolvedAt: Date(),
            followUpdates: false,
            licenseText: nil,
            memberCapHit: false
        )
        source = try await store.insertSource(source)
        guard let sourceID = source.id else { return }
        do {
            try CredentialStore().save(Data(password.utf8),
                                       account: SubsonicServerPolicy.credentialAccount(sourceID: sourceID))
        } catch {
            try? await store.deleteSource(id: sourceID)
            throw error
        }
        await reload()
        tab = .myMusic
    }

    func addWebDAVServer(url rawURL: String, username rawUsername: String, password: String) async throws {
        let baseURL = try WebDAVServerPolicy.normalizeBaseURL(rawURL)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = WebDAVProvider(baseURL: baseURL, username: username, password: password)
        try await provider.refresh()

        let credential = WebDAVCredential(username: username, password: password)
        try await insertRemoteSource(
            kind: .webDAV,
            title: WebDAVServerPolicy.displayName(baseURL: baseURL),
            originalURL: baseURL.absoluteString,
            iaIdentifier: username,
            credential: try JSONEncoder().encode(credential),
            credentialAccount: WebDAVServerPolicy.credentialAccount
        )
    }

    func addJellyfinServer(url rawURL: String, username rawUsername: String, password: String) async throws {
        let baseURL = try JellyfinServerPolicy.normalizeBaseURL(rawURL)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = try JellyfinAPI.request(
            baseURL: baseURL,
            endpoint: .authenticate(username: username, password: password)
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        let auth = try JellyfinAPI.decodeAuthentication(data)
        let provider = JellyfinProvider(baseURL: baseURL, userID: auth.userID, accessToken: auth.accessToken)
        try await provider.refresh()

        try await insertRemoteSource(
            kind: .jellyfin,
            title: JellyfinServerPolicy.displayName(baseURL: baseURL),
            originalURL: baseURL.absoluteString,
            iaIdentifier: auth.userID,
            credential: Data(auth.accessToken.utf8),
            credentialAccount: JellyfinServerPolicy.credentialAccount
        )
    }

    func addEmbyServer(url rawURL: String, username rawUsername: String, password: String) async throws {
        let baseURL = try EmbyServerPolicy.normalizeBaseURL(rawURL)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = try EmbyAPI.request(
            baseURL: baseURL,
            endpoint: .authenticate(username: username, password: password)
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        let auth = try EmbyAPI.decodeAuthentication(data)
        let provider = EmbyProvider(baseURL: baseURL, userID: auth.userID, accessToken: auth.accessToken)
        try await provider.refresh()

        try await insertRemoteSource(
            kind: .emby,
            title: EmbyServerPolicy.displayName(baseURL: baseURL),
            originalURL: baseURL.absoluteString,
            iaIdentifier: auth.userID,
            credential: Data(auth.accessToken.utf8),
            credentialAccount: EmbyServerPolicy.credentialAccount
        )
    }

    func addPlexServer(url rawURL: String, token rawToken: String) async throws {
        let baseURL = try PlexServerPolicy.normalizeBaseURL(rawURL)
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = PlexProvider(baseURL: baseURL, token: token)
        try await provider.refresh()

        try await insertRemoteSource(
            kind: .plex,
            title: PlexServerPolicy.displayName(baseURL: baseURL),
            originalURL: baseURL.absoluteString,
            iaIdentifier: nil,
            credential: Data(token.utf8),
            credentialAccount: PlexServerPolicy.credentialAccount
        )
    }

    func addCloudDrive(provider cloudProvider: CloudDriveAPI.Provider, accessToken rawToken: String) async throws {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = CloudDriveProvider(provider: cloudProvider, accessToken: token)
        try await provider.refresh()
        // Persist the provider's own account label when the token has the
        // account scope; it is the strongest identity for reattach dedup.
        let label = try? await provider.accountLabel()

        try await insertRemoteSource(
            kind: cloudProvider.sourceKind,
            title: CloudDriveServerPolicy.displayName(provider: cloudProvider),
            originalURL: nil,
            iaIdentifier: label,
            credential: Data(token.utf8),
            credentialAccount: { sourceID in
                CloudDriveServerPolicy.credentialAccount(sourceID: sourceID, provider: cloudProvider)
            }
        )
    }

    func addCloudDrive(provider cloudProvider: CloudDriveAPI.Provider, oauthToken token: OAuthToken) async throws {
        var oauthToken = token
        let provider = CloudDriveProvider(
            provider: cloudProvider,
            accessProvider: OAuthCloudDriveAccessProvider(token: oauthToken)
        )
        try await provider.refresh()
        if oauthToken.accountLabel == nil {
            oauthToken.accountLabel = try? await provider.accountLabel()
        }

        try await insertRemoteSource(
            kind: cloudProvider.sourceKind,
            title: CloudDriveServerPolicy.displayName(provider: cloudProvider),
            originalURL: nil,
            iaIdentifier: oauthToken.accountLabel,
            credential: try JSONEncoder().encode(oauthToken),
            credentialAccount: { sourceID in
                CloudDriveServerPolicy.credentialAccount(sourceID: sourceID, provider: cloudProvider)
            }
        )
    }

    /// Persist a Google Picker selection (`drive.file`). Each add
    /// merges the newly picked file IDs into the matching source so the same
    /// account does not accumulate duplicate source rows. Returns the source to
    /// open — including when the new files were merged into an existing library.
    @discardableResult
    func addGoogleDrivePicker(oauthToken token: OAuthToken, fileIDs: [String]) async throws -> Source {
        let ids = Array(Set(fileIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }))
        guard !ids.isEmpty else { throw URLError(.badURL) }

        var oauthToken = token
        let picker = GoogleDrivePickerProvider(
            fileIDs: ids,
            accessProvider: OAuthCloudDriveAccessProvider(token: oauthToken)
        )
        try await picker.refresh()
        if oauthToken.accountLabel == nil {
            oauthToken.accountLabel = try? await picker.accountLabel()
        }

        let existing = (try? await store.allSources())?.first {
            $0.kind == .googleDrive && $0.iaIdentifier == oauthToken.accountLabel
        }
        if let existing, let sourceID = existing.id {
            let merged = Array(Set(GoogleDrivePickerServerPolicy.fileIDs(from: existing.originalURL))
                .union(ids))
            let selection = GoogleDrivePickerServerPolicy.selection(merged)
            try await store.updateSourceOriginalURL(
                id: sourceID,
                originalURL: selection
            )
            try CredentialStore().save(
                try JSONEncoder().encode(oauthToken),
                account: GoogleDrivePickerServerPolicy.credentialAccount(sourceID: sourceID)
            )
            await reload()
            tab = .myMusic
            // Return the freshly merged selection, not the caller's stale pre-pick value: the
            // detail screen browses from these IDs to show the files just inserted.
            var updated = existing
            updated.originalURL = selection
            updated.iaIdentifier = oauthToken.accountLabel ?? existing.iaIdentifier
            return updated
        }

        return try await insertRemoteSource(
            kind: .googleDrive,
            title: GoogleDrivePickerServerPolicy.displayName(),
            originalURL: GoogleDrivePickerServerPolicy.selection(ids),
            iaIdentifier: oauthToken.accountLabel,
            credential: try JSONEncoder().encode(oauthToken),
            credentialAccount: { sourceID in
                GoogleDrivePickerServerPolicy.credentialAccount(sourceID: sourceID)
            }
        )
    }

    /// Reconnect the Picker source and optionally merge a fresh selection into
    /// it. The old source row, tracks and playlists stay intact. Returns the
    /// source with the merged file IDs so the open detail view can browse them
    /// immediately.
    @discardableResult
    func reconnectGoogleDrivePicker(_ source: Source,
                                    oauthToken token: OAuthToken,
                                    fileIDs: [String]) async throws -> Source {
        guard source.kind == .googleDrive, let sourceID = source.id,
              token.provider == .googleDrive else { throw OAuthError.refreshRequired }
        var oauthToken = token
        let picked = fileIDs.isEmpty
            ? GoogleDrivePickerServerPolicy.fileIDs(from: source.originalURL)
            : fileIDs
        let merged = Array(Set(GoogleDrivePickerServerPolicy.fileIDs(from: source.originalURL))
            .union(picked))
        guard !merged.isEmpty else { throw URLError(.badURL) }

        let picker = GoogleDrivePickerProvider(
            fileIDs: merged,
            accessProvider: OAuthCloudDriveAccessProvider(token: oauthToken, sourceID: sourceID)
        )
        if oauthToken.accountLabel == nil {
            oauthToken.accountLabel = try? await picker.accountLabel()
        }
        if let original = source.iaIdentifier, !original.isEmpty,
           oauthToken.accountLabel != original {
            throw NSError(domain: "LibraryReconnect", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Sign in to the same account to reconnect this library. Add a separate library to use another account.")
            ])
        }
        try await picker.refresh()
        let selection = GoogleDrivePickerServerPolicy.selection(merged)
        try await store.updateSourceOriginalURL(
            id: sourceID,
            originalURL: selection
        )
        try CredentialStore().save(
            try JSONEncoder().encode(oauthToken),
            account: GoogleDrivePickerServerPolicy.credentialAccount(sourceID: sourceID)
        )
        await reload()
        tab = .myMusic
        var updated = source
        updated.originalURL = selection
        updated.iaIdentifier = oauthToken.accountLabel ?? source.iaIdentifier
        return updated
    }

    func addSMBFolder(_ folderURL: URL, bookmark folderBookmark: Data?) async throws {
        let bookmark = folderBookmark ?? BookmarkVault.makeBookmark(for: folderURL)
        guard let bookmark else { throw IngestError.failedToCreateBookmark }

        try await insertRemoteSource(
            kind: .smb,
            title: SMBFolderPolicy.displayName(rootURL: folderURL),
            originalURL: folderURL.absoluteString,
            iaIdentifier: nil,
            credential: bookmark,
            credentialAccount: SMBFolderPolicy.credentialAccount
        )
    }

    func addIASource(url rawURL: String, username: String?, password: String?) async throws {
        let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let service = SourceService(preferFLAC: preferFLAC)
        let preview = try await service.preview(from: url)

        let followUpdates = preview.kind != .iaItem

        let source = try await service.add(preview: preview, followUpdates: followUpdates, store: store)

        if let _ = username, let password, let sourceID = source.id {
            let data = Data(password.utf8)
            let account = "ia-private:\(sourceID)"
            try CredentialStore().save(data, account: account)
        }

        await reload()
        tab = .myMusic
    }

}
