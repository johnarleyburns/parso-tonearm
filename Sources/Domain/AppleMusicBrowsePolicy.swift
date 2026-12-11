import Foundation

/// What an Apple Music browser should show for the current query.
///
/// Find is a discovery surface: an empty query browses the user's library and a
/// non-empty query searches the Apple Music catalog. My Music's Apple Music
/// scope is deliberately library-only, so a query (including one left behind
/// in the shared search field) must never replace the user's own library with
/// catalog results.
public enum AppleMusicBrowseDestination: Equatable, Sendable {
    case library
    case catalogSearch
}

public enum AppleMusicBrowsePolicy {
    public static func destination(
        libraryOnly: Bool,
        query: String
    ) -> AppleMusicBrowseDestination {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !libraryOnly, !trimmed.isEmpty else { return .library }
        return .catalogSearch
    }

    public static func showsCatalogSearch(libraryOnly: Bool, query: String) -> Bool {
        destination(libraryOnly: libraryOnly, query: query) == .catalogSearch
    }
}
