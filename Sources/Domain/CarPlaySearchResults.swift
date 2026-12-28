import Foundation

/// CarPlay's search results by kind, sized for a car's short list.
public struct CarPlaySearchResults: Equatable, Sendable {
    public var artists: [LibraryBrowse.Entry] = []
    public var albums: [LibraryBrowse.Entry] = []
    public var songs: [TrackRow] = []

    public init() {}

    public var count: Int { artists.count + albums.count + songs.count }

    /// `matched` are the songs the library search found, best first; `all` is the whole library.
    public static func make(query: String, matched: [TrackRow], all: [TrackRow], limit: Int) -> CarPlaySearchResults {
        guard !matched.isEmpty, limit > 0 else { return CarPlaySearchResults() }
        var result = CarPlaySearchResults()
        // Same name matching and order as Find.
        let named = UnifiedSearchBuilder.localResults(query: query, matchedTracks: matched, allTracks: all)
        let artists = named.filter { $0.kind == .artist }.compactMap(\.localEntry)
        var albums = named.filter { $0.kind == .album }.compactMap(\.localEntry)

        // "Tasty Kelis" is neither the album's name nor the artist's, but every song on it matches.
        let matchedIDs = Set(matched.map(\.id))
        let known = Set(albums.map(\.id))
        albums += LibraryBrowse.sections(for: .albums, rows: all).flatMap(\.entries).filter { entry in
            !known.contains(entry.id) && entry.rows.count > 1 && entry.rows.allSatisfy { matchedIDs.contains($0.id) }
        }

        result.artists = Array(artists.prefix(max(1, limit / 6)))
        result.albums = Array(albums.prefix(max(1, limit / 3)))
        result.songs = Array(matched.prefix(max(0, limit - result.artists.count - result.albums.count)))
        return result
    }
}
