import Foundation

/// Chooses the artist name to show for one track without echoing a filename
/// that legacy imports copied into an artist field.
///
/// Album artist still wins when it is a real, intentional value — that keeps
/// compilations grouped under "Various Artists" — but a value that merely
/// repeats the track title (or says "Unknown Artist") is treated as missing.
/// When the track has its own real artist, that wins over the duplicate.
public enum TrackArtistDisplayPolicy {
    public static func artistName(for row: TrackRow) -> String? {
        let title = normalized(row.track.title)
        let albumArtist = row.album?.albumArtist?.nilIfBlank
            ?? row.album?.artist?.nilIfBlank
        if let albumArtist, isMeaningful(albumArtist, title: title) {
            return albumArtist
        }
        if let trackArtist = row.artist?.name.nilIfBlank,
           isMeaningful(trackArtist, title: title)
        {
            return trackArtist
        }
        return nil
    }

    static func normalized(_ raw: String) -> String {
        raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    private static func isMeaningful(_ value: String, title: String) -> Bool {
        let key = normalized(value)
        return !key.isEmpty && key != title && key != "unknown artist" && key != "unknown"
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
