# MainActor / observer audit — December 2026

Trigger: before the 1.1 submission, the owner reported two field symptoms:

- the Now Playing overflow menu flashed continuously at roughly 1 Hz;
- scrolling stuttered on several pages, especially Listen home.

This audit traces both to the same design: one large `@MainActor`
`ObservableObject` (`AudioPlayer`) publishes elapsed time twice a second, and
SwiftUI observes objects, not individual properties. Every view holding the
player, or a parent of one, re-evaluates its body on every playback tick even
when it only reads the track title or a transport flag.

## Root cause

`AudioPlayer.addPeriodicObserver()` installs an `AVPlayer` time observer at
0.5 s (`Sources/Audio/AudioPlayer+Observers.swift`). Until this change it wrote:

- `@Published currentTime`
- `@Published duration`

on every callback. `AudioPlayer` is passed through the environment to
`RootView`, `NowPlayingView`, `UpNextView`, `AppPresentations`,
`AppStatusBanners`, `MiniPlayerAccessory`, `TrackDetailCard` and others. Because
`@EnvironmentObject` subscribes to the whole object, any of those views — and
their children that are not explicitly equatable — re-evaluated twice a second
while anything played. The effects were amplified by:

- `RootView` reading `player.continueListeningPresentation` (which includes
  `currentTime`) to decide the tab accessory, so the root `TabView` itself was
  rebuilt at 2 Hz;
- `NowPlayingView` reading `currentTime`/`duration` inline for the scrubber, so
  the whole screen (including the top-bar host around the overflow menu) was
  rebuilt at 2 Hz;
- lists whose rows only perform actions but still held
  `@EnvironmentObject var player` (`TrackDetailCard`, On My Watch, ambient
  playlist), so every row was invalidated on every tick;
- `AppState`'s 5 s watch-transfer refresh assigning every watch property
  unconditionally. `@Published` emits on assignment even when the value is
  equal, so the whole app was republished every 5 s while the watch was idle.

The earlier menu fixes extracted menu bodies and made them non-observing
(`TrackContextMenu`, `SourceOverflowMenu`, `NowPlayingActionsMenu`). Those
remain correct, but they could not help while the parent hosting the menu was
itself rebuilt on every tick.

## High-frequency publishers

| Cadence | Source | Publishes | Notes |
| --- | --- | --- | --- |
| 0.5 s | `AudioPlayer+Observers.swift` (`addPeriodicObserver`) | elapsed/duration now isolated in `PlaybackClock`; cache state only on change | was `currentTime` + `duration` on the player |
| 0.5 s | `AppleMusicController.startProgressUpdates` | `AudioPlayer.appleMusicPlaybackProgress` → clock, persistence | was also rewriting the system Now Playing payload |
| 1 s | `AudioPlayer.persistTick` / `PlaybackPositionPersistor.save` | synchronous file + `UserDefaults` write | still on the main actor |
| 2 s | `IndexStatusModel.startPolling` | status snapshot while the index screen is visible | screen-local; assigns unconditionally |
| 3 s | On My Watch `.task` in `MyMusicView` | `AppState.refreshWatchState()` | only while that screen is visible |
| 5 s | `AppState.startWatchTransferTick` / `PhoneWatchRuntime.tick` | watch arrays + management snapshot | now guarded; connection age capped at 90 s |
| 5 s | `DiscoveryRuntimeController.startPauseRefreshLoop` | settings state only | no UI publish |
| 14 ms/char | `TypewriterText` | local reveal count | small subtree, but layout work while typing |
| 0.5 s | watch `AVPlayerOutput` time observer | watch elapsed | watch-only |

## Observation map (before this change)

| View | Observed | Read on every tick | Needed the tick? |
| --- | --- | --- | --- |
| `RootView` | `AppState`, `AudioPlayer` | tab, focus, current track, `continueListeningPresentation` | no |
| `AppPresentations` | both | sheet/alert bindings | no |
| `AppStatusBanners` | both | banner text | no |
| `MiniPlayerAccessory` | both | title, play state | no |
| `NowPlayingView` | both | artwork, meta, scrubber, transport | only scrubber |
| `UpNextView` | both | queue projection | no |
| `TrackDetailCard` | both | actions only | no |
| On My Watch | both | actions only | no |
| `AmbientPlaylistView` | player | actions only | no |
| `ContinueListeningSlot` | player | presentation (includes elapsed) | only when paused state changes |

`ListenView` itself only observes `AppState`, but it sits inside `RootView`'s
`TabView`; the root rebuild dragged its hosting/diffing work along on every
tick. That is why Listen scrolling felt slow even though its own body did not
read `currentTime`.

## What changed

1. **`PlaybackClock`** (`Sources/Audio/PlaybackClock.swift`) now owns
   `currentTime` and `duration`. `AudioPlayer.currentTime`/`.duration` remain
   as read-through computed properties, so playback code and tests are
   unchanged, but a clock tick no longer sends `AudioPlayer.objectWillChange`.
2. **`PlaybackCacheProgress`** (`Sources/Audio/PlaybackCacheProgress.swift`)
   owns `cacheState`/`cachePercent`/`cachedFraction` for the same reason. The
   cache glyph updates while a remote download advances; it must not rebuild
   the Now Playing screen or its menu host.
3. **Progress-only observation.** `NowPlayingProgressBar` is the only Now
   Playing view that observes the clock and cache progress, and it computes the
   quality chip itself. The screenshot readiness marker observes only the
   clock. The rest of the screen observes transport/queue state, which changes
   on real events.
4. **`currentTrack`, `currentIsAppleMusic` and the crossfade boundary check are
   O(1).** They used to go through the `queue` projection, which maps every
   `PlaybackQueueEntry` to a `TrackRow`; the 0.5 s observer called them several
   times per tick, so a long queue meant thousands of row copies per second
   even when no SwiftUI view was involved. `continueListeningPresentation`
   also exits before materializing the queue while playing.
5. **Action-only views stop observing the player.** `TrackDetailCard`, the On
   My Watch list and `AmbientPlaylistView` use `AudioPlayer.shared` for their
   actions, matching the existing non-observing menu pattern. `UpNextView` no
   longer observes `AppState` for its Keep Playing toggle, and Listen's
   `ContinueListeningSlot` no longer observes `AppState` just to set
   `showNowPlaying`.
6. **Watch refresh only publishes real changes.** `refreshWatchStateFromRuntime`
   compares each value before assigning. `connectedForSeconds` caps at 90 s,
   the point at which `WatchSettingsView` stops displaying it, so an idle
   connected watch no longer changes the snapshot every 5 s. `PhoneWatchRuntime.tick`
   no longer runs a second full `refresh()`, and `AppState.refreshWatchState`
   no longer repeats the projection after the runtime's own `onChange`.
7. **The Sound Index poll no longer republishes unchanged state.** `IndexStatusModel.refresh`
   compares the snapshot, presentation, load state and error before assigning,
   and background polls do not toggle `isLoading`. My Music's root body therefore
   stopped re-evaluating every 2 s while the status sheet was closed.
8. **No per-tick Now Playing rewrite.** The 0.5 s observer and Apple Music
   progress loop no longer call `refreshNowPlayingTime`. The elapsed/rate pair
   is published on transport events and seeks, and the system extrapolates it.

Regression coverage: `Tests/PlaybackObservationAuditTests.swift` asserts the
clock and cache progress are separate, the player never publishes on a clock or
cache write, only the progress bar observes them, action-only views are
non-observing, `currentTrack`/crossfade reads use `queueEntries`, and the
watch/Now Playing paths keep their guards.

## Remaining risks (not changed here)

These are real costs but do not invalidate the root/menu fix. They are ordered
by likely user impact.

1. **Synchronous playback persistence at 1 Hz.** `persistTick()` calls
   `PlaybackPositionPersistor.save`, which reads the existing snapshot, JSON
   encodes the new one, writes a temp file, renames it, and writes App Group
   defaults on the main actor (`Sources/Snapshot/PlaybackStateStore.swift`,
   `PlaybackStateFileStore.swift`). Moving the file/defaults write to a serial
   background queue while keeping ordering and the admission policy would
   remove a 1 Hz hitch during playback.
2. **Cache glyph polling.** `refreshCacheState()` launches actor work every
   0.5 s for remote tracks (`meta`, `rangeMap`, `totalBytes`). It only
   publishes on change, so it no longer causes view churn, but a 2 s cadence
   would cut the actor traffic.
3. **Watch management snapshot every 5 s.** `PhoneWatchRuntime.refresh()` runs
   several DB reads and builds the full `PhoneWatchManagementPresenter`
   snapshot. The AppState guard prevents UI churn when values are equal, but
   the work still runs while idle. Refresh only while a watch surface is
   visible, or raise the cadence when no transfer is active.
4. **`watchGlyphState` per row.** `liveWatchTransferFraction` enumerates
   `WCSession.default.outstandingFileTransfers` for every row during body
   evaluation. Cache the fraction map once per refresh instead of rebuilding
   it per row.
5. **Track rows observe all of AppState.** `TrackRowView`
   (`Sources/Features/Components.swift`) is an `@EnvironmentObject` reader and
   calls `phoneDownloadState`/`watchGlyphState` during `body`. A screenful of
   unknown download states resolves into `phoneDownloadResolvedTick` (coalesced
   at 50 ms), which republishes AppState and re-renders every visible row
   during scrolling. A small per-row projection (or passing the resolved glyph
   state down) would remove that churn.
6. **`@MainActor` on the whole player.** Queue construction, item building,
   file-existence checks and persistence all run on the main actor. This is
   correct for AVPlayer/UI ordering but means track changes can hitch on large
   remote queues; moving pure file/URL preparation to a nonisolated helper
   would help.
7. **Typewriter reveal at 14 ms** updates a local `@State` per character. It is
   isolated to the summary text, but it still runs layout while the user may be
   scrolling; a shorter reveal or `TimelineView`-style cadence would be
   cheaper.
8. **Play-history refreshes do full work per boundary.** Every first credit,
   pause and forced track-change flush posts `.tonearmPlayHistoryDidChange`;
   `AppState` responds by reading all play events, recomputing all-time and
   seven-day summaries, and publishing the widget snapshot twice. A normal
   transition can post twice (outgoing flush + incoming credit). Coalescing the
   notification and sharing one widget publish would remove a per-track hitch.
9. **Listen owns too much state.** `ListenView` keeps the generated summary,
   typewriter text, Top-40 load state and stale flag, so generated-copy and
   chart transitions invalidate the entire home body. `shelves` also rebuilds
   item arrays/closures, and `weeklyChart` walks all-time `dailyRollups` on
   each body. Extracting those sections (and using a lazy stack for Top-40)
   would make them independently diffable.
10. **The watch app repeats the same pattern.** `WatchRootView` and the watch
   `TabView` observe the 2 Hz watch player even when their bodies no longer
   read elapsed time; the always-on Now Playing view observes it while showing
   minute-granularity text. Splitting elapsed time into a progress observable
   (as on the phone) would remove that wakeup.
11. **Widget and Now Playing publishing is duplicated.** A track start can
   publish the widget from `updateNowPlaying` and again after artwork, while
   `refreshRecentlyPlayed` and `refreshListeningStats` each publish their own
   snapshot. `WidgetCenter.reloadAllTimelines()` and App Group writes are not
   free; coalesce to one publish per transport event.

**Follow-up (December 2026).** The scroll-driven parts of items 4 and 5 are
fixed for 1.1: `watchGlyphState` reads a cached transfer-fraction map refreshed
once per watch tick instead of enumerating `WCSession` per row; `TrackRowView`
resolves its phone-download glyph through `phoneDownloadStateAsync` instead of
republishing `phoneDownloadResolvedTick` for every screenful during a scroll;
and the row is split so only its text label and accessory strip observe
`AppState`, leaving the artwork and layout untouched by unrelated publishes.
The global tick still exists for the few non-list consumers (Now Playing,
context menus) that use the synchronous API. Regression coverage is in
`Tests/PlaybackObservationAuditTests.swift`.

## Verification

- Source contracts in `Tests/PlaybackObservationAuditTests.swift` pin the
  observation shape.
- `scripts/ci-validate.sh --fast` for structural checks; full CI compiles the
  app and runs the Swift package tests.
- Manual checks after install: open the Now Playing overflow menu while a track
  plays and confirm it stays open through multiple seconds; scroll Listen and
  My Music during playback; pause and confirm the Continue card/progress still
  update; scrub and confirm the lock-screen elapsed time still moves.
