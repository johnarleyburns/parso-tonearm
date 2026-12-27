import Foundation
import Testing

@testable import TonearmCore

/// Real report: Find said "The operation couldn't be completed. (NSURLErrorDomain error -1011.)"
/// for two libraries whose servers were up and answering. Both had answered 401; the provider
/// threw the status away.
///
/// Serialized because the stub's queued responses are process-wide.
@Suite(.serialized) struct RemoteSignInFailureTests {
    private let base = URL(string: "https://media.example.com")!

    private func source(_ kind: SourceKind, url: String? = nil, userID: String? = nil) -> Source {
        Source(id: 42, kind: kind, iaIdentifier: userID, originalURL: url, title: "Library",
               addedAt: Date(), lastResolvedAt: nil, followUpdates: false,
               licenseText: nil, memberCapHit: false)
    }

    // MARK: - The HTTP status survives

    @Test func testEverySearchProviderReportsTheRealHTTPStatus() async {
        let session = SignInStub.session()
        let providers: [any RemoteSearchProviding] = [
            JellyfinProvider(baseURL: base, userID: "u", accessToken: "t", session: session),
            EmbyProvider(baseURL: base, userID: "u", accessToken: "t", session: session),
            PlexProvider(baseURL: base, token: "t", session: session),
            SubsonicProvider(baseURL: base, username: "u", password: "p", session: session),
        ]
        for provider in providers {
            SignInStub.respond([(401, "")])
            do {
                _ = try await provider.search(query: "milkshake")
                Issue.record("\(provider) should have thrown")
            } catch {
                #expect(error as? RemoteHTTPError == RemoteHTTPError(statusCode: 401), "\(provider)")
            }
        }
    }

    @Test func testSearchFailureExplainsTheStatusInPlainWords() {
        func failure(_ error: any Error) -> RemoteSearchFailure {
            RemoteSearchFailure(source: source(.plex), error: error)
        }
        let rejected = failure(RemoteHTTPError(statusCode: 401))
        #expect(rejected.reason == .signInRejected)
        #expect(rejected.message.contains("401"))
        #expect(!rejected.message.contains("NSURLErrorDomain"))

        #expect(failure(RemoteHTTPError(statusCode: 403)).reason == .accessDenied)
        #expect(failure(RemoteHTTPError(statusCode: 502)).reason == .serverProblem)
        #expect(failure(RemoteHTTPError(statusCode: 502)).message.contains("502"))
        #expect(failure(URLError(.userAuthenticationRequired)).reason == .signInRejected)
        #expect(failure(SubsonicAPI.Error.remote(code: 40, message: "Wrong username or password")).reason
            == .signInRejected)
        #expect(failure(URLError(.timedOut)).reason == .timedOut)
        #expect(failure(URLError(.cannotConnectToHost)).reason == .unreachable)
        #expect(failure(URLError(.notConnectedToInternet)).reason == .offline)
    }

    // MARK: - One device identity per install

    /// Jellyfin keeps one session per device ID and user. Every install used to send
    /// "tonearm-ios", so a second phone signing in silently signed the first one out.
    @Test func testEachInstallHasItsOwnStableDeviceID() throws {
        let first = try #require(UserDefaults(suiteName: "install.a.\(UUID().uuidString)"))
        let second = try #require(UserDefaults(suiteName: "install.b.\(UUID().uuidString)"))
        let id = RemoteClientIdentity.installID(defaults: first)
        #expect(!id.isEmpty)
        #expect(RemoteClientIdentity.installID(defaults: first) == id, "the ID must survive a relaunch")
        #expect(RemoteClientIdentity.installID(defaults: second) != id, "two installs must not share a session")
    }

    @Test func testJellyfinAndEmbySendTheInstallDeviceID() {
        for header in [JellyfinAPI.authorizationHeader(), EmbyAPI.authorizationHeader()] {
            #expect(header.contains(#"DeviceId="\#(RemoteClientIdentity.current)""#))
            #expect(!header.contains(#"DeviceId="tonearm-ios"#))
        }
    }

    // MARK: - The public Jellyfin demo signs in again

    private let demoURL = "https://demo.jellyfin.org/stable"
    private let auth = #"{"AccessToken":"fresh","User":{"Id":"user-2","Name":"demo"}}"#
    private let hit = #"{"Items":[{"Id":"1","Name":"Song","Type":"Audio"}],"TotalRecordCount":1}"#

    @Test func testDemoSearchSignsInOnceMoreAfterARejectedSession() async throws {
        let store = CredentialStore(service: "demo.tests.\(UUID().uuidString)")
        let account = JellyfinServerPolicy.credentialAccount(sourceID: 42)
        defer { try? store.delete(account: account) }
        try store.save(Data("stale".utf8), account: account)
        let demo = source(.jellyfin, url: demoURL, userID: "user-1")
        let session = SignInStub.session()
        SignInStub.respond([(401, ""), (200, auth), (200, hit)])

        let stale = JellyfinProvider(baseURL: URL(string: demoURL)!, userID: "user-1",
                                     accessToken: "stale", session: session)
        let outcome = try await JellyfinDemoSession.search(
            source: demo, provider: stale, query: "song", limit: 5,
            session: session, credentialStore: store)

        #expect(outcome.hits.map(\.title) == ["Song"])
        #expect(outcome.signedInAgain, "the UI has to be able to say this happened")
        // The daily reset may hand out a new user ID; the saved session carries it, and the
        // source row is left alone.
        let saved = try JellyfinProvider.from(source: demo, credentialStore: store)
        #expect(saved.accessToken == "fresh")
        #expect(saved.userID == "user-2")
    }

    @Test func testAPrivateServerIsNeverSignedInToAutomatically() async {
        let session = SignInStub.session()
        SignInStub.respond([(401, ""), (200, auth), (200, hit)])
        let provider = JellyfinProvider(baseURL: base, userID: "u", accessToken: "t", session: session)
        do {
            _ = try await JellyfinDemoSession.search(
                source: source(.jellyfin, url: base.absoluteString, userID: "u"),
                provider: provider, query: "song", limit: 5, session: session,
                credentialStore: CredentialStore(service: "demo.tests.\(UUID().uuidString)"))
            Issue.record("expected the 401 to surface")
        } catch {
            #expect(error as? RemoteHTTPError == RemoteHTTPError(statusCode: 401))
        }
        #expect(SignInStub.requestCount == 1)
    }

    @Test func testAPlainSavedTokenStillLoads() throws {
        let store = CredentialStore(service: "demo.tests.\(UUID().uuidString)")
        let account = JellyfinServerPolicy.credentialAccount(sourceID: 42)
        defer { try? store.delete(account: account) }
        try store.save(Data("0123abcd".utf8), account: account)
        let provider = try JellyfinProvider.from(
            source: source(.jellyfin, url: "https://media.example.com", userID: "user-1"),
            credentialStore: store)
        #expect(provider.accessToken == "0123abcd")
        #expect(provider.userID == "user-1")
    }

    @Test func testAppSearchUsesTheDemoRenewalAndSaysSo() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let state = try String(contentsOf: root.appendingPathComponent("Sources/App/AppState.swift"), encoding: .utf8)
        let view = try String(contentsOf: root.appendingPathComponent(
            "Sources/Features/MyMusic/UnifiedSearchResultsView.swift"), encoding: .utf8)
        #expect(state.contains("JellyfinDemoSession.search("))
        #expect(view.contains("remoteSignedInAgain"))
    }
}

private final class SignInStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var queue: [(Int, String)] = []
    nonisolated(unsafe) private static var count = 0

    static var requestCount: Int { lock.withLock { count } }

    static func respond(_ responses: [(Int, String)]) {
        lock.withLock { queue = responses; count = 0 }
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SignInStub.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let (status, body) = Self.lock.withLock { () -> (Int, String) in
            Self.count += 1
            return Self.queue.isEmpty ? (500, "") : Self.queue.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
