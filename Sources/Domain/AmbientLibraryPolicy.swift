import Foundation

/// The bundled CC0 ambient sounds are a special library: they belong only on
/// My Music's dedicated Ambient tab. Every other Songs/Albums/Artists surface
/// (Listen shelves, My Music, Find's local results) hides them so real music
/// browsing is not diluted by the built-in rain/ocean/water loops.
public enum AmbientLibraryPolicy {
    public static func isAmbient(_ row: TrackRow) -> Bool {
        row.asset?.kind == .builtIn
    }

    public static func visibleRows(_ rows: [TrackRow]) -> [TrackRow] {
        rows.filter { !isAmbient($0) }
    }

    /// Podcast episodes are ordinary `TrackRow`s so playback, history and
    /// downloads stay on the shared remote path, but they are spoken-word
    /// library content. Keep them out of My Music's music-only browse scopes;
    /// My Music > Podcasts and the podcast show page are their home.
    public static func isPodcast(_ row: TrackRow) -> Bool {
        row.source?.kind == .podcast
    }

    public static func musicRows(_ rows: [TrackRow]) -> [TrackRow] {
        visibleRows(rows).filter { !isPodcast($0) }
    }

    public static func ambientRows(_ rows: [TrackRow]) -> [TrackRow] {
        rows.filter(isAmbient)
    }

    public static func visibleSections(_ sections: [LibraryBrowse.Section]) -> [LibraryBrowse.Section] {
        sections.compactMap { section in
            let entries = section.entries.compactMap { entry -> LibraryBrowse.Entry? in
                let rows = visibleRows(entry.rows)
                guard !rows.isEmpty else { return nil }
                var copy = entry
                copy.rows = rows
                return copy
            }
            guard !entries.isEmpty else { return nil }
            return LibraryBrowse.Section(indexTitle: section.indexTitle, entries: entries)
        }
    }
}
