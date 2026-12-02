import Foundation

/// Credential/identity policy for the Google Drive Picker prototype. Kept
/// separate from `CloudDriveServerPolicy` because this source is a distinct
/// `SourceKind`, even though it speaks the same Google Drive REST API.
public struct GoogleDrivePickerServerPolicy {
    public static func credentialAccount(sourceID: Int64) -> String {
        "googleDrivePicker:\(sourceID)"
    }

    public static func displayName() -> String {
        "Google Drive (Picker)"
    }

    public static func fileIDs(from raw: String?) -> [String] {
        (raw ?? "")
            .split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func selection(_ ids: [String]) -> String {
        ids.joined(separator: "\n")
    }
}

/// Prototype provider for Google Drive's `drive.file` scope.
///
/// Google Picker returns the IDs of the files the user explicitly selected.
/// This provider persists those IDs in `Source.originalURL` (one per line) and
/// uses the ordinary Google Drive API for metadata and media reads. It never
/// lists a folder, because `drive.file` does not grant access to a picked
/// folder's children.
public struct GoogleDrivePickerProvider: RemoteLibraryProvider {
    public var sourceKind: SourceKind { .googleDrivePicker }

    private let fileIDs: [String]
    private let accessProvider: any CloudDriveAccessProviding
    private let session: URLSession
    private let cloud: CloudDriveProvider

    public init(fileIDs: [String],
                accessProvider: any CloudDriveAccessProviding,
                session: URLSession = .shared) {
        self.fileIDs = fileIDs
        self.accessProvider = accessProvider
        self.session = session
        self.cloud = CloudDriveProvider(provider: .googleDrive,
                                        accessProvider: accessProvider,
                                        session: session)
    }

    public static func from(source: Source,
                            credentialStore: CredentialStore = CredentialStore()) throws -> GoogleDrivePickerProvider {
        guard let sourceID = source.id,
              let raw = source.originalURL,
              let tokenData = try credentialStore.read(
                account: GoogleDrivePickerServerPolicy.credentialAccount(sourceID: sourceID)
              ),
              let token = try? JSONDecoder().decode(OAuthToken.self, from: tokenData)
        else {
            throw URLError(.userAuthenticationRequired)
        }
        let ids = GoogleDrivePickerServerPolicy.fileIDs(from: raw)
        guard !ids.isEmpty else { throw URLError(.badURL) }
        return GoogleDrivePickerProvider(
            fileIDs: ids,
            accessProvider: OAuthCloudDriveAccessProvider(
                token: token,
                sourceID: sourceID,
                tokenStore: OAuthTokenStore(credentialStore: credentialStore)
            )
        )
    }

    public func browse(path: String) async throws -> [RemoteNode] {
        var nodes: [RemoteNode] = []
        for id in fileIDs {
            let file = try await metadata(for: id)
            guard Self.isAudio(file) else { continue }
            nodes.append(RemoteNode(
                id: file.id,
                title: file.name,
                path: "file/\(file.id)",
                kind: .audio,
                sizeBytes: file.size.flatMap { Int64($0) },
                contentType: file.mimeType
            ))
        }
        return nodes
    }

    public func resolve(node: RemoteNode) async throws -> ResolvedAsset {
        try await cloud.resolve(node: node)
    }

    public func refresh() async throws {
        _ = try await browse(path: "")
    }

    public func accountLabel() async throws -> String? {
        try await cloud.accountLabel()
    }

    private func metadata(for id: String) async throws -> PickedFile {
        let access = try await accessProvider.access()
        let request = try CloudDriveAPI.request(
            provider: .googleDrive,
            endpoint: .metadataFile(id: id),
            accessToken: access.accessToken,
            environment: access.environment
        )
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(PickedFile.self, from: data)
    }

    private static func isAudio(_ file: PickedFile) -> Bool {
        let mime = file.mimeType.lowercased()
        if mime.hasPrefix("audio/") || mime == "application/ogg" { return true }
        let ext = file.name.split(separator: ".").last.map { $0.lowercased() } ?? ""
        return ["flac", "mp3", "m4a", "aac", "ogg", "opus", "wav", "aiff", "aif", "alac"].contains(ext)
    }

    private struct PickedFile: Decodable {
        var id: String
        var name: String
        var mimeType: String
        var size: String?
        var modifiedTime: String?
    }
}
