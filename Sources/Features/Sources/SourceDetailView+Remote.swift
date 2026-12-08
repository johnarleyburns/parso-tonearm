import SwiftUI
import TonearmCore

/// Remote-browsing logic + derived state, split out of `SourceDetailView.swift`.
/// `load()`, `loadStats()`, `isRemoteLibrary`, `isBrowseableServer`,
/// `isArchiveSource`, `remoteProviderName`, `scopeTitle`, `audioNodesInScope`,
/// `icon(for:)`, `subtitle(for:)`, `selectRemoteNode`, `goBackRemote`,
/// `refreshRemote`, and `playVisibleRemote` are all called from
/// `SourceDetailView.swift`'s `body`/
/// `content`/`remoteBrowser`/`navRow`/`hero`/`badgeText`/`cta` (a different
/// file), or from `SourceDetailView+ManagementSection.swift`, so they are
/// `internal` (not `private`) here — the rest (`loadRemote`, `playRemote`,
/// `isCloudSource`, `durationString`) are used only within this file and stay
/// `private`.
extension SourceDetailView {
    /// Reconnects (especially a Google Drive Picker merge) update the persisted source while this
    /// view is already on screen. Always browse the newest row so a newly picked file appears
    /// immediately instead of only after backing out and re-entering the library.
    func latestSourceFromLibrary() -> Source {
        guard let id = source.id,
              let latest = appState.sources.first(where: { $0.id == id }) else { return source }
        return latest
    }

    func load() async {
        source = latestSourceFromLibrary()
        if isBrowseableServer {
            // A search hit opens the exact remote artist/album node it
            // matched. Ordinary Libraries-list entry uses the open policy:
            // music-server catalogs always start at their root; folder-style
            // sources may resume their last folder.
            if let initialRemotePath, !didUseInitialRemotePath {
                // A search hit explicitly targets this artist/album; that
                // deep link is intentional and still wins.
                didUseInitialRemotePath = true
                await loadRemote(path: initialRemotePath)
            } else {
                // Libraries-list entry always starts at the server's root for
                // music-server catalogs. See RemoteLibraryOpenPolicy: restoring
                // an old album path made newly scanned tracks look missing.
                await loadRemote(path: RemoteLibraryOpenPolicy.resumedPath(for: source))
            }
        } else {
            tracks = await appState.tracks(for: source)
            heroArtworkId = await appState.firstArtworkId(for: source)
        }
    }

    private func loadRemote(path: String) async {
        isLoadingRemote = true
        remoteError = nil
        defer { isLoadingRemote = false }
        do {
            remoteNodes = try await appState.browseRemote(source: source, path: path)
            remotePath = path
            if let id = source.id {
                try? await appState.store.setSourceLastBrowsedPath(id: id, path: path.isEmpty ? nil : path)
            }
        } catch {
            // A remembered folder that no longer resolves (deleted/moved/renamed in a way that
            // breaks it) must not leave the user stuck on a dead error with no way back — forget
            // it and retry once at the root. `path.isEmpty` on that retry skips this branch, so
            // it can't recurse; a genuine root-level failure (e.g. expired auth) still surfaces
            // remoteError exactly as before.
            if !path.isEmpty {
                if let id = source.id {
                    try? await appState.store.setSourceLastBrowsedPath(id: id, path: nil)
                }
                remoteBackStack = []
                await loadRemote(path: "")
                return
            }
            remoteNodes = []
            remoteError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func selectRemoteNode(_ node: RemoteNode) async {
        switch node.kind {
        case .directory, .collection:
            remoteBackStack.append(remotePath)
            await loadRemote(path: node.path)
        case .audio:
            let audioNodes = remoteNodes.filter { $0.kind == .audio }
            guard let start = audioNodes.firstIndex(where: { $0.id == node.id }) else { return }
            await playRemote(nodes: audioNodes, startAt: start, shuffled: false)
        case .item:
            break
        }
    }

    func goBackRemote() async {
        if let previous = remoteBackStack.popLast() {
            await loadRemote(path: previous)
            return
        }
        // A remembered `lastBrowsedPath` restores the user deep in the tree,
        // but there is no back stack to unwind. Without this fallback that
        // screen (for example Plex `album/6`, which may hold only 3 of the
        // library's 13 tracks) looked like the whole library and had no way
        // back to the root. Treat it as a direct jump and return to the root.
        guard !remotePath.isEmpty else { return }
        remoteBackStack = []
        await loadRemote(path: "")
    }

    /// Pull-to-refresh/refresh-button entry point. Remote providers are live
    /// queries, not an indexed cache, so this simply re-browses the current
    /// path and lets newly scanned Plex/Jellyfin/Emby tracks appear.
    func refreshRemote() async {
        guard isBrowseableServer else { return }
        await loadRemote(path: remotePath)
    }

    func playVisibleRemote(startAt: Int, shuffled: Bool) async {
        let audioNodes = remoteNodes.filter { $0.kind == .audio }
        if !audioNodes.isEmpty {
            await playRemote(nodes: audioNodes, startAt: startAt, shuffled: shuffled)
            return
        }
        do {
            try await appState.playRemoteScope(source: source, path: remotePath,
                                               startAt: startAt, shuffled: shuffled)
        } catch {
            remoteError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func playRemote(nodes: [RemoteNode], startAt: Int, shuffled: Bool) async {
        do {
            var rows = try await appState.remoteTrackRows(source: source, nodes: nodes)
            if shuffled {
                AudioPlayer.shared.shuffle = true
                rows.shuffle()
            }
            let startIndex = min(startAt, max(rows.count - 1, 0))
            // Real report: playing straight from browsing (never "Add to Library" first) left
            // the starting track's play history and favorite silently unrecorded — it carries a
            // transient, negative id (RemoteTrackRowFactory) until persisted. Matches
            // DiscoveryRuntimeController's own onPlay, which persists the track it's about to
            // start for the same reason.
            //
            // prefetchBytes: false — a second real report: this await used to also pin the full
            // file to disk before player.play ever ran, so a direct browse-and-play tap on a
            // cloud-drive track went dead for the entire download (and, until the content-type
            // fix, then failed outright once "complete" with no format hint). Persisting the DB
            // rows is all playback needs; the download continues in the background.
            if rows.indices.contains(startIndex), rows[startIndex].id < 0,
               let persisted = await appState.persistRemoteTrack(rows[startIndex], prefetchBytes: false) {
                rows[startIndex] = persisted
            }
            AudioPlayer.shared.play(tracks: rows, startAt: startIndex, source: .source(source))
        } catch {
            remoteError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func icon(for node: RemoteNode) -> String {
        switch node.kind {
        case .directory: return "person.crop.circle"
        case .collection: return "rectangle.stack"
        case .audio: return "music.note"
        case .item: return "square.stack"
        }
    }

    func subtitle(for node: RemoteNode) -> String? {
        switch node.kind {
        case .directory:
            return source.kind == .webDAV || source.kind == .smb || isCloudSource ? String(localized: "Folder") : String(localized: "Artist")
        case .collection:
            // Plex's section-level "All tracks" node is a collection, but it
            // is not an album; label it honestly in the row.
            return node.id.hasSuffix(":allTracks")
                ? String(localized: "Songs")
                : String(localized: "Album")
        case .audio:
            var parts: [String] = []
            if let artist = node.metadata?.artist ?? node.metadata?.albumArtist, !artist.isEmpty {
                parts.append(artist)
            }
            if let album = node.metadata?.album, !album.isEmpty {
                parts.append(album)
            }
            if let duration = node.metadata?.durationSec ?? node.durationSec {
                parts.append(durationString(duration))
            }
            return parts.isEmpty ? String(localized: "Song") : parts.joined(separator: " · ")
        case .item:
            return nil
        }
    }

    private func durationString(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func loadStats() async {
        isLoadingStats = true
        statsError = nil
        defer { isLoadingStats = false }
        if let result = await appState.remoteStats(for: source) {
            stats = result
        } else {
            statsError = String(localized: "Stats unavailable")
        }
    }

    var isRemoteLibrary: Bool {
        RemoteLibraryAccessPolicy.isRemoteLibrary(source.kind)
    }

    var audioNodesInScope: [RemoteNode] {
        let visible = remoteNodes.filter { $0.kind == .audio }
        if !visible.isEmpty { return visible }
        return tracks.compactMap { row in
            guard let remoteURL = row.asset?.remoteURL else { return nil }
            return RemoteNode(id: "track-\(row.id)", title: row.track.title, path: remoteURL,
                              kind: .audio, sizeBytes: row.asset?.sizeBytes,
                              durationSec: row.track.durationSec)
        }
    }

    var scopeTitle: String {
        guard !remotePath.isEmpty else { return source.title }
        if source.kind == .plex, remotePath.hasSuffix("/tracks") {
            return String(localized: "All tracks")
        }
        return remotePath.split(separator: "/").last.map(String.init) ?? source.title
    }

    var isBrowseableServer: Bool {
        isRemoteLibrary && !isArchiveSource
    }

    var isArchiveSource: Bool {
        switch source.kind {
        case .iaItem, .iaList, .iaCollection, .iaFavorites:
            return true
        default:
            return false
        }
    }

    private var isCloudSource: Bool {
        CloudDriveAPI.Provider(sourceKind: source.kind) != nil
    }

    var remoteProviderName: String {
        RemoteConnectorCatalog.connector(for: source.kind)?.title ?? "Remote"
    }
}
