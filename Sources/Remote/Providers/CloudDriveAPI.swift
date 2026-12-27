import Foundation
import ParsoAudioStreaming

public enum CloudDriveAPI {
    public enum Provider: String, CaseIterable, Equatable, Codable, Sendable {
        case dropbox
        case googleDrive
        case oneDrive
        case pCloud
        case box
        case yandexDisk

        public init?(sourceKind: SourceKind) {
            switch sourceKind {
            case .dropbox: self = .dropbox
            case .googleDrive: self = .googleDrive
            case .oneDrive: self = .oneDrive
            case .pCloud: self = .pCloud
            case .box: self = .box
            case .yandexDisk: self = .yandexDisk
            default: return nil
            }
        }

        public var sourceKind: SourceKind {
            switch self {
            case .dropbox: return .dropbox
            case .googleDrive: return .googleDrive
            case .oneDrive: return .oneDrive
            case .pCloud: return .pCloud
            case .box: return .box
            case .yandexDisk: return .yandexDisk
            }
        }
    }

    public struct Environment: Equatable, Codable, Sendable {
        public var baseURL: URL

        public init(baseURL: URL) {
            self.baseURL = baseURL
        }

        public static func production(provider: Provider) -> Environment {
            switch provider {
            case .dropbox:
                return Environment(baseURL: URL(string: "https://api.dropboxapi.com")!)
            case .googleDrive:
                return Environment(baseURL: URL(string: "https://www.googleapis.com")!)
            case .oneDrive:
                return Environment(baseURL: URL(string: "https://graph.microsoft.com")!)
            case .pCloud:
                return Environment(baseURL: URL(string: "https://api.pcloud.com")!)
            case .box:
                return Environment(baseURL: URL(string: "https://api.box.com")!)
            case .yandexDisk:
                return Environment(baseURL: URL(string: "https://cloud-api.yandex.net")!)
            }
        }
    }

    public enum Endpoint: Equatable {
        case list(containerID: String?)
        case resolveFile(id: String, path: String?)
        /// Metadata for one file. Used by Google Drive Picker,
        /// where the app has file IDs rather than a folder to list.
        case metadataFile(id: String)
        /// Audio files whose name matches, anywhere in the drive. Box, Dropbox and OneDrive only.
        case search(query: String, limit: Int)
        /// Folders whose name matches: often an artist or album. Box and Dropbox need a request of
        /// their own; OneDrive's one search already returns both.
        case searchFolders(query: String, limit: Int)
    }

    public enum Error: Swift.Error, Equatable {
        case malformedResponse
        case missingField(String)
        case unsupportedProvider
    }

    public static func request(provider: Provider,
                        endpoint: Endpoint,
                        accessToken: String,
                        environment: Environment? = nil) throws -> URLRequest {
        let environment = environment ?? .production(provider: provider)
        switch (provider, endpoint) {
        case (.dropbox, .list(let containerID)):
            var request = URLRequest(url: environment.baseURL
                .appendingPathComponent("2", isDirectory: true)
                .appendingPathComponent("files", isDirectory: true)
                .appendingPathComponent("list_folder"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "path": containerID ?? "",
                "recursive": false,
                "include_deleted": false,
            ])
            return request

        case (.dropbox, .resolveFile(let id, let path)):
            var request = URLRequest(url: environment.baseURL
                .appendingPathComponent("2", isDirectory: true)
                .appendingPathComponent("files", isDirectory: true)
                .appendingPathComponent("get_temporary_link"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["path": path ?? id])
            return request

        case (.googleDrive, .list(let containerID)):
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("drive", isDirectory: true)
                .appendingPathComponent("v3", isDirectory: true)
                .appendingPathComponent("files"), resolvingAgainstBaseURL: false)!
            let parent = containerID ?? "root"
            components.queryItems = [
                URLQueryItem(name: "q", value: "'\(parent)' in parents and trashed = false"),
                URLQueryItem(name: "fields", value: "files(id,name,mimeType,size,modifiedTime)"),
                URLQueryItem(name: "pageSize", value: "\(RemotePathPolicy.defaultPageCap)"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
                URLQueryItem(name: "includeItemsFromAllDrives", value: "true"),
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.googleDrive, .resolveFile(let id, _)):
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("drive", isDirectory: true)
                .appendingPathComponent("v3", isDirectory: true)
                .appendingPathComponent("files", isDirectory: true)
                .appendingPathComponent(id), resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "alt", value: "media"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.googleDrive, .metadataFile(let id)):
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("drive", isDirectory: true)
                .appendingPathComponent("v3", isDirectory: true)
                .appendingPathComponent("files", isDirectory: true)
                .appendingPathComponent(id), resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "fields", value: "id,name,mimeType,size,modifiedTime"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.oneDrive, .list(let containerID)):
            let root = environment.baseURL
                .appendingPathComponent("v1.0", isDirectory: true)
                .appendingPathComponent("me", isDirectory: true)
                .appendingPathComponent("drive", isDirectory: true)
            let url = if let containerID {
                root.appendingPathComponent("items", isDirectory: true)
                    .appendingPathComponent(containerID, isDirectory: true)
                    .appendingPathComponent("children")
            } else {
                root.appendingPathComponent("root", isDirectory: true)
                    .appendingPathComponent("children")
            }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.oneDrive, .resolveFile(let id, _)):
            var request = URLRequest(url: environment.baseURL
                .appendingPathComponent("v1.0", isDirectory: true)
                .appendingPathComponent("me", isDirectory: true)
                .appendingPathComponent("drive", isDirectory: true)
                .appendingPathComponent("items", isDirectory: true)
                .appendingPathComponent(id, isDirectory: true)
                .appendingPathComponent("content"))
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.pCloud, .list(let containerID)):
            var components = URLComponents(url: environment.baseURL.appendingPathComponent("listfolder"),
                                           resolvingAgainstBaseURL: false)!
            let value = containerID ?? "/"
            let key = value.allSatisfy(\.isNumber) ? "folderid" : "path"
            components.queryItems = [URLQueryItem(name: key, value: value)]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.pCloud, .resolveFile(let id, let path)):
            var components = URLComponents(url: environment.baseURL.appendingPathComponent("getfilelink"),
                                           resolvingAgainstBaseURL: false)!
            if let path {
                components.queryItems = [URLQueryItem(name: "path", value: path)]
            } else {
                components.queryItems = [URLQueryItem(name: "fileid", value: id)]
            }
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.box, .list(let containerID)):
            // Box's root folder has the fixed, well-known id "0" — unlike Dropbox's empty path or
            // Google Drive's "root" alias, Box has no alias and expects the literal id.
            let folderID = containerID ?? "0"
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("2.0", isDirectory: true)
                .appendingPathComponent("folders", isDirectory: true)
                .appendingPathComponent(folderID, isDirectory: true)
                .appendingPathComponent("items"), resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "fields", value: "name,size,type"),
                // Box's own page max (not a real pagination loop — same single-page-request shape
                // every other provider here uses; RemotePathPolicy.cappedPage truncates further).
                URLQueryItem(name: "limit", value: "1000"),
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.box, .resolveFile(let id, _)):
            var request = URLRequest(url: environment.baseURL
                .appendingPathComponent("2.0", isDirectory: true)
                .appendingPathComponent("files", isDirectory: true)
                .appendingPathComponent(id, isDirectory: true)
                .appendingPathComponent("content"))
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.yandexDisk, .list(let containerID)):
            // Yandex's own resource "path" field already comes back disk:/-prefixed and is stored
            // as-is as this app's folder id (CloudDriveItem.id), so a child folder's containerID
            // is already the exact value this endpoint's own `path` parameter expects. The disk
            // root is requested as "disk:/".
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("v1", isDirectory: true)
                .appendingPathComponent("disk", isDirectory: true)
                .appendingPathComponent("resources"), resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "path", value: containerID ?? "disk:/"),
                URLQueryItem(name: "limit", value: "1000"),
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.yandexDisk, .resolveFile(let id, _)):
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("v1", isDirectory: true)
                .appendingPathComponent("disk", isDirectory: true)
                .appendingPathComponent("resources", isDirectory: true)
                .appendingPathComponent("download"), resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "path", value: id)]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.box, .search(let query, let limit)):
            var components = URLComponents(url: environment.baseURL
                .appendingPathComponent("2.0", isDirectory: true)
                .appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
            // Box reads uppercase AND/OR/NOT and double quotes as operators.
            let words = query.lowercased().replacingOccurrences(of: "\"", with: "")
            components.queryItems = [
                URLQueryItem(name: "query", value: words),
                URLQueryItem(name: "type", value: "file"),
                URLQueryItem(name: "content_types", value: "name"),
                URLQueryItem(name: "file_extensions",
                             value: RemotePathPolicy.audioExtensions.sorted().joined(separator: ",")),
                URLQueryItem(name: "fields", value: "name,size,type,parent"),
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 200)))),
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (.box, .searchFolders(let query, let limit)):
            var request = try Self.request(provider: .box, endpoint: .search(query: query, limit: limit),
                                           accessToken: accessToken, environment: environment)
            guard let url = request.url,
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw Error.malformedResponse
            }
            components.queryItems = components.queryItems?.compactMap { item in
                switch item.name {
                case "type": return URLQueryItem(name: "type", value: "folder")
                case "file_extensions": return nil
                default: return item
                }
            }
            request.url = components.url
            return request

        case (.dropbox, .search(let query, let limit)), (.dropbox, .searchFolders(let query, let limit)):
            let filter: (key: String, value: [String]) = if case .searchFolders = endpoint {
                ("file_categories", ["folder"])
            } else {
                ("file_extensions", RemotePathPolicy.audioExtensions.sorted())
            }
            var request = URLRequest(url: environment.baseURL
                .appendingPathComponent("2", isDirectory: true)
                .appendingPathComponent("files", isDirectory: true)
                .appendingPathComponent("search_v2"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "query": query,
                "options": [
                    "filename_only": true,
                    "file_status": "active",
                    filter.key: filter.value,
                    "max_results": max(1, min(limit, 1000)),
                ] as [String: Any],
            ])
            return request

        case (.oneDrive, .search(let query, _)):
            // The query sits inside the path as an OData string, so a quote is doubled and
            // everything outside the unreserved set is escaped by hand.
            let unreserved = CharacterSet(charactersIn:
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            let literal = query.replacingOccurrences(of: "'", with: "''")
                .addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
            guard var components = URLComponents(url: environment.baseURL, resolvingAgainstBaseURL: false) else {
                throw Error.malformedResponse
            }
            let base = components.percentEncodedPath.hasSuffix("/")
                ? String(components.percentEncodedPath.dropLast()) : components.percentEncodedPath
            components.percentEncodedPath = "\(base)/v1.0/me/drive/root/search(q='\(literal)')"
            // Graph cannot filter this call by file type; the provider keeps only audio.
            components.queryItems = [
                URLQueryItem(name: "$top", value: "200"),
                URLQueryItem(name: "$select", value: "id,name,size,file,folder,audio,parentReference"),
            ]
            guard let url = components.url else { throw Error.malformedResponse }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case (_, .metadataFile), (_, .search), (_, .searchFolders):
            throw Error.unsupportedProvider
        }
    }

    public static func decodeListing(provider: Provider, data: Data) throws -> [CloudDriveItem] {
        let object = try jsonObject(data)
        switch provider {
        case .dropbox:
            guard let dict = object as? [String: Any],
                  let entries = dict["entries"] as? [[String: Any]] else {
                throw Error.missingField("entries")
            }
            return try entries.map(decodeDropboxItem)
        case .googleDrive:
            guard let dict = object as? [String: Any],
                  let files = dict["files"] as? [[String: Any]] else {
                throw Error.missingField("files")
            }
            return try files.map(decodeGoogleItem)
        case .oneDrive:
            guard let dict = object as? [String: Any],
                  let values = dict["value"] as? [[String: Any]] else {
                throw Error.missingField("value")
            }
            return try values.map(decodeOneDriveItem)
        case .pCloud:
            guard let dict = object as? [String: Any],
                  int(dict["result"]) ?? 0 == 0,
                  let metadata = dict["metadata"] as? [String: Any],
                  let contents = metadata["contents"] as? [[String: Any]] else {
                throw Error.missingField("metadata.contents")
            }
            return try contents.map(decodePCloudItem)
        case .box:
            guard let dict = object as? [String: Any],
                  let entries = dict["entries"] as? [[String: Any]] else {
                throw Error.missingField("entries")
            }
            return try entries.map(decodeBoxItem)
        case .yandexDisk:
            guard let dict = object as? [String: Any],
                  let embedded = dict["_embedded"] as? [String: Any],
                  let items = embedded["items"] as? [[String: Any]] else {
                throw Error.missingField("_embedded.items")
            }
            return try items.map(decodeYandexItem)
        }
    }

    /// Dropbox wraps each search match; Box and OneDrive answer in their listing's shape.
    public static func decodeSearch(provider: Provider, data: Data) throws -> [CloudDriveItem] {
        guard provider == .dropbox else { return try decodeListing(provider: provider, data: data) }
        guard let dict = try jsonObject(data) as? [String: Any],
              let matches = dict["matches"] as? [[String: Any]] else {
            throw Error.missingField("matches")
        }
        return try matches
            .compactMap { ($0["metadata"] as? [String: Any])?["metadata"] as? [String: Any] }
            .map(decodeDropboxItem)
    }

    public static func decodeResolvedAsset(provider: Provider,
                                    data: Data,
                                    fallbackSize: Int64? = nil) throws -> ResolvedAsset {
        let object = try jsonObject(data)
        switch provider {
        case .dropbox:
            guard let dict = object as? [String: Any],
                  let link = string(dict["link"]),
                  let url = URL(string: link) else {
                throw Error.missingField("link")
            }
            let metadata = dict["metadata"] as? [String: Any]
            return ResolvedAsset(url: url, sizeBytes: int64(metadata?["size"]) ?? fallbackSize)
        case .pCloud:
            guard let dict = object as? [String: Any],
                  let hosts = dict["hosts"] as? [String],
                  let host = hosts.first,
                  let path = string(dict["path"]),
                  let url = URL(string: "https://\(host)\(path)") else {
                throw Error.missingField("hosts.path")
            }
            return ResolvedAsset(url: url, sizeBytes: fallbackSize)
        case .yandexDisk:
            // The Link object: {"href": "...", "method": "GET", "templated": false}. Unlike
            // Dropbox/pCloud's temp links, Yandex's own docs say this href still needs the
            // original OAuth token on the follow-up request — CloudDriveProvider.resolve(node:)
            // attaches that header itself after this decode, since the token isn't available here.
            guard let dict = object as? [String: Any],
                  let href = string(dict["href"]),
                  let url = URL(string: href) else {
                throw Error.missingField("href")
            }
            return ResolvedAsset(url: url, sizeBytes: fallbackSize)
        case .googleDrive, .oneDrive, .box:
            throw Error.unsupportedProvider
        }
    }

    private static func decodeDropboxItem(_ dict: [String: Any]) throws -> CloudDriveItem {
        let tag = try requiredString(dict[".tag"], field: ".tag")
        let id = string(dict["id"]) ?? string(dict["path_lower"]) ?? string(dict["path_display"]) ?? UUID().uuidString
        let name = try requiredString(dict["name"], field: "name")
        let path = string(dict["path_lower"]) ?? string(dict["path_display"]) ?? id
        return CloudDriveItem(
            id: id,
            name: name,
            path: path,
            kind: tag == "folder" ? .folder : .file,
            sizeBytes: int64(dict["size"]),
            contentType: inferredContentType(name: name),
            temporaryURL: nil,
            folderName: string(dict["path_display"]).flatMap {
                $0.split(separator: "/").dropLast().last.map(String.init)
            }
        )
    }

    private static func decodeGoogleItem(_ dict: [String: Any]) throws -> CloudDriveItem {
        let id = try requiredString(dict["id"], field: "id")
        let name = try requiredString(dict["name"], field: "name")
        let mimeType = string(dict["mimeType"])
        return CloudDriveItem(
            id: id,
            name: name,
            path: id,
            kind: mimeType == "application/vnd.google-apps.folder" ? .folder : .file,
            sizeBytes: int64(dict["size"]),
            contentType: mimeType,
            temporaryURL: nil
        )
    }

    private static func decodeOneDriveItem(_ dict: [String: Any]) throws -> CloudDriveItem {
        let id = try requiredString(dict["id"], field: "id")
        let name = try requiredString(dict["name"], field: "name")
        let isFolder = dict["folder"] is [String: Any]
        let file = dict["file"] as? [String: Any]
        let downloadURL = string(dict["@microsoft.graph.downloadUrl"]).flatMap(URL.init(string:))
        return CloudDriveItem(
            id: id,
            name: name,
            path: id,
            kind: isFolder ? .folder : .file,
            sizeBytes: int64(dict["size"]),
            contentType: string(file?["mimeType"]),
            temporaryURL: downloadURL,
            folderName: string((dict["parentReference"] as? [String: Any])?["name"]),
            tags: (dict["audio"] as? [String: Any]).map {
                .init(title: string($0["title"]), artist: string($0["artist"]), album: string($0["album"]))
            }
        )
    }

    private static func decodePCloudItem(_ dict: [String: Any]) throws -> CloudDriveItem {
        let isFolder = bool(dict["isfolder"]) ?? false
        let id = isFolder
            ? string(dict["folderid"]) ?? string(dict["path"]) ?? UUID().uuidString
            : string(dict["fileid"]) ?? string(dict["path"]) ?? UUID().uuidString
        let name = try requiredString(dict["name"], field: "name")
        return CloudDriveItem(
            id: id,
            name: name,
            path: string(dict["path"]) ?? id,
            kind: isFolder ? .folder : .file,
            sizeBytes: int64(dict["size"]),
            contentType: string(dict["contenttype"]),
            temporaryURL: nil
        )
    }

    private static func decodeBoxItem(_ dict: [String: Any]) throws -> CloudDriveItem {
        let id = try requiredString(dict["id"], field: "id")
        let name = try requiredString(dict["name"], field: "name")
        let isFolder = string(dict["type"]) == "folder"
        return CloudDriveItem(
            id: id,
            name: name,
            path: id,
            kind: isFolder ? .folder : .file,
            sizeBytes: int64(dict["size"]),
            contentType: inferredContentType(name: name),
            temporaryURL: nil,
            folderName: string((dict["parent"] as? [String: Any])?["name"])
        )
    }

    /// Dropbox and Box never return a content type in their listing (unlike Google Drive's
    /// `mimeType`/OneDrive's `file.mimeType`), and their resolved stream URLs are extensionless
    /// signed links — AVFoundation gets no format hint at all once the file is cached and played
    /// from disk. The listing's own file name is the one place these two providers do carry the
    /// extension; reuse the same extension→MIME mapping the cache/player layer already applies to
    /// a URL's path extension.
    private static func inferredContentType(name: String) -> String? {
        RemoteAudioURL.contentTypeMIME(for: URL(fileURLWithPath: name))
    }

    private static func decodeYandexItem(_ dict: [String: Any]) throws -> CloudDriveItem {
        let path = try requiredString(dict["path"], field: "path")
        let name = try requiredString(dict["name"], field: "name")
        let isFolder = string(dict["type"]) == "dir"
        return CloudDriveItem(
            id: path,
            name: name,
            path: path,
            kind: isFolder ? .folder : .file,
            sizeBytes: int64(dict["size"]),
            contentType: string(dict["mime_type"]),
            temporaryURL: nil
        )
    }

    private static func jsonObject(_ data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            throw Error.malformedResponse
        }
    }

    private static func requiredString(_ value: Any?, field: String) throws -> String {
        guard let decoded = string(value), !decoded.isEmpty else {
            throw Error.missingField(field)
        }
        return decoded
    }

    private static func string(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let int64 = value as? Int64 { return int64 }
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String { return Bool(string) }
        return nil
    }

    private static func pathComponent(_ raw: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/\\"))
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    /// Provider-native "who is this account" request, used to persist an OAuth
    /// account label so detach/reattach can reuse the same library Source.
    /// OneDrive requires the `User.Read` delegated scope; Google Drive's
    /// `about` endpoint is best-effort under `drive.file`; Dropbox requires
    /// `account_info.read`.
    public static func accountRequest(provider: Provider, accessToken: String,
                                      environment: Environment? = nil) -> URLRequest? {
        let environment = environment ?? .production(provider: provider)
        func get(_ components: (URL) -> URL) -> URLRequest {
            var request = URLRequest(url: components(environment.baseURL))
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request
        }
        switch provider {
        case .googleDrive:
            var components = URLComponents(
                url: environment.baseURL.appendingPathComponent("drive")
                    .appendingPathComponent("v3").appendingPathComponent("about"),
                resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "fields", value: "user(emailAddress,permissionId)")]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request
        case .oneDrive:
            var components = URLComponents(
                url: environment.baseURL.appendingPathComponent("v1.0")
                    .appendingPathComponent("me"),
                resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "$select", value: "id,userPrincipalName,mail")]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request
        case .dropbox:
            var request = URLRequest(url: environment.baseURL
                .appendingPathComponent("2").appendingPathComponent("users")
                .appendingPathComponent("get_current_account"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("null".utf8)
            return request
        case .box:
            return get { $0.appendingPathComponent("2.0").appendingPathComponent("users")
                .appendingPathComponent("me") }
        case .pCloud:
            return get { $0.appendingPathComponent("userinfo") }
        case .yandexDisk:
            return get { $0.appendingPathComponent("v1").appendingPathComponent("disk") }
        }
    }

    /// Extracts a stable account label from the provider's own account response.
    public static func decodeAccountLabel(provider: Provider, data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        func text(_ value: Any?) -> String? {
            let raw: String?
            if let string = value as? String { raw = string }
            else if let number = value as? NSNumber { raw = number.stringValue }
            else { raw = nil }
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else { return nil }
            return trimmed
        }
        switch provider {
        case .googleDrive:
            let user = object["user"] as? [String: Any]
            return text(user?["emailAddress"]) ?? text(user?["permissionId"])
        case .oneDrive:
            return text(object["userPrincipalName"]) ?? text(object["mail"]) ?? text(object["id"])
        case .dropbox:
            return text(object["email"]) ?? text(object["account_id"])
        case .box:
            return text(object["login"]) ?? text(object["id"])
        case .pCloud:
            return text(object["email"]) ?? text(object["userid"])
        case .yandexDisk:
            let user = object["user"] as? [String: Any]
            return text(user?["login"]) ?? text(user?["uid"]) ?? text(user?["display_name"])
        }
    }
}

public struct CloudDriveItem: Equatable {
    public enum Kind: Equatable {
        case folder
        case file
    }

    public var id: String
    public var name: String
    public var path: String
    public var kind: Kind
    public var sizeBytes: Int64?
    public var contentType: String?
    public var temporaryURL: URL?
    /// The containing folder's name, shown under a search result.
    public var folderName: String? = nil
    /// What the drive itself read from the song. OneDrive only.
    public var tags: Tags? = nil

    public struct Tags: Equatable {
        public var title: String?
        public var artist: String?
        public var album: String?
    }

    public var isAudio: Bool {
        if let contentType, contentType.lowercased().hasPrefix("audio/") {
            return true
        }
        return RemotePathPolicy.acceptsAudioFile(path: name) || RemotePathPolicy.acceptsAudioFile(path: path)
    }
}
