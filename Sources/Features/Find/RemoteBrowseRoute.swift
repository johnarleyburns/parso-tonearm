import Foundation
import TonearmCore

/// A pushed local artist/album destination from unified search. A distinct
/// Hashable wrapper avoids registering a second `LibraryBrowse.Entry`
/// destination on top of the one `LibraryView` already owns for its scopes.
struct LocalBrowseRoute: Hashable {
    var entry: LibraryBrowse.Entry
}

/// A pushed remote-library destination that opens at a provider-native path
/// (for example a search hit's artist or album) instead of always at the root.
struct RemoteBrowseRoute: Hashable {
    var source: Source
    var path: String?
}
