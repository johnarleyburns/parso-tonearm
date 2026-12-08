import Foundation

/// Decides where a remote library opens when the user enters it from the
/// Libraries list.
///
/// Music servers (Plex, Jellyfin, Emby, Subsonic) and WebDAV are live catalog
/// views: their root is the only stable entry point when albums/tracks have
/// been added, removed, or reorganized on the server. Restoring a remembered
/// album/folder path made a changed library look stale (for example Plex
/// reopening directly on the three-track Chopin album after ten new albums
/// were added).
///
/// Cloud-drive and folder-style sources keep their resume behavior: their
/// last-browsed folder is still a useful location, and they are not music
/// server catalogs whose hierarchy can change independently.
public enum RemoteLibraryOpenPolicy {
    public static func opensAtRoot(_ kind: SourceKind) -> Bool {
        switch kind {
        case .subsonic, .webDAV, .smb, .jellyfin, .emby, .plex:
            return true
        default:
            return false
        }
    }

    /// The path to use when a library is opened normally (not from an
    /// explicit search hit). Explicit deep links still win in the caller.
    public static func resumedPath(for source: Source) -> String {
        guard !opensAtRoot(source.kind) else { return "" }
        return source.lastBrowsedPath ?? ""
    }
}
