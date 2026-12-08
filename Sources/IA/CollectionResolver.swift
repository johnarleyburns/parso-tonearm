import Foundation

public struct IAMember: Equatable {
    public let identifier: String
    public let title: String?
    public let mediatype: String?
    public let creator: String?
    public let year: String?
    public let downloads: Int?

    public init(identifier: String,
                title: String?,
                mediatype: String?,
                creator: String? = nil,
                year: String? = nil,
                downloads: Int? = nil) {
        self.identifier = identifier
        self.title = title
        self.mediatype = mediatype
        self.creator = creator
        self.year = year
        self.downloads = downloads
    }
}

/// FR-2.4 collection & favorites resolution via the scrape API.
/// NOTE (Invariant #1): `scrape?q=` is confined to this file. This is member
/// enumeration of a user-supplied collection, never a search query UI.
public struct CollectionResolver {
    public static let memberCap = 500
    private static let audioMediatypes: Set<String> = ["audio", "etree"]

    public init() {}

    public struct Page: Decodable {
        struct Doc: Decodable {
            let identifier: String
            let title: StringOrArray?
            let mediatype: String?
            let creator: StringOrArray?
            let year: StringOrArray?
        }
        let items: [Doc]?
        let cursor: String?
        let total: Int?
    }

    /// Returns members (capped) and the true total count.
    public func resolve(collection identifier: String,
                        limit: Int? = nil,
                        sort: String? = nil) async throws -> (members: [IAMember], total: Int, capHit: Bool) {
        try await resolve(query: "collection:\(identifier)", limit: limit, sort: sort)
    }

    public func resolveFavorites(screenname: String) async throws -> (members: [IAMember], total: Int, capHit: Bool) {
        // Favorites are a fav-* collection.
        try await resolve(query: "collection:fav-\(screenname)")
    }

    private func resolve(query: String,
                         limit: Int? = nil,
                         sort: String? = nil) async throws -> (members: [IAMember], total: Int, capHit: Bool) {
        var members: [IAMember] = []
        var cursor: String?
        var total = 0
        let cap = min(max(limit ?? Self.memberCap, 1), Self.memberCap)

        repeat {
            var comps = URLComponents(string: "https://archive.org/services/search/v1/scrape")!
            var qi = [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "fields", value: "identifier,title,mediatype,creator,year"),
                URLQueryItem(name: "count", value: String(min(cap, 100)))
            ]
            if let sort, !sort.isEmpty {
                qi.append(URLQueryItem(name: "sort", value: sort))
            }
            if let cursor { qi.append(URLQueryItem(name: "cursor", value: cursor)) }
            comps.queryItems = qi

            let data = try await IAClient.shared.data(from: comps.url!)
            let page = try JSONDecoder().decode(Page.self, from: data)
            total = page.total ?? total

            for doc in page.items ?? [] {
                guard let mt = doc.mediatype, Self.audioMediatypes.contains(mt) else { continue }
                members.append(IAMember(
                    identifier: doc.identifier,
                    title: doc.title?.first,
                    mediatype: mt,
                    creator: doc.creator?.first,
                    year: doc.year?.first))
                if members.count >= cap { break }
            }
            cursor = page.cursor
        } while cursor != nil && members.count < cap

        let capHit = total > members.count && members.count >= cap
        return (members, total, capHit)
    }
}
