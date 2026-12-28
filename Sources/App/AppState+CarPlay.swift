import TonearmCore

/// What CarPlay's voice search needs from the connected libraries. It leaves Find's own query,
/// results and spinner on the phone alone.
extension AppState {
    /// Songs that aren't in My Music yet, albums and album folders, plus which libraries answered.
    func remoteSongHits(
        matching query: String
    ) async -> (songs: [UnifiedSearchResult], albums: [UnifiedSearchResult], report: RemoteSearchReport) {
        let found = await searchRemoteLibraries(query: query)
        return (found.results.filter { $0.kind == .song && !$0.isInLibrary },
                found.results.filter { $0.kind == .album || $0.kind == .folder },
                found.report)
    }

    /// The songs of a connected-library album. A folder that only holds folders opens the first
    /// one with music, the same as playing that folder on the phone.
    func remoteAlbumRows(_ result: UnifiedSearchResult) async -> [TrackRow] {
        guard let source = result.remoteSource, let hit = result.remoteHit,
              let provider = try? remoteProvider(for: source) else { return [] }
        let nodes = await RemoteScopePlayback.firstAudioNodes(in: provider, path: hit.node.path)
        return (try? await remoteTrackRows(source: source, nodes: nodes)) ?? []
    }

    /// Plays a connected-library song the same way Find's Play button does.
    func playRemoteSong(_ result: UnifiedSearchResult) async -> Bool {
        guard let source = result.remoteSource, let hit = result.remoteHit else { return false }
        return await RemoteFindActions.play(RemoteFindItem(source: source, node: hit.node), appState: self)
    }
}
