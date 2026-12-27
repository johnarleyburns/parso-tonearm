import Foundation

/// Decides when a spoken search is finished. On-device recognition keeps sending partial results and
/// never marks one as final by itself, so the end of the phrase is a pause: no new words for a moment.
public struct VoiceEndpointing: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case keepListening
        case finish(String)
        case nothingHeard
    }

    static let pause: TimeInterval = 1.2
    static let silenceLimit: TimeInterval = 8
    static let hardLimit: TimeInterval = 15

    private let startedAt: TimeInterval
    private var phrase: String?
    private var changedAt: TimeInterval

    public init(startedAt: TimeInterval) {
        self.startedAt = startedAt
        changedAt = startedAt
    }

    public mutating func heard(_ text: String, at now: TimeInterval) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Recognition repeats itself while the room is quiet; only new words reset the pause.
        guard !text.isEmpty, text != phrase else { return }
        phrase = text
        changedAt = now
    }

    /// `ended` is true when recognition stopped by itself, with or without a phrase.
    public func decision(at now: TimeInterval, ended: Bool = false) -> Decision {
        guard let phrase else {
            return ended || now - startedAt >= Self.silenceLimit ? .nothingHeard : .keepListening
        }
        let done = ended || now - changedAt >= Self.pause || now - startedAt >= Self.hardLimit
        return done ? .finish(phrase) : .keepListening
    }
}
