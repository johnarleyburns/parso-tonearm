import Foundation

/// Tracks how much of the current track was actually heard, and decides when
/// that listening is real enough to count as a play.
///
/// Why this exists: the old player recorded a play the instant autoplay
/// started, and `ListeningStats` credited the track's full duration. A long
/// track that was auto-advanced and skipped after a few seconds therefore
/// counted as a play and could dominate the weekly top song purely because its
/// duration was huge. This session credits only elapsed playback time and only
/// hands back a play once a meaningful share has been heard.
public struct ListeningHistorySession: Equatable, Sendable {
    public let trackId: Int64
    public let duration: TimeInterval
    public let startedAt: Date

    public private(set) var lastPosition: TimeInterval
    public private(set) var creditedSeconds: TimeInterval
    public private(set) var didRecord: Bool

    public init(trackId: Int64, duration: TimeInterval, startedAt: Date) {
        self.trackId = trackId
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.startedAt = startedAt
        self.lastPosition = 0
        self.creditedSeconds = 0
        self.didRecord = false
    }

    /// Unknown-duration streams still get a small, finite window instead of
    /// never qualifying.
    public var effectiveDuration: TimeInterval {
        duration > 0 ? duration : 30
    }

    /// 50% of the track, capped at four minutes. A 3-minute song counts after
    /// 90 seconds; a four-hour DJ mix must be heard for four minutes.
    public var requiredSeconds: TimeInterval {
        min(effectiveDuration * 0.5, 240)
    }

    /// Returns the credited seconds exactly once, when the session first
    /// becomes eligible. Subsequent updates return nil.
    @discardableResult
    public mutating func update(position: TimeInterval, isPlaying: Bool) -> TimeInterval? {
        let position = clamped(position)
        if isPlaying {
            creditedSeconds += max(0, position - lastPosition)
            creditedSeconds = min(creditedSeconds, effectiveDuration)
        }
        lastPosition = position

        guard !didRecord, creditedSeconds >= requiredSeconds else { return nil }
        didRecord = true
        return creditedSeconds
    }

    /// A seek is not listening. Move the anchor without crediting the jump.
    public mutating func seek(to position: TimeInterval) {
        lastPosition = clamped(position)
    }

    /// Pausing is not listening either; keep the earned credit but move the
    /// anchor so the resume tick cannot credit the paused interval.
    public mutating func pause(at position: TimeInterval) {
        lastPosition = clamped(position)
    }

    private func clamped(_ position: TimeInterval) -> TimeInterval {
        guard position.isFinite else { return 0 }
        let upper = duration > 0 ? duration : max(0, position)
        return min(max(0, position), upper)
    }
}
