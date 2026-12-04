import Foundation

/// §5.5 — the stable machine codes. These raw values are wire format: renaming one is a protocol
/// change, not a refactor.
public enum WatchProtocolErrorCode: String, Codable, Sendable, CaseIterable {
    case phoneUnavailable
    case requestTimedOut
    case protocolUpgradeRequired
    case pairedLibraryChanged
    case contentNotFound
    case sourceUnavailable
    case authenticationRequired
    case waitingForWiFi
    case unsupportedAudio
    case unsupportedArtwork
    case insufficientWatchStorage
    case transferFailed
    case checksumMismatch
    case installationFailed
    case audioRouteUnavailable
    case playbackItemFailed
    case storeRecovered
}

/// What the UI is allowed to do about a code. Encoded as its own type rather than a comment so a
/// new error cannot quietly acquire a background retry loop (I-10 forbids idle polling).
public enum WatchProtocolRetryPolicy: String, Codable, Sendable {
    /// The user may retry, but only once the connection is back.
    case userRetryAfterReconnect
    /// Exactly one user-initiated retry. Never a background spin.
    case singleUserRetry
    /// Nothing retries; the app itself has to be updated.
    case appUpgradeRequired
    /// Blocked on an explicit user confirmation.
    case userConfirmationRequired
    /// Refresh the surrounding result set; do not retry the same request.
    case refreshWithoutRetry
    /// The user or the remote source has to act first.
    case externalActionRequired
    /// Resumes on its own once the network policy allows it.
    case automaticWhenPolicyPermits
    /// Permanent for this content.
    case permanentForContent
    /// The user must free space first.
    case freeSpaceThenRetry
    /// The scheduler retries with backoff, bounded.
    case boundedSchedulerRetry
    /// No retry at all — informational only.
    case informationalOnly
}

extension WatchProtocolErrorCode {
    public var retryPolicy: WatchProtocolRetryPolicy {
        switch self {
        case .phoneUnavailable: .userRetryAfterReconnect
        case .requestTimedOut: .singleUserRetry
        case .protocolUpgradeRequired: .appUpgradeRequired
        case .pairedLibraryChanged: .userConfirmationRequired
        case .contentNotFound: .refreshWithoutRetry
        case .sourceUnavailable: .externalActionRequired
        case .authenticationRequired: .externalActionRequired
        case .waitingForWiFi: .automaticWhenPolicyPermits
        case .unsupportedAudio, .unsupportedArtwork: .permanentForContent
        case .insufficientWatchStorage: .freeSpaceThenRetry
        case .transferFailed: .boundedSchedulerRetry
        case .checksumMismatch: .boundedSchedulerRetry
        case .installationFailed: .boundedSchedulerRetry
        case .audioRouteUnavailable: .externalActionRequired
        case .playbackItemFailed: .singleUserRetry
        case .storeRecovered: .informationalOnly
        }
    }

    /// The safe display message §5.5 promises, derived from the code rather than transmitted with
    /// it. This is the whole of A-06's guarantee: because the wire carries only the enum, a
    /// diagnostic can never contain a title, a query, a URL, a token, or an absolute path — there
    /// is no field for one to travel in. The table is localized at read time.
    public var safeDisplayMessage: String {
        switch self {
        case .phoneUnavailable: String(localized: "iPhone isn't reachable right now.")
        case .requestTimedOut: String(localized: "iPhone didn't answer in time.")
        case .protocolUpgradeRequired: String(localized: "Update Platterhead on iPhone and Apple Watch.")
        case .pairedLibraryChanged: String(localized: "This iPhone's library is different from the one on your watch.")
        case .contentNotFound: String(localized: "That item is no longer in the library.")
        case .sourceUnavailable: String(localized: "iPhone can't reach that source.")
        case .authenticationRequired: String(localized: "Sign in to that source on iPhone.")
        case .waitingForWiFi: String(localized: "Waiting for Wi‑Fi.")
        case .unsupportedAudio: String(localized: "This audio can't play on Apple Watch.")
        case .unsupportedArtwork: String(localized: "This artwork can't display on Apple Watch.")
        case .insufficientWatchStorage: String(localized: "Not enough space on Apple Watch.")
        case .transferFailed: String(localized: "The transfer didn't finish. Retry when ready.")
        case .checksumMismatch: String(localized: "The downloaded file was damaged. Retry when ready.")
        case .installationFailed: String(localized: "The download couldn't be saved. Retry when ready.")
        case .audioRouteUnavailable: String(localized: "Choose an audio output for Apple Watch.")
        case .playbackItemFailed: String(localized: "This track wouldn't play.")
        case .storeRecovered: String(localized: "Your watch library was rebuilt. Reconciling with iPhone.")
        }
    }
}

/// The `.error` payload. Deliberately has no free-text field — see `safeDisplayMessage`.
public struct WatchProtocolFault: Codable, Equatable, Sendable, Error {
    public var code: WatchProtocolErrorCode
    /// Present only for `waitingForWiFi`/`transferFailed`-style scheduling hints. A number, never a
    /// message.
    public var retryAfterSeconds: Double?

    public init(code: WatchProtocolErrorCode, retryAfterSeconds: Double? = nil) {
        self.code = code
        self.retryAfterSeconds = retryAfterSeconds
    }

    public var retryPolicy: WatchProtocolRetryPolicy { code.retryPolicy }
    public var safeDisplayMessage: String { code.safeDisplayMessage }
}

/// Why an envelope could not become a usable message. Kept separate from `WatchProtocolFault`
/// because these are decode-time facts about the transport, not domain answers from the peer.
public enum WatchEnvelopeFailure: Error, Equatable, Sendable {
    case malformed
    case unsupportedVersion(peer: Int, local: Int)
    case unsupportedKind(String)

    /// The §5.5 code this failure surfaces as. An unknown *kind* inside a supported version is a
    /// peer that knows something we do not, which is still an upgrade problem for us.
    public var errorCode: WatchProtocolErrorCode {
        switch self {
        case .malformed: .transferFailed
        case .unsupportedVersion, .unsupportedKind: .protocolUpgradeRequired
        }
    }
}
