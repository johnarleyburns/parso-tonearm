import Foundation

#if DEBUG
/// Debug-only launch hooks used by `scripts/generate-app-store-screenshots.sh`.
/// Compiled out of Release/App Store builds.
enum ScreenshotAutomation {
    static var seedLibraryRequested: Bool {
        value(for: "-PlatterheadScreenshotSeed") != nil
    }

    static var searchQuery: String? {
        value(for: "-PlatterheadScreenshotSearch")
    }

    /// App UI language for the screenshot run (`en`, `de`, `es`, `fr`, `ja`,
    /// `pt-BR`, `zh-Hans`). Used to seed language-appropriate music.
    static var screenshotLanguage: String? {
        value(for: "-PlatterheadScreenshotLanguage")?.lowercased()
    }

    static var settingsRequested: Bool {
        value(for: "-PlatterheadScreenshotSettings") != nil
    }

    static var nowPlayingRequested: Bool {
        value(for: "-PlatterheadScreenshotNowPlaying") != nil
    }

    static var creativeCommonsRequested: Bool {
        value(for: "-PlatterheadScreenshotCreativeCommons") != nil
    }

    /// Deterministic Apple Music surface. Simulator MusicKit is unavailable, so
    /// Find renders `AppleMusicScreenshotView` and never touches authorization,
    /// MusicKit, or playback for this launch.
    static var appleMusicRequested: Bool {
        value(for: "-PlatterheadScreenshotAppleMusic") != nil
    }

    static var supportPurchaseRequested: Bool {
        value(for: "-PlatterheadScreenshotSupportPurchase") != nil
    }

    static var myMusicSongsRequested: Bool {
        value(for: "-PlatterheadScreenshotMyMusicSongs") != nil
    }

    static var startPlaybackRequested: Bool {
        value(for: "-PlatterheadScreenshotStartPlayback") != nil
    }

    static var carPlayRequested: Bool {
        value(for: "-PlatterheadCarPlayScreenshot") != nil
    }

    static var supporterRequested: Bool {
        value(for: "-PlatterheadScreenshotSupporter") != nil
    }

    static var resetSupporterRequested: Bool {
        value(for: "-PlatterheadScreenshotResetSupporter") != nil
    }

    /// Screenshot launches must not restore the previous capture's queue:
    /// a stale, partially-cached Jamendo row otherwise raises a failure toast
    /// over the very screen being captured. Seed launches still start their
    /// own queue explicitly.
    static var skipQueueRestoreRequested: Bool {
        value(for: "-PlatterheadScreenshotSkipQueueRestore") != nil
    }

    static var initialTab: AppTab? {
        switch value(for: "-PlatterheadScreenshotInitialTab")?.lowercased() {
        case "listen": return .listen
        case "mymusic", "library": return .myMusic
        case "find", "search": return .find
        default: return nil
        }
    }

    static var seedMarkerURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("PlatterheadScreenshotsSeeded")
    }

    /// Written once a real remote track has confirmed playback, so the
    /// screenshot script can wait for Now Playing instead of capturing a
    /// spinner or 0:00. Never used by an ambient row.
    static var nowPlayingReadyMarkerURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("PlatterheadScreenshotNowPlayingReady")
    }

    private static func value(for flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(index + 1) else { return nil }
        let value = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
#endif
