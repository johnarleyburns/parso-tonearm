import Foundation

/// The public Jellyfin demo offered in onboarding resets every day, which drops every saved
/// sign-in. Its account is public (demo, no password), so a rejected search can sign in again.
/// This never applies to a server of the user's own.
public enum JellyfinDemoSession {
    static let host = "demo.jellyfin.org"
    private static let username = "demo"
    private static let password = ""

    /// A demo sign-in can come back with a new user ID after a reset. It is saved with the token
    /// so the `Source` row's identity is never rewritten.
    struct SavedSession: Codable, Equatable {
        var accessToken: String
        var userID: String
    }

    public struct Outcome: Sendable {
        public var hits: [RemoteSearchHit]
        /// True when this search had to sign in again; the search UI says so.
        public var signedInAgain: Bool

        public init(hits: [RemoteSearchHit], signedInAgain: Bool) {
            self.hits = hits
            self.signedInAgain = signedInAgain
        }
    }

    public static func covers(_ source: Source) -> Bool {
        source.kind == .jellyfin
            && source.originalURL.flatMap(URL.init(string:))?.host?.lowercased() == host
    }

    /// Searches `provider`, signing in to the demo once more if it rejected the saved session.
    /// Every other library and every other error passes straight through.
    public static func search(source: Source,
                              provider: any RemoteSearchProviding,
                              query: String,
                              limit: Int,
                              session: URLSession = .shared,
                              credentialStore: CredentialStore = CredentialStore()) async throws -> Outcome {
        do {
            return Outcome(hits: try await provider.search(query: query, limit: limit), signedInAgain: false)
        } catch let error as RemoteHTTPError where error.statusCode == 401 && covers(source) {
            let renewed = try await signIn(source: source, session: session, credentialStore: credentialStore)
            return Outcome(hits: try await renewed.search(query: query, limit: limit), signedInAgain: true)
        }
    }

    private static func signIn(source: Source,
                               session: URLSession,
                               credentialStore: CredentialStore) async throws -> JellyfinProvider {
        guard let sourceID = source.id, let rawURL = source.originalURL else {
            throw URLError(.userAuthenticationRequired)
        }
        let baseURL = try JellyfinAPI.normalizeBaseURL(rawURL)
        let request = try JellyfinAPI.request(
            baseURL: baseURL, endpoint: .authenticate(username: username, password: password))
        let (data, response) = try await session.data(for: request)
        try RemoteHTTPError.validate(response)
        let auth = try JellyfinAPI.decodeAuthentication(data)
        let saved = SavedSession(accessToken: auth.accessToken, userID: auth.userID)
        try credentialStore.save(
            try JSONEncoder().encode(saved),
            account: JellyfinServerPolicy.credentialAccount(sourceID: sourceID))
        return JellyfinProvider(baseURL: baseURL, userID: auth.userID,
                                accessToken: auth.accessToken, session: session)
    }
}
