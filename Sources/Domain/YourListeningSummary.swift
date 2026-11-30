import Foundation

/// Snapshot of the last seven days used by Listen's generated "Your Listening"
/// blurb. Pure and host-testable so the fallback copy and Foundation Models
/// prompt can be reviewed without a simulator.
public struct YourListeningContext: Equatable, Sendable {
    public var playCount: Int
    public var listeningTime: TimeInterval
    public var activeDays: Int
    public var topArtists: [String]
    public var topTracks: [String]
    public var hasLibrary: Bool

    public init(
        playCount: Int,
        listeningTime: TimeInterval,
        activeDays: Int,
        topArtists: [String] = [],
        topTracks: [String] = [],
        hasLibrary: Bool = false
    ) {
        self.playCount = playCount
        self.listeningTime = listeningTime
        self.activeDays = activeDays
        self.topArtists = topArtists
        self.topTracks = topTracks
        self.hasLibrary = hasLibrary
    }

    public var hasHistory: Bool { playCount > 0 }
}

/// Deterministic prompt/fallback composition for "Your Listening". The
/// Foundation Models session lives in the app target; this type stays pure.
public enum YourListeningSummaryComposer {
    /// Keep the blurb inside two lines at the default Dynamic Type size.
    public static let maximumLength = 90

    public static func fallback(for context: YourListeningContext) -> String {
        guard context.hasHistory else {
            return String(
                localized: "Add your own music with Libraries above, or explore Creative Commons Top 40 below.",
                bundle: .module)
        }

        let time = ListeningStats.durationText(context.listeningTime)
        let artist = context.topArtists.first ?? String(localized: "your library", bundle: .module)
        if let track = context.topTracks.first {
            return sanitized(String(
                localized: "This week: \(context.playCount) plays, \(time), led by \(artist). Top song: \(track).",
                bundle: .module))
        }
        return sanitized(String(
            localized: "This week: \(context.playCount) plays, \(time). Top artist: \(artist).",
            bundle: .module))
    }

    public static func prompt(for context: YourListeningContext) -> String {
        var lines = [
            "Write a warm, concise listening summary for Platterhead, a music player.",
            "Return plain text only. No markdown, bullets, emoji, or surrounding quotation marks.",
            "Write at most two short sentences and \(maximumLength) characters.",
            "Mention at most one artist and one song, exactly as written.",
            "Never invent artists, songs, or listening time.",
        ]
        if context.hasHistory {
            lines.append("Listening window: the past seven days.")
            lines.append("Plays: \(context.playCount). Active days: \(context.activeDays).")
            lines.append("Listening time: \(ListeningStats.durationText(context.listeningTime)).")
            if !context.topArtists.isEmpty {
                lines.append("Top artists: \(context.topArtists.prefix(3).joined(separator: "; ")).")
            }
            if !context.topTracks.isEmpty {
                lines.append("Top songs: \(context.topTracks.prefix(3).joined(separator: "; ")).")
            }
            lines.append("Summarize what they listened to and encourage them to keep going.")
        } else {
            lines.append("Listening history: none in the past seven days.")
            lines.append(
                "Encourage them to add their own music with the Libraries button above, or explore the Creative Commons Top 40 below.")
        }
        lines.append("Return only the summary.")
        return lines.joined(separator: "\n")
    }

    /// Normalizes model output so it fits a two-line label: strip markdown and
    /// line breaks, collapse whitespace, and cap the length.
    public static func sanitized(_ text: String) -> String {
        let stripped = text
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        let collapsed = stripped
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let trimmed = collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maximumLength else { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: maximumLength - 1)
        return String(trimmed[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}
