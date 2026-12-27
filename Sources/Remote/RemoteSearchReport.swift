import Foundation

/// What happened in each remote library during one search. The results list only needs to know
/// whether to show a one-line notice; the status sheet lists every library.
public struct RemoteSearchReport: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// `signedInAgain` is true when the search had to renew the public demo's sign-in.
        case searched(results: Int, signedInAgain: Bool)
        case failed(RemoteSearchFailure)
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public var source: Source
        public var status: Status

        public var id: String { "\(source.id ?? -1):\(source.kind.rawValue):\(source.title)" }

        public init(source: Source, status: Status) {
            self.source = source
            self.status = status
        }

        public var failure: RemoteSearchFailure? {
            if case .failed(let failure) = status { return failure }
            return nil
        }
    }

    /// Failed libraries first, then by title.
    public var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries.sorted { lhs, rhs in
            if (lhs.failure == nil) != (rhs.failure == nil) { return lhs.failure != nil }
            return lhs.source.title.localizedCaseInsensitiveCompare(rhs.source.title) == .orderedAscending
        }
    }

    public var failureCount: Int { entries.filter { $0.failure != nil }.count }

    public var needsNotice: Bool {
        entries.contains { entry in
            switch entry.status {
            case .failed: return true
            case .searched(_, let signedInAgain): return signedInAgain
            }
        }
    }
}

/// The one action the status sheet offers for a library that could not be searched.
public enum RemoteSearchFix: Equatable, Sendable {
    /// Plex saves a token rather than a sign-in, and a 403 needs access granted again.
    case reconnect
    case signInAgain
    case retry

    public init(for source: Source, reason: RemoteSearchFailure.Reason) {
        switch reason {
        case .signInRejected where JellyfinDemoSession.covers(source):
            self = .retry
        case .signInRejected:
            self = source.kind == .plex ? .reconnect : .signInAgain
        case .accessDenied:
            self = .reconnect
        case .unreachable, .timedOut, .offline, .serverProblem, .other:
            self = .retry
        }
    }
}
