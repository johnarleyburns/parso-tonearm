import Foundation

/// A durable "Not interested" / "never recommend" blocklist entry. The
/// identity is (source kind, provider node ID) so it survives deleting and
/// re-adding the same provider track; the display fields are a best-effort
/// snapshot purely for the editable Settings list.
public struct RecommendationExclusion: Identifiable, Equatable, Sendable {
    public var sourceKind: SourceKind
    public var remoteNodeID: String
    public var reason: String
    public var excludedAt: Date
    public var displayTitle: String?
    public var displayArtist: String?
    public var displayAlbum: String?
    public var sourceTitle: String?
    public var artworkURL: String?

    public var id: String { "\(sourceKind.rawValue):\(remoteNodeID)" }

    public init(sourceKind: SourceKind,
                remoteNodeID: String,
                reason: String,
                excludedAt: Date,
                displayTitle: String? = nil,
                displayArtist: String? = nil,
                displayAlbum: String? = nil,
                sourceTitle: String? = nil,
                artworkURL: String? = nil) {
        self.sourceKind = sourceKind
        self.remoteNodeID = remoteNodeID
        self.reason = reason
        self.excludedAt = excludedAt
        self.displayTitle = displayTitle
        self.displayArtist = displayArtist
        self.displayAlbum = displayAlbum
        self.sourceTitle = sourceTitle
        self.artworkURL = artworkURL
    }

    public var primaryText: String {
        displayTitle?.trimmingCharacters(in: .whitespacesAndNewlines).nilUnlessEmpty
            ?? remoteNodeID
    }

    public var secondaryText: String {
        [displayArtist, displayAlbum, sourceTitle]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilUnlessEmpty }
            .joined(separator: " · ")
    }
}

private extension String {
    var nilUnlessEmpty: String? { isEmpty ? nil : self }
}
