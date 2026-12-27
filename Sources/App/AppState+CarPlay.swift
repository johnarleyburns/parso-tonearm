import TonearmCore

/// What CarPlay's voice search needs from the connected libraries. It leaves Find's own query,
/// results and spinner on the phone alone.
extension AppState {
    /// Songs that aren't in My Music yet, plus which libraries answered.
    func remoteSongHits(matching query: String) async -> (songs: [UnifiedSearchResult], report: RemoteSearchReport) {
        let found = await searchRemoteLibraries(query: query)
        return (found.results.filter { $0.kind == .song && !$0.isInLibrary }, found.report)
    }

    /// Plays a connected-library song the same way Find's Play button does.
    func playRemoteSong(_ result: UnifiedSearchResult) async -> Bool {
        guard let source = result.remoteSource, let hit = result.remoteHit else { return false }
        return await RemoteFindActions.play(RemoteFindItem(source: source, node: hit.node), appState: self)
    }
}
