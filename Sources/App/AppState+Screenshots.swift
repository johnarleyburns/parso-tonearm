import Foundation
import TonearmCore

#if DEBUG
@MainActor
extension AppState {
    /// Debug-only deterministic corpus for App Store screenshots. Never
    /// compiled into Release; called only with `-PlatterheadScreenshotSeed`.
    func prepareScreenshotsIfRequested() async {
        guard ScreenshotAutomation.seedLibraryRequested else { return }
        let marker = ScreenshotAutomation.seedMarkerURL
        try? FileManager.default.removeItem(at: marker)

        var builtIn = allTracks.filter { $0.asset?.kind == .builtIn }
        if builtIn.isEmpty {
            await seedBuiltInLibraryContentIfNeeded()
            await reload()
            builtIn = allTracks.filter { $0.asset?.kind == .builtIn }
        }
        guard !builtIn.isEmpty else {
            try? Data("seeded".utf8).write(to: marker)
            return
        }

        let ids = builtIn.compactMap(\.track.id)
        for index in 0..<14 {
            if let id = ids[index % ids.count] {
                try? await store.recordPlay(trackId: id)
            }
        }
        for row in builtIn.prefix(2) {
            await toggleFavorite(row)
        }
        if (try? await store.allPlaylists())?.isEmpty != false {
            _ = try? await store.createManualPlaylist(
                title: "Ambient Collection",
                trackIds: ids)
        }

        await reload()
        AudioPlayer.shared.play(tracks: builtIn, startAt: 0, source: .library)
        try? await Task.sleep(for: .seconds(1))
        AudioPlayer.shared.pausePlayback()
        try? Data("seeded".utf8).write(to: marker)
    }
}
#endif
