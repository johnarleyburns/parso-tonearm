import Foundation

/// A remote library answered, but refused the request. Providers used to throw
/// `URLError(.badServerResponse)` here, which reads "NSURLErrorDomain error -1011" and hides
/// the one fact that says what to do next: the status code.
public struct RemoteHTTPError: LocalizedError, Equatable, Sendable {
    public var statusCode: Int

    public init(statusCode: Int) {
        self.statusCode = statusCode
    }

    public static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw RemoteHTTPError(statusCode: http.statusCode)
        }
    }

    public var errorDescription: String? {
        switch statusCode {
        case 401:
            return String(localized: "Sign-in rejected (401)", bundle: .module)
        case 403:
            return String(localized: "Access denied (403)", bundle: .module)
        case 404:
            return String(localized: "Not found on the server (404)", bundle: .module)
        case 429:
            return String(localized: "Too many requests, try again shortly (429)", bundle: .module)
        case 500...:
            return String(localized: "The server had a problem (\(statusCode))", bundle: .module)
        default:
            return String(localized: "The server refused the request (\(statusCode))", bundle: .module)
        }
    }
}
