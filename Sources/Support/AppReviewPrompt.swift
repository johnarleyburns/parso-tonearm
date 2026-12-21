import Foundation
import TonearmWatchProtocol
#if os(iOS)
import StoreKit
import UIKit
#endif

/// Requests the system App Store review prompt. Abstracted so the review
/// cadence can be tested without presenting StoreKit UI.
@MainActor
public protocol AppReviewRequesting {
    /// Returns `true` only when a foreground window scene was available and
    /// StoreKit was asked to show its prompt.
    func requestReview() -> Bool
}

#if os(iOS)
@MainActor
public struct LiveAppReviewRequester: AppReviewRequesting {
    public init() {}

    public func requestReview() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: {
            $0.activationState == .foregroundActive && !$0.windows.isEmpty
        }) ?? scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return false
        }
        AppStore.requestReview(in: scene)
        return true
    }
}
#else
@MainActor
public struct LiveAppReviewRequester: AppReviewRequesting {
    public init() {}

    public func requestReview() -> Bool { false }
}
#endif

/// Local-only App Store review prompt cadence. There is no analytics and no
/// account: `UserDefaults` remembers only how many tracks finished naturally,
/// how many seconds were credited, and whether the system prompt was requested.
/// The prompt is offered once, after a positive playback moment (three
/// completed tracks and at least five minutes of credited listening).
@MainActor
public final class AppReviewPrompt {
    public static let shared = AppReviewPrompt()
    public static let minimumFinishedTracks = 3
    public static let minimumCreditedSeconds = 300

    private enum Keys {
        static let finishedTracks = "appReviewPrompt.finishedTracks"
        static let creditedSeconds = "appReviewPrompt.creditedSeconds"
        static let requested = "appReviewPrompt.requested"
    }

    private let defaults: any DefaultsStoring
    private let requester: any AppReviewRequesting

    public init(defaults: any DefaultsStoring = UserDefaults.standard,
                requester: any AppReviewRequesting = LiveAppReviewRequester()) {
        self.defaults = defaults
        self.requester = requester
    }

    public var finishedTracks: Int {
        defaults.integer(forKey: Keys.finishedTracks)
    }

    public var creditedSeconds: Int {
        defaults.integer(forKey: Keys.creditedSeconds)
    }

    public var hasRequestedReview: Bool {
        defaults.bool(forKey: Keys.requested)
    }

    /// Records one naturally completed track. Returns `true` only when this
    /// call crossed the threshold and StoreKit accepted the review request.
    @discardableResult
    public func recordFinishedTrack(creditedSeconds seconds: Double) -> Bool {
        guard !hasRequestedReview else { return false }
        let credited = seconds.isFinite ? min(max(0, seconds), 86_400) : 0
        let totalFinished = finishedTracks + 1
        let totalSeconds = creditedSeconds + Int(credited.rounded())
        defaults.set(totalFinished, forKey: Keys.finishedTracks)
        defaults.set(totalSeconds, forKey: Keys.creditedSeconds)
        guard totalFinished >= Self.minimumFinishedTracks,
              totalSeconds >= Self.minimumCreditedSeconds else {
            return false
        }
        guard requester.requestReview() else { return false }
        defaults.set(true, forKey: Keys.requested)
        return true
    }
}
