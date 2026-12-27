import Foundation

/// One row in the app-wide search list. Local songs/artists/albums and
/// provider search hits share the same shape so My Music and Find can render a
/// genuinely unified result list instead of separate, type-specific scopes.
public struct UnifiedSearchResult: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case song
        case artist
        case album
        case folder
    }

    public var id: String
    public var kind: Kind
    public var title: String
    /// Always begins with the kind ("Song", "Artist", "Album") so the unified
    /// list tells the user what each row is before they tap it.
    public var subtitle: String
    public var localEntry: LibraryBrowse.Entry?
    public var remoteHit: RemoteSearchHit?
    public var remoteSource: Source?
    public var isInLibrary: Bool

    public init(id: String,
                kind: Kind,
                title: String,
                subtitle: String,
                localEntry: LibraryBrowse.Entry? = nil,
                remoteHit: RemoteSearchHit? = nil,
                remoteSource: Source? = nil,
                isInLibrary: Bool = false) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.localEntry = localEntry
        self.remoteHit = remoteHit
        self.remoteSource = remoteSource
        self.isInLibrary = isInLibrary
    }
}

public enum UnifiedSearchBuilder {
    public static let defaultLimit = 80

    public static func localResults(query rawQuery: String,
                                    matchedTracks: [TrackRow],
                                    allTracks: [TrackRow],
                                    limit: Int = defaultLimit) -> [UnifiedSearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = SearchQueryBuilder.tokenize(query)
        guard !terms.isEmpty else { return [] }

        let artistEntries = LibraryBrowse.sections(for: .artists, rows: allTracks)
            .flatMap(\.entries)
            .filter { matches($0.title, terms: terms) }
            .prefix(20)
        let albumEntries = LibraryBrowse.sections(for: .albums, rows: allTracks)
            .flatMap(\.entries)
            .filter { matches($0.title, terms: terms) }
            .prefix(20)
        let songEntries = LibraryBrowse.sections(for: .songs, rows: Array(matchedTracks.prefix(300)))
            .flatMap(\.entries)
            .prefix(max(1, limit - artistEntries.count - albumEntries.count))

        var results: [UnifiedSearchResult] = []
        results.reserveCapacity(artistEntries.count + albumEntries.count + songEntries.count)
        results.append(contentsOf: artistEntries.map { localResult(entry: $0) })
        results.append(contentsOf: albumEntries.map { localResult(entry: $0) })
        results.append(contentsOf: songEntries.map { localResult(entry: $0) })

        let foldedQuery = query.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                        locale: .current)
        return results.sorted { lhs, rhs in
            let leftRank = rank(lhs, query: foldedQuery)
            let rightRank = rank(rhs, query: foldedQuery)
            if leftRank != rightRank { return leftRank < rightRank }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    public static func subtitle(for entry: LibraryBrowse.Entry) -> String {
        let kind: String
        switch entry.kind {
        case .song: kind = String(localized: "Song", bundle: .module)
        case .artist: kind = String(localized: "Artist", bundle: .module)
        case .album: kind = String(localized: "Album", bundle: .module)
        case .genre: kind = String(localized: "Genre", bundle: .module)
        }
        guard let detail = entry.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !detail.isEmpty else { return kind }
        return "\(kind) · \(detail)"
    }

    private static func localResult(entry: LibraryBrowse.Entry) -> UnifiedSearchResult {
        let kind: UnifiedSearchResult.Kind
        switch entry.kind {
        case .artist: kind = .artist
        case .album: kind = .album
        case .song, .genre: kind = .song
        }
        return UnifiedSearchResult(
            id: "local:\(entry.id)",
            kind: kind,
            title: entry.title,
            subtitle: subtitle(for: entry),
            localEntry: entry,
            isInLibrary: true)
    }

    private static func matches(_ value: String, terms: [String]) -> Bool {
        terms.allSatisfy { term in
            value.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    private static func rank(_ result: UnifiedSearchResult, query: String) -> Int {
        let title = result.title.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                         locale: .current)
        let matchRank: Int
        if title == query {
            matchRank = 0
        } else if title.hasPrefix(query) {
            matchRank = 1
        } else {
            matchRank = 2
        }
        let kindRank: Int
        switch result.kind {
        case .artist: kindRank = 0
        case .album: kindRank = 1
        case .folder: kindRank = 2
        case .song: kindRank = 3
        }
        // Match quality dominates; within an equal match, artists and albums
        // lead so a query for an act or record surfaces that context first.
        return matchRank * 10 + kindRank
    }
}
