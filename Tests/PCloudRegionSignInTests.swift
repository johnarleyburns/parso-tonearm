import Foundation
import Testing

@testable import TonearmCore

/// pCloud keeps each account in the US or in Europe, and the sign-in redirect names the server that
/// holds it. A code issued by one is refused by the other, so a European account could never connect (#589).
@Suite(.serialized) struct PCloudRegionSignInTests {
    private static let us = "api.pcloud.com"
    private static let europe = "eapi.pcloud.com"

    @Test func testEuropeanAccountSignsInAndBrowsesOnTheEuropeanServer() async throws {
        let token = try await signIn("&locationid=2&hostname=eapi.pcloud.com", accountLivesOn: Self.europe)

        #expect(token.accessToken == "access")
        #expect(PCloudTokenServer.askedHosts == [Self.europe])
        #expect(token.tokenEndpoint.absoluteString == "https://eapi.pcloud.com/oauth2_token")
        #expect(token.apiEnvironment.baseURL.absoluteString == "https://eapi.pcloud.com")

        // The server has to survive being saved, or the library breaks at the next launch.
        let saved = try JSONDecoder().decode(OAuthToken.self, from: JSONEncoder().encode(token))
        let access = try await OAuthCloudDriveAccessProvider(token: saved).access()
        let listing = try CloudDriveAPI.request(
            provider: .pCloud, endpoint: .list(containerID: "0"),
            accessToken: access.accessToken, environment: access.environment)
        #expect(listing.url?.host == Self.europe)
    }

    @Test func testLocationAloneIsEnoughToFindTheEuropeanServer() async throws {
        let token = try await signIn("&locationid=2", accountLivesOn: Self.europe)
        #expect(token.apiEnvironment.baseURL.host == Self.europe)
    }

    @Test(arguments: ["", "&locationid=1&hostname=api.pcloud.com"])
    func testUSAccountStaysOnTheUSServer(region: String) async throws {
        let token = try await signIn(region, accountLivesOn: Self.us)
        #expect(PCloudTokenServer.askedHosts == [Self.us])
        #expect(token.apiEnvironment.baseURL.host == Self.us)
    }

    /// The exchange carries the app's client secret, so a redirect can't send it anywhere but pCloud.
    @Test(arguments: ["evil.example", "eapi.pcloud.com.evil.example", "evil.example/eapi.pcloud.com", "x@evil.example"])
    func testAnUnknownServerIsNeverContacted(host: String) async throws {
        let escaped = try #require(host.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        let token = try await signIn("&hostname=\(escaped)", accountLivesOn: Self.us)
        #expect(PCloudTokenServer.askedHosts == [Self.us])
        #expect(token.apiEnvironment.baseURL.host == Self.us)
    }

    @Test func testOtherProvidersIgnoreAServerInTheRedirect() throws {
        let session = try OAuthAuthorizationSession(config: .cloudDrive(
            provider: .box, clientID: "client", clientSecret: "secret",
            redirectURI: URL(string: "tonearm://oauth/box")!), state: "s")
        let callback = URL(string: "tonearm://oauth/box?code=c&state=s&locationid=2&hostname=eapi.pcloud.com")!
        #expect(session.exchangeConfig(from: callback) == session.config)
    }

    private func signIn(_ region: String, accountLivesOn host: String) async throws -> OAuthToken {
        PCloudTokenServer.reset(accountHost: host)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PCloudTokenServer.self]
        let session = try OAuthAuthorizationSession(config: .cloudDrive(
            provider: .pCloud, clientID: "client", clientSecret: "secret",
            redirectURI: URL(string: "tonearm://oauth/pCloud")!), state: "s")
        let callback = try #require(URL(string: "tonearm://oauth/pCloud?code=c&state=s\(region)"))
        return try await OAuthTokenClient(session: URLSession(configuration: configuration))
            .exchange(session: session, callbackURL: callback)
    }
}

/// Answers like pCloud: a code from the other region is refused with HTTP 200 and no token.
private final class PCloudTokenServer: URLProtocol {
    // Written before each request and read after it; the suite is serialized.
    nonisolated(unsafe) static var accountHost = ""
    nonisolated(unsafe) static var askedHosts: [String] = []

    static func reset(accountHost: String) {
        self.accountHost = accountHost
        askedHosts = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        Self.askedHosts.append(host)
        let body = host == Self.accountHost
            ? #"{"result":0,"access_token":"access","token_type":"bearer","uid":7}"#
            : #"{"result":2012,"error":"Invalid 'code' provided."}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
