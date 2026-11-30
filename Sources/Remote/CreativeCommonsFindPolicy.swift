import Foundation

/// Pure filtering shared by Find's Creative Commons scope. Jamendo's text
/// search and tag filters currently answer zero-row success envelopes for real
/// app keys, so the UI falls back to chart/new-release pages and applies this
/// matcher locally. When the catalogue search recovers, the same matcher still
/// describes what the user asked for.
public enum CreativeCommonsFindPolicy {
    /// The only values Jamendo's `/charts/track` endpoint accepts as `tag`.
    public static let chartTags: Set<String> = [
        "punk", "pop", "rock", "electronic", "hiphop", "jazz", "indie",
        "soundtrack", "classical", "dance", "chillout", "ambient", "folk",
        "metal", "latino", "funk", "rnb", "reggae", "country", "house",
        "emotional", "energetic", "romance", "sad", "world", "blues", "happy",
    ]

    /// The chart tag to request for a selected genre node. Subgenres inherit
    /// their root's chart tag, then get filtered precisely by `matches`.
    public static func chartTag(for node: JamendoGenreNode?) -> String? {
        guard let node else { return nil }
        let root = String(node.path.split(separator: "/").first ?? "")
        return chartTags.contains(root) ? root : nil
    }

    /// Every genre tag in the selected node's subtree.
    public static func genreTags(for node: JamendoGenreNode?) -> Set<String> {
        guard let node else { return [] }
        var tags: Set<String> = [node.tag]
        for child in node.children {
            tags.formUnion(genreTags(for: child))
        }
        return tags
    }

    public static func matches(_ track: JamendoTrack, query: String,
                               genre: JamendoGenreNode?,
                               artistGenres: Set<String> = []) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let needle = folded(trimmed)
            let haystack = folded(
                [track.name, track.artistName ?? "", track.albumName ?? ""]
                    .joined(separator: " "))
            if !haystack.contains(needle) { return false }
        }
        guard let genre else { return true }
        let wanted = genreTags(for: genre).map(folded)
        let actual = Set(
            (track.musicinfo?.tags?.genres ?? []).map(folded)
                + artistGenres.map(folded))
        return !actual.isDisjoint(with: wanted)
    }

    public static func matching(
        _ tracks: [JamendoTrack], query: String, genre: JamendoGenreNode?,
        artistGenres: [String: Set<String>] = [:], limit: Int = 40
    ) -> [JamendoTrack] {
        tracks.filter {
            matches(
                $0, query: query, genre: genre,
                artistGenres: $0.artistID.flatMap { artistGenres[$0] } ?? [])
        }
        .prefix(max(0, limit))
        .map { $0 }
    }

    private static func folded(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }
}
