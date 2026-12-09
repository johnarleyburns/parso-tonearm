import Foundation

/// Minimal provider for persisted podcast episodes. Discovery and episode
/// lists come from `ApplePodcastsAPI`; this provider only resolves the public
/// publisher enclosure URL that the catalog returned, which is all the
/// existing remote-persistence/playback path needs.
public struct ApplePodcastsProvider: RemoteLibraryProvider {
    public let sourceKind: SourceKind = .podcast

    public init() {}

    public func browse(path: String) async throws -> [RemoteNode] {
        // Podcast shows are browsed through the Apple catalog view, not a
        // generic remote folder tree.
        []
    }

    public func resolve(node: RemoteNode) async throws -> ResolvedAsset {
        guard let url = URL(string: node.path), url.scheme != nil else {
            throw URLError(.badURL)
        }
        return ResolvedAsset(
            url: url,
            headers: [:],
            supportsByteRanges: true,
            sizeBytes: node.sizeBytes)
    }

    public func refresh() async throws {}
}
