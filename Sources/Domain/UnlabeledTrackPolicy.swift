import Foundation

/// What belongs in My Music's "Unlabeled" scope: tracks whose artist or album
/// is genuinely missing, still a placeholder, or a legacy import artifact that
/// copied the filename into the artist. Properly tagged tracks stay out.
public enum UnlabeledTrackPolicy {
    /// Album titles that identify an import bucket rather than a real album.
    private static let genericAlbumTitles: Set<String> = ["local files"]

    public static func isUnlabeled(_ row: TrackRow) -> Bool {
        let title = TrackArtistDisplayPolicy.normalized(row.track.title)
        let artistNames = [row.artist?.name, row.album?.albumArtist, row.album?.artist]
            .compactMap { $0?.nilIfBlank }
        let hasMeaningfulArtist = artistNames.contains { value in
            let key = TrackArtistDisplayPolicy.normalized(value)
            return !key.isEmpty && key != title && key != "unknown artist" && key != "unknown"
        }

        let albumKey = row.album?.title.nilIfBlank.map(TrackArtistDisplayPolicy.normalized)
        let missingAlbum = albumKey == nil
            || albumKey == "unknown album"
            || albumKey == "unknown"
            || genericAlbumTitles.contains(albumKey ?? "")

        return !hasMeaningfulArtist || missingAlbum
    }

    public static func rows(from rows: [TrackRow]) -> [TrackRow] {
        rows
            .filter(isUnlabeled)
            .sorted { lhs, rhs in
                let comparison = lhs.track.title.localizedStandardCompare(rhs.track.title)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.id < rhs.id
            }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
