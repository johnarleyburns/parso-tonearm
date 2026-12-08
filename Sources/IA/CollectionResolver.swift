import Foundation

public struct IAMember: Equatable, Sendable {
    public let identifier: String
    public let title: String?
    public let mediatype: String?
    public let creator: String?
    public let year: String?
    public let downloads: Int?
    /// Item-level clearance evidence. `nil` means archive.org did not publish
    /// a license for this item, which is not the same as public domain.
    public let licenseURL: String?
    public let rights: String?
    public let date: String?
    /// The item's archive.org collections. Used to exclude known restricted
    /// pools (Great 78 research scans, the 2025 Unlocked Recordings settlement
    /// pool) even when a collection allowlist accidentally includes them.
    public let collections: [String]

    public init(identifier: String,
                title: String?,
                mediatype: String?,
                creator: String? = nil,
                year: String? = nil,
                downloads: Int? = nil,
                licenseURL: String? = nil,
                rights: String? = nil,
                date: String? = nil,
                collections: [String] = []) {
        self.identifier = identifier
        self.title = title
        self.mediatype = mediatype
        self.creator = creator
        self.year = year
        self.downloads = downloads
        self.licenseURL = licenseURL
        self.rights = rights
        self.date = date
        self.collections = collections
    }
}

/// archive.org returns `year` as a string from the scrape endpoint and as a
/// number from advanced search. Accept either so the display year survives.
enum StringOrNumber: Decodable {
    case string(String)
    case number(Int)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else {
            self = .string("")
        }
    }

    var first: String? {
        switch self {
        case .string(let value): return value.isEmpty ? nil : value
        case .number(let value): return String(value)
        }
    }
}

/// FR-2.4 collection & favorites resolution via the scrape API.
/// NOTE (Invariant #1): `scrape?q=` is confined to this file. This is member
/// enumeration of a user-supplied collection, never a search query UI.
public struct CollectionResolver {
    public static let memberCap = 500
    private static let audioMediatypes: Set<String> = ["audio", "etree"]

    public init() {}

    /// Popularity-sorted members for the Find collection pills. archive.org's
    /// scrape endpoint rejects a `sort` parameter, so this uses the
    /// advanced-search endpoint (which supports `sort[]=downloads desc`) and
    /// maps the same `IAMember` shape.
    public func resolvePopular(collection identifier: String,
                               limit: Int = 100,
                               mediatype: String? = nil,
                               rights: ArchiveRightsPolicy = .any) async throws -> (members: [IAMember], total: Int) {
        var query = "collection:\(identifier)"
        if let mediatype, !mediatype.isEmpty {
            query += " AND mediatype:\(mediatype)"
        }
        return try await resolvePopular(
            query: query, limit: limit, rights: rights)
    }

    /// Popularity-sorted members for a curated archive.org query (a
    /// collection, a Radio4all series, or a rights-qualified 78 RPM slice).
    /// The query itself is always app-authored, never a free-form user search.
    public func resolvePopular(query: String,
                               limit: Int = 100,
                               rights: ArchiveRightsPolicy = .any) async throws -> (members: [IAMember], total: Int) {
        let rows = min(max(limit, 1), 100)
        var comps = URLComponents(string: "https://archive.org/advancedsearch.php")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "mediatype"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "year"),
            URLQueryItem(name: "fl[]", value: "date"),
            URLQueryItem(name: "fl[]", value: "licenseurl"),
            URLQueryItem(name: "fl[]", value: "rights"),
            URLQueryItem(name: "fl[]", value: "collection"),
            URLQueryItem(name: "rows", value: String(rows)),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "output", value: "json"),
            URLQueryItem(name: "sort[]", value: "downloads desc"),
        ]
        let data = try await IAClient.shared.data(from: comps.url!)
        let page = try JSONDecoder().decode(AdvancedSearchPage.self, from: data)
        let members = (page.response?.docs ?? []).compactMap { doc -> IAMember? in
            guard let mt = doc.mediatype,
                  Self.audioMediatypes.contains(mt) else { return nil }
            let collections = doc.collection?.values ?? []
            let member = IAMember(
                identifier: doc.identifier,
                title: doc.title?.first,
                mediatype: mt,
                creator: doc.creator?.first,
                year: doc.year?.first,
                licenseURL: doc.licenseurl?.first,
                rights: doc.rights?.first,
                date: doc.date?.first,
                collections: collections)
            guard rights.permits(
                licenseURL: member.licenseURL,
                rights: member.rights,
                date: member.date ?? member.year,
                collections: member.collections)
            else { return nil }
            return member
        }
        return (members, page.response?.numFound ?? members.count)
    }

    private struct AdvancedSearchPage: Decodable {
        struct Response: Decodable {
            struct Doc: Decodable {
                let identifier: String
                let title: StringOrArray?
                let mediatype: String?
                let creator: StringOrArray?
                let year: StringOrNumber?
                let date: StringOrArray?
                let licenseurl: StringOrArray?
                let rights: StringOrArray?
                let collection: StringOrArray?
            }
            let docs: [Doc]?
            let numFound: Int?
        }
        let response: Response?
    }

    public struct Page: Decodable {
        struct Doc: Decodable {
            let identifier: String
            let title: StringOrArray?
            let mediatype: String?
            let creator: StringOrArray?
            let year: StringOrNumber?
        }
        let items: [Doc]?
        let cursor: String?
        let total: Int?
    }

    /// Returns members (capped) and the true total count.
    public func resolve(collection identifier: String,
                        limit: Int? = nil) async throws -> (members: [IAMember], total: Int, capHit: Bool) {
        try await resolve(query: "collection:\(identifier)", limit: limit)
    }

    public func resolveFavorites(screenname: String) async throws -> (members: [IAMember], total: Int, capHit: Bool) {
        // Favorites are a fav-* collection.
        try await resolve(query: "collection:fav-\(screenname)")
    }

    private func resolve(query: String,
                         limit: Int? = nil) async throws -> (members: [IAMember], total: Int, capHit: Bool) {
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
