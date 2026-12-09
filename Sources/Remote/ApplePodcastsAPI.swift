import Foundation

/// One show in Apple's public podcast catalog. This is directory metadata
/// only; the audio belongs to the publisher and is played from `feedUrl`'s
/// public episode enclosures (or the episode URL Apple returns).
public struct ApplePodcastShow: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var publisher: String?
    public var artworkURL: URL?
    public var feedURL: URL?
    public var genre: String?
    public var episodeCount: Int?
    public var appleURL: URL?
    public var isExplicit: Bool

    public init(id: String,
                title: String,
                publisher: String? = nil,
                artworkURL: URL? = nil,
                feedURL: URL? = nil,
                genre: String? = nil,
                episodeCount: Int? = nil,
                appleURL: URL? = nil,
                isExplicit: Bool = false) {
        self.id = id
        self.title = title
        self.publisher = publisher
        self.artworkURL = artworkURL
        self.feedURL = feedURL
        self.genre = genre
        self.episodeCount = episodeCount
        self.appleURL = appleURL
        self.isExplicit = isExplicit
    }
}

/// One public audio episode from a show's Apple catalog lookup.
public struct ApplePodcastEpisode: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var showID: String
    public var showTitle: String
    public var title: String
    public var publisher: String?
    public var artworkURL: URL?
    /// The publisher's public audio enclosure. Apple's catalog is a directory,
    /// so this URL points at the publisher/CDN, not at an Apple-hosted stream.
    public var audioURL: URL
    public var publishedAt: Date?
    public var durationSec: Double?
    public var notes: String?
    public var isExplicit: Bool

    public init(id: String,
                showID: String,
                showTitle: String,
                title: String,
                publisher: String? = nil,
                artworkURL: URL? = nil,
                audioURL: URL,
                publishedAt: Date? = nil,
                durationSec: Double? = nil,
                notes: String? = nil,
                isExplicit: Bool = false) {
        self.id = id
        self.showID = showID
        self.showTitle = showTitle
        self.title = title
        self.publisher = publisher
        self.artworkURL = artworkURL
        self.audioURL = audioURL
        self.publishedAt = publishedAt
        self.durationSec = durationSec
        self.notes = notes
        self.isExplicit = isExplicit
    }
}

public enum ApplePodcastsError: Error, LocalizedError, Equatable {
    case invalidURL
    case httpStatus(Int)
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return String(localized: "Couldn't build the Apple Podcasts request.", bundle: .module)
        case .httpStatus(let code):
            return String(format: String(localized: "Apple Podcasts returned HTTP %lld.", bundle: .module), code)
        case .decoding:
            return String(localized: "Couldn't read the Apple Podcasts response.", bundle: .module)
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .invalidURL, .decoding:
            return String(localized: "Try again. If it keeps happening, update Platterhead.", bundle: .module)
        case .httpStatus:
            return String(localized: "Check your connection and try again.", bundle: .module)
        }
    }
}

/// Client for Apple's public podcast directory.
///
/// Apple documents the iTunes Search API as the catalog access path for
/// third-party podcasting services:
/// https://podcasters.apple.com/support/5108-how-apple-podcasts-distributes-your-shows-to-listeners
///
/// This client deliberately does not call any undocumented Apple Podcasts web
/// endpoints and never reads the user's Apple Podcasts library.
public struct ApplePodcastsAPI: Sendable {
    public var session: URLSession
    public var country: String

    public init(session: URLSession = .shared,
                country: String = ApplePodcastsAPI.currentCountry) {
        self.session = session
        self.country = country
    }

    public static var currentCountry: String {
        let code = Locale.current.region?.identifier ?? "US"
        return code.isEmpty ? "US" : code
    }

    public func searchShows(term: String, limit: Int = 25) async throws -> [ApplePodcastShow] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let page = try await search(term: trimmed, entity: "podcast", limit: limit)
        return page.results.compactMap { result in
            // `entity=podcast` returns wrapperType "track" with kind
            // "podcast"; never treat a song/album result as a show.
            guard result.kind == "podcast" else { return nil }
            guard let id = result.collectionId.map(String.init),
                  let title = result.collectionName?.nilIfBlank ?? result.trackName?.nilIfBlank
            else { return nil }
            return ApplePodcastShow(
                id: id,
                title: title,
                publisher: result.artistName?.nilIfBlank,
                artworkURL: artworkURL(result),
                feedURL: result.feedUrl.flatMap(URL.init(string:)),
                genre: result.primaryGenreName?.nilIfBlank,
                episodeCount: result.trackCount,
                appleURL: (result.collectionViewUrl ?? result.trackViewUrl).flatMap(URL.init(string:)),
                isExplicit: result.isExplicit)
        }
    }

    public func episodes(showID: String, limit: Int = 200) async throws -> [ApplePodcastEpisode] {
        let trimmed = showID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let page = try await lookup(id: trimmed, entity: "podcastEpisode", limit: limit)
        let episodes = page.results.compactMap { result -> ApplePodcastEpisode? in
            guard result.wrapperType == "podcastEpisode" || result.kind == "podcast-episode" else {
                return nil
            }
            guard result.episodeContentType == nil || result.episodeContentType == "audio" else {
                return nil
            }
            if result.episodeContentType == nil,
               let ext = result.episodeFileExtension?.lowercased(),
               ["mp4", "m4v", "mov"].contains(ext) {
                return nil
            }
            // Apple's count is authoritative for "latest 200"; video/DRM-only
            // entries have no public audio URL and are deliberately skipped.
            guard let rawAudio = result.episodeUrl,
                  let audioURL = URL(string: rawAudio),
                  audioURL.scheme?.lowercased() == "https",
                  let title = result.trackName?.nilIfBlank
            else { return nil }
            let publishedAt = result.releaseDate.flatMap(Self.parseDate)
            let id = result.episodeGuid?.nilIfBlank
                ?? result.trackId.map(String.init)
                ?? audioURL.absoluteString
            return ApplePodcastEpisode(
                id: id,
                showID: showID,
                showTitle: result.collectionName?.nilIfBlank ?? title,
                title: title,
                publisher: result.artistName?.nilIfBlank,
                artworkURL: artworkURL(result),
                audioURL: audioURL,
                publishedAt: publishedAt,
                durationSec: result.trackTimeMillis.map { Double($0) / 1000 },
                notes: result.description?.htmlStripped.nilIfBlank,
                isExplicit: result.isExplicit)
        }
        return episodes.sorted {
            ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast)
        }
    }

    // MARK: - Transport

    private func search(term: String, entity: String, limit: Int) async throws -> ResultPage {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(max(1, min(limit, 200)))),
        ]
        guard let url = components.url else { throw ApplePodcastsError.invalidURL }
        return try await fetch(url)
    }

    private func lookup(id: String, entity: String, limit: Int) async throws -> ResultPage {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(max(1, min(limit, 200)))),
        ]
        guard let url = components.url else { throw ApplePodcastsError.invalidURL }
        return try await fetch(url)
    }

    private func fetch(_ url: URL) async throws -> ResultPage {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ApplePodcastsError.decoding("missing HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ApplePodcastsError.httpStatus(http.statusCode)
        }
        do {
            return try JSONDecoder().decode(ResultPage.self, from: data)
        } catch {
            throw ApplePodcastsError.decoding(error.localizedDescription)
        }
    }

    private func artworkURL(_ result: ResultPage.Result) -> URL? {
        (result.artworkUrl600 ?? result.artworkUrl160 ?? result.artworkUrl100 ?? result.artworkUrl60)
            .flatMap(URL.init(string:))
    }

    private static func parseDate(_ raw: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: raw) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: raw)
    }
}

private struct ResultPage: Decodable {
    var resultCount: Int
    var results: [Result]

    struct Result: Decodable {
        var wrapperType: String?
        var kind: String?
        var collectionId: Int64?
        var trackId: Int64?
        var collectionName: String?
        var trackName: String?
        var artistName: String?
        var feedUrl: String?
        var artworkUrl60: String?
        var artworkUrl100: String?
        var artworkUrl160: String?
        var artworkUrl600: String?
        var primaryGenreName: String?
        var trackCount: Int?
        var collectionViewUrl: String?
        var trackViewUrl: String?
        var episodeUrl: String?
        var episodeGuid: String?
        var episodeContentType: String?
        var episodeFileExtension: String?
        var trackTimeMillis: Int64?
        var releaseDate: String?
        var description: String?
        var shortDescription: String?
        var contentAdvisoryRating: String?
        var collectionExplicitness: String?
        var trackExplicitness: String?

        var isExplicit: Bool {
            [contentAdvisoryRating, collectionExplicitness, trackExplicitness]
                .compactMap { $0?.lowercased() }
                .contains("explicit")
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Apple's episode descriptions contain HTML. The list only needs a
    /// readable two-line snippet, not a web view.
    var htmlStripped: String {
        replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
