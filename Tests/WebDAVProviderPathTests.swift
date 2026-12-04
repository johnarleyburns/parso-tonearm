import Foundation
import Testing
@testable import TonearmCore

/// Real server log from the test box: WebDAV asked for
/// `/01 - Mono Tone.opus` instead of
/// `/Platterhead Signals/01 - Mono Tone.opus`, so every track inside a folder
/// returned 404 (and one got marked "100% cached" from the error body).
/// `RemoteNode.path` must stay rooted at the provider root.
@Suite(.serialized) struct WebDAVProviderPathTests {
    @Test func testNestedBrowseKeepsFolderInNodePathAndResolveURL() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WebDAVPathStub.self]
        let session = URLSession(configuration: config)
        let provider = WebDAVProvider(
            baseURL: URL(string: "https://example.com/")!,
            username: "alice",
            password: "secret",
            session: session)

        let nodes = try await provider.browse(path: "Platterhead Signals")
        let track = try #require(nodes.first { $0.kind == .audio })
        #expect(track.path == "Platterhead Signals/01 - Mono Tone.opus")

        let asset = try await provider.resolve(node: track)
        #expect(asset.url.absoluteString.contains("Platterhead%20Signals/01%20-%20Mono%20Tone.opus"))
    }
}

private final class WebDAVPathStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let xml = """
        <?xml version="1.0" encoding="utf-8" ?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/Platterhead%20Signals/01%20-%20Mono%20Tone.opus</D:href>
            <D:propstat>
              <D:prop>
                <D:getcontenttype>audio/ogg</D:getcontenttype>
                <D:getcontentlength>10601</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 207, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/xml"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(xml.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
