# Apple Music MVP

> **Superseded.** This document records the session-only MVP that shipped in
> 1.1 (PR #541). The current design replaces the separate MusicKit session with
> a unified queue/playlist integration: see
> [`docs/unified-apple-music-integration.md`](unified-apple-music-integration.md).
> The picker-only surface, the separate miniplayer, and the statement that Apple
> Music is not a `SourceKind`/`TrackRow` no longer describe the app.

Status: merged on `main` as PR #541 (`52b9300`). TestFlight build
**1.1.1136 (1136)** uploaded from main run `48391473362`. Device verification is
pending on TestFlight. App Store 1.1 has not been submitted.

## Decision

Apple Music is a separate Find pill with its own in-app playback session. It is
not a `SourceKind`, `Asset`, `TrackRow`, or `LibraryStore` provider.

- **Discovery and selection:** Apple's iOS 27 Music Picker, presented from the
  Apple Music Find surface.
- **Playback:** MusicKit's `ApplicationMusicPlayer`, inside Platterhead.
- **Never:** an "Open in Apple Music" button, an Apple Music deep link, the
  Apple Music app as a playback target, or a handoff to `SystemMusicPlayer`.
- **Never:** Apple Music metadata, queue state, or listening history written to
  the Tonearm library.

This keeps the DRM boundary honest: MusicKit decrypts and plays its own
content, while Tonearm's `AVPlayer` stack keeps ownership of local/remote files
from Tonearm's library.

## Verified iOS 27 API surface

The exact picker API was verified against Apple's documentation JSON for iOS
27:

```swift
@MainActor @preconcurrency
func musicPicker<Selection>(
    isPresented: Binding<Bool>,
    title: Text? = nil,
    selection: Binding<[Selection]>
) -> some View where Selection: PickableMusicItem
```

`Song`, `Track`, and `MusicVideo` conform to `PickableMusicItem`. The MVP binds
`[Song]`.

Playback uses:

- `ApplicationMusicPlayer.shared`
- `MusicPlayer.Queue(for:startingAt:)`
- `prepareToPlay()`, `play()`, `pause()`, `stop()`,
  `skipToNextEntry()`, `skipToPreviousEntry()`
- `MusicPlayer.State.playbackStatus`
- `MusicPlayer.Queue.currentEntry`

Authorization and subscription:

- `MusicAuthorization.currentStatus`, `MusicAuthorization.request()`
- `MusicSubscription.current`
- `MusicSubscription.subscriptionUpdates`
- `canPlayCatalogContent`, `hasCloudLibraryEnabled`

Apple requires `NSAppleMusicUsageDescription`. No MusicKit entitlement key is
needed: enable the **MusicKit App Service** for the explicit App ID
`guru.parso.tonearm` in the developer portal. MusicKit then generates the
developer token automatically. This is an external App ID setting, not a repo
change.

## What the user sees

Find > **Apple Music**:

- Authorization state with a one-tap connect action, denial/restriction copy,
  and an app-Settings link when access is denied.
- Subscription state: catalog playback availability, library-only playback
  when there is no active subscription, and iCloud Music Library status.
- A **Choose Music** button that presents the Music Picker.
- An in-memory picked-song list with artwork, title, artist, album, duration,
  and a row action to start at that song.
- In-app transport controls: previous, play/pause, next, and clear. There is no
  link-out and no Apple Music app handoff.
- Restriction explanations:
  - no BPM/key/energy analysis or sound-search indexing;
  - no Apple Watch transfer, downloads, or offline caching;
  - no Tonearm EQ, crossfade, or ReplayGain;
  - not saved to My Music, playlists, favorites, listening history, or the
    Tonearm queue;
  - one playback engine at a time;
  - catalog playback needs an Apple Music subscription and a connection.
- Apple Music trademark credit and MusicKit attribution.

The Find search field continues to search Tonearm's unified library. The Apple
Music surface says so explicitly and directs users to the music picker.

## Playback coordination

`AppleMusicController` is a MainActor `ObservableObject` singleton. It owns the
MusicKit state and translates it for SwiftUI without exposing `Song` data to
the library layer.

- Starting Apple Music calls `AudioPlayer.shared.pausePlayback()` first.
- Starting any Tonearm playback bumps `AudioPlayer.playbackStartGeneration`;
  the controller observes that explicit-start signal, pauses MusicKit, and
  returns Now Playing / remote commands to Tonearm. It deliberately does not
  observe raw `isPlaying`: an AVPlayer KVO tick after a pause is not a new
  playback intent and must not stop a just-started MusicKit queue.
- `SystemPlaybackBridge.setExternalPlaybackActive(_:)` removes only Tonearm's
  `MPRemoteCommandCenter` targets while MusicKit owns playback. It does not
  disable the shared command objects, so MusicKit's own targets keep working.
- Entering Apple Music clears Tonearm's stale `MPNowPlayingInfoCenter` payload
  and widget snapshot. Returning to Tonearm re-registers Tonearm's targets and
  lets the normal `AudioPlayer` refresh publish its now-playing payload.
- The controller is a process singleton. Leaving `AppleMusicFindView`, changing
  Find pills, or switching tabs never pauses, stops or clears the session.
- While `AppleMusicController.hasActiveSession` is true, the root shell swaps
  its Tonearm miniplayer for `AppleMusicMiniPlayerAccessory`. Paused sessions
  keep the accessory so the user can resume. Tapping it opens
  `AppleMusicNowPlayingView`; Stop and Clear are the only explicit endings.
- MusicKit remains the background audio client and uses the app's existing
  `audio` background mode. No cross-engine crossfade or volume mixing is
  attempted.

## Data boundaries

- Picks are stored only in `AppleMusicController.songs` and the MusicKit queue
  for the current app session.
- The in-memory queue deduplicates by `MusicItemID.rawValue` through
  `AppleMusicQueueModel`; this pure value type is host-tested.
- No `LibraryStore`, `TrackRow`, `AppState`, playlist, favorite, download,
  watch-transfer, or listening-history code is used by the Apple Music
  controller or surface.
- Clearing the queue stops MusicKit and empties the session. It changes nothing
  in the user's Apple Music library or Tonearm library.
- Apple Music playback may still appear in the user's own Apple Music
  Recently Played because that is MusicKit/Apple Music behavior, not a
  Tonearm write. The app copy only promises that Platterhead does not add the
  items to Tonearm.

## App Review / ADPLA notes

- Playback is user-initiated and full-length through MusicKit.
- No paywall, ad, upsell, or subscription gate is wrapped around Apple Music.
- No Apple Music audio is downloaded, cached, exported, or re-hosted.
- No Apple Music metadata is used outside playback and the session queue.
- No Apple Music logo, badge, or outbound Apple Music link is used. The surface
  uses Platterhead's own UI and a plain text trademark credit.
- The picker and authorization prompt are the only Apple-owned UI presented.
- Do not add scrobbling or any other metadata export without a separate legal
  review.

## Release and signing

- Distribution profile `Platterhead Profile` was regenerated on 2026-12-09 with
  the MusicKit App Service enabled, UUID `e08de4a6-2a96-45fa-9d0b-26aa59d5cbd1`,
  expiring 2027-05-06.
- CI secret `APP_PROVISIONING_PROFILE_BASE64` was updated to that profile; it uses
  the same distribution certificate as the previous valid profile.
- First TestFlight build with MusicKit: **1.1.1136 (1136)** from main run
  `48391473362`.
- Build numbers come from `git rev-list --count HEAD`, so every TestFlight upload
  needs a new commit.

## Manual verification checklist

- [ ] Fresh install shows Connect Apple Music, then Apple's permission prompt.
- [ ] Denied access shows the Settings explanation; no prompt loop.
- [ ] Restricted access explains Screen Time/device management.
- [ ] Authorized user can open the music picker and select multiple songs.
- [ ] Picked songs play audibly inside Platterhead.
- [ ] Play/pause, previous, and next control MusicKit.
- [ ] Starting a Tonearm track pauses Apple Music; starting Apple Music pauses
      Tonearm.
- [ ] Lock-screen/Control Center commands target the active engine.
- [ ] No Apple Music item appears in My Music, BPM search, playlists, history,
      downloads, or Apple Watch.
- [ ] No "Open in Apple Music" or other Apple Music app handoff exists.
- [ ] Background audio continues with the app's existing audio background mode.
- [ ] Leaving Find and switching tabs keeps Apple Music playing.
- [ ] The Apple Music miniplayer appears while playing and while paused, and
      opens the Apple Music Now Playing sheet.
- [ ] Connecting Bluetooth while the app is idle starts neither Tonearm nor
      Apple Music.
- [ ] Ending an interruption does not start a player that was paused before it.
- [ ] CarPlay shows one coherent Now Playing session; no competing client.
- [ ] All new copy appears in the seven shipped languages.
