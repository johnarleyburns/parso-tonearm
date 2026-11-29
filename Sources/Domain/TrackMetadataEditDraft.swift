import Foundation

/// Initial values for the My Music "Edit Track Info" sheet. Deliberately
/// starts from the track's own artist, not the album's: saving an unrelated
/// title edit used to copy an album-level (often filename-derived) artist onto
/// the track.
public struct TrackMetadataEditDraft: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String

    public init(row: TrackRow) {
        title = row.track.title
        artist = row.artist?.name ?? ""
        album = row.album?.title ?? ""
    }
}
