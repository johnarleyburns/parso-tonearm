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
    /// Play count for `topArtists.first`. Kept separate so the model does not
    /// have to infer the leading artist from a loose list.
    public var topArtistPlayCount: Int
    /// Play count for `topTracks.first`.
    public var topTrackPlayCount: Int
    /// Current all-time listening streak, included as a deterministic fact so
    /// the model never has to do arithmetic.
    public var currentStreakDays: Int
    /// Human-readable name of the language the summary should use.
    public var languageName: String

    public init(
        playCount: Int,
        listeningTime: TimeInterval,
        activeDays: Int,
        topArtists: [String] = [],
        topTracks: [String] = [],
        hasLibrary: Bool = false,
        topArtistPlayCount: Int = 0,
        topTrackPlayCount: Int = 0,
        currentStreakDays: Int = 0,
        languageName: String = "English"
    ) {
        self.playCount = playCount
        self.listeningTime = listeningTime
        self.activeDays = activeDays
        self.topArtists = topArtists
        self.topTracks = topTracks
        self.hasLibrary = hasLibrary
        self.topArtistPlayCount = topArtistPlayCount
        self.topTrackPlayCount = topTrackPlayCount
        self.currentStreakDays = currentStreakDays
        self.languageName = languageName
    }

    public var hasHistory: Bool { playCount > 0 }
}

/// The single angle the composer asks the model to write about. The angle is
/// chosen in Swift, not in the prompt: Apple's on-device model is small and
/// follows a direct directive better than an if/else block in prose.
public enum YourListeningAngle: String, Equatable, Sendable {
    case noLibrary
    case noHistory
    case repeatTrack
    case artistFocus
    case steadyWeek
    case lightWeek
    case balancedWeek

    /// One short instruction appended to the prompt. Deliberately terse:
    /// every token here shares the model's context window with instructions,
    /// the generable schema, and the response.
    public var directive: String {
        switch self {
        case .noLibrary:
            return "The listener has no library yet. Encourage adding music."
        case .noHistory:
            return "The listener has a library but no plays this week. Encourage one easy listen."
        case .repeatTrack:
            return "One track dominated the week. Explain what that focus says about the listener."
        case .artistFocus:
            return "One artist dominated the week. Explain what drew the listener back."
        case .steadyWeek:
            return "Listening was consistent across the week. Highlight the steady rhythm."
        case .lightWeek:
            return "It was a lighter week. Be encouraging, never guilt-inducing."
        case .balancedWeek:
            return "The week was balanced. Point to the mix of artists or songs."
        }
    }
}

/// Token arithmetic kept in the host-testable domain so the app and tests use
/// one budget. The on-device window is 4096 tokens on many devices and 8192 on
/// newer iOS 27 hardware; never hardcode either value in the generator.
public enum YourListeningPromptBudget {
    /// Room for the two-sentence response. The framework uses this as a
    /// safety cap, not as a way to force brevity.
    public static let responseTokens = 96
    /// Room for the `@Generable` schema. The schema is sent in addition to the
    /// instructions and prompt, and is easy to forget when counting tokens.
    public static let schemaTokens = 140

    public static func fits(
        promptTokens: Int,
        instructionTokens: Int,
        contextSize: Int
    ) -> Bool {
        let total = promptTokens + instructionTokens + responseTokens + schemaTokens
        return contextSize > 0 && total <= contextSize
    }
}

/// Deterministic prompt/fallback composition for "Your Listening". The
/// Foundation Models session lives in the app target; this type stays pure.
public enum YourListeningSummaryComposer {
    /// Maximum length for the deterministic fallback. The full dialog can
    /// still show more than this; the visible label truncates only at four
    /// lines, never the source text.
    public static let maximumLength = 240

    /// Hard cap for the composed model result. The deterministic lead plus two
    /// short model sentences should fit comfortably; a longer response is a
    /// sign the small model went off-task, so fall back.
    public static let maximumGeneratedLength = 360

    /// Static instructions. Kept under three paragraphs, with one goal, direct
    /// verbs, and no conditional logic. The per-request angle is in the prompt.
    public static let instructions = """
        You are a concise music critic writing a weekly note for one listener.
        Use only the facts in the prompt. Never invent artists, songs, numbers, or times.
        Do not name artists or songs; the app adds those.
        Write one observation that interprets the week and one practical suggestion.
        The observation must be one sentence of at most 18 words.
        The suggestion must be one sentence of at most 14 words.
        Do not use markdown, bullets, emoji, or quotation marks.
        """

    public static func angle(for context: YourListeningContext) -> YourListeningAngle {
        guard context.hasLibrary else { return .noLibrary }
        guard context.hasHistory else { return .noHistory }

        let trackPlays = max(0, context.topTrackPlayCount)
        let artistPlays = max(0, context.topArtistPlayCount)
        if trackPlays >= 3, trackPlays * 2 >= context.playCount {
            return .repeatTrack
        }
        if artistPlays >= 3, artistPlays * 2 >= context.playCount {
            return .artistFocus
        }
        if context.activeDays >= 5 {
            return .steadyWeek
        }
        if context.activeDays <= 2 {
            return .lightWeek
        }
        return .balancedWeek
    }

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

    /// A compact, token-frugal fact sheet. Only the leading artist and track
    /// are sent: the composer already chose the angle, so a top-three list
    /// would spend context on choices the model does not need to make.
    public static func facts(for context: YourListeningContext) -> String {
        var parts = [
            "plays \(context.playCount)",
            "time \(ListeningStats.durationText(context.listeningTime))",
            "active days \(context.activeDays) of 7",
        ]
        if context.currentStreakDays > 0 {
            parts.append("current streak \(context.currentStreakDays) days")
        }
        if let artist = context.topArtists.first {
            if context.topArtistPlayCount > 0 {
                parts.append("top artist \(artist) (\(context.topArtistPlayCount) plays)")
            } else {
                parts.append("top artist \(artist)")
            }
        }
        if let track = context.topTracks.first {
            if context.topTrackPlayCount > 0 {
                parts.append("top track \(track) (\(context.topTrackPlayCount) plays)")
            } else {
                parts.append("top track \(track)")
            }
        }
        return parts.joined(separator: "; ") + "."
    }

    public static func prompt(for context: YourListeningContext) -> String {
        guard context.hasHistory else {
            return """
                The listener has no listening history in the past seven days.
                Write one observation and one suggestion encouraging them to add music or explore Creative Commons.
                Write in \(context.languageName).
                """
        }

        return """
            Write in \(context.languageName).
            Facts: \(facts(for: context))
            Angle: \(angle(for: context).directive)
            Return one observation and one suggestion only.
            """
    }

    /// Composes the deterministic facts sentence with the model's two short
    /// sentences. The lead is always generated locally, so the summary still
    /// names the top artist and track even when the small model drifts.
    public static func compose(
        lead: String,
        observation: String,
        suggestion: String,
        fallback: String,
        languageName: String = "English"
    ) -> String {
        let observation = sanitized(observation)
        let suggestion = sanitized(suggestion)
        let needsActionVerb = languageName.localizedCaseInsensitiveContains("English")
        guard isUseful(observation, minimumWords: 4, maximumWords: 18),
              isUseful(suggestion, minimumWords: 3, maximumWords: 14),
              !needsActionVerb || isActionable(suggestion)
        else {
            return fallback
        }

        let combined = sanitized("\(lead) \(observation) \(suggestion)")
        return combined.count <= maximumGeneratedLength ? combined : fallback
    }

    private static func isUseful(
        _ text: String,
        minimumWords: Int,
        maximumWords: Int
    ) -> Bool {
        guard !text.isEmpty else { return false }
        guard !text.localizedCaseInsensitiveContains("Platterhead") else { return false }
        guard text.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.count >= minimumWords && words.count <= maximumWords
    }

    /// A suggestion that does not ask the listener to do anything is not worth
    /// showing. Keep this heuristic small; it exists because the on-device
    /// model sometimes answers with a pleasant but empty sentence.
    private static func isActionable(_ suggestion: String) -> Bool {
        let verbs = [
            "try", "play", "queue", "explore", "listen", "add", "start",
            "revisit", "save", "follow", "hear", "open", "continue", "keep",
        ]
        let lowercased = suggestion.lowercased()
        return verbs.contains { lowercased.contains($0) }
    }

    /// Normalizes model output: strip markdown and line breaks and collapse
    /// whitespace. Never truncates — the four-line Listen label handles display
    /// height, while the full-text dialog must show every generated word.
    public static func sanitized(_ text: String) -> String {
        let stripped = text
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        return stripped
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“” "))
    }
}
