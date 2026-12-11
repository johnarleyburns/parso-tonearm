# Unified Apple Music integration

Status: implemented on `main` (PRs #550, #553, #555 and #556).

This document supersedes the session-only Apple Music MVP described in
`docs/apple-music-mvp.md` and the non-goals in `docs/musickit-feasibility.md`.
Those documents remain as investigation history; where they disagree with this
one, this document wins.

## Product rule

Apple Music is a first-class member of the Platterhead queue and of explicit
user playlists. It is not a library source, a recommendation source, or an
analysis source.

- A user can browse Apple Music inline under **Find → Apple Music**.
- Tapping any row opens the shared Listen-style detail sheet (artwork, title,
  artist, duration, source) with **Play Now**, **Play Next**, **Add to Queue**,
  and **Dismiss**. No Find tap starts playback on its own, and Find has no
  **+** controls.
- Play Now starts a fresh Platterhead queue; Play Next inserts directly after
  the current item; Add to Queue appends without interrupting playback.
- The queue and playlists may mix Apple Music with local, archive.org, podcast,
  Jamendo, and remote-library tracks.
- Playback uses MusicKit's `ApplicationMusicPlayer` when the current queue item
  is Apple Music and Tonearm's `AVPlayer` stack for everything else.
- The standard in-app Now Playing, Up Next, and miniplayer surfaces stay in
  charge of the queue. Apple Music does not get a second parallel player UI.
  While the current row is Apple Music, the app keeps the proven single-client
  handoff: MusicKit owns the system Now Playing/lock-screen slot, and the
  in-app transport continues to drive Platterhead's unified queue.
- Apple Music never participates in BPM/key/energy analysis, Mixes, Keep
  Playing recommendations, blends, downloads, Watch transfer, or CarPlay
  collections.

## What is stored

Only identifying metadata needed to draw a row and re-resolve playback:

| Field | Stored as |
| --- | --- |
| Apple Music song ID | `asset.remoteURL = applemusic://song/<id>` and `track.syncID = applemusic:song/<id>` |
| Title | `track.title` |
| Artist | `artist.name` and/or `album.artist` |
| Album | `album.title` |
| Artwork | `asset.persistedArtworkURL` (public Apple artwork URL) |
| Duration | `track.durationSec` |
| Album/artist IDs | `album.syncID` / `artist.syncID` when MusicKit supplies them |

No audio bytes, FairPlay data, play parameters, BPM, key, energy, waveform,
lyrics, or analysis rows are stored. The playable `Song` value is re-resolved
from the ID on demand and is never persisted.

### Hidden source row

Apple Music tracks live under one hidden `source` row:

- `source.kind = appleMusic`
- title `Apple Music`
- never returned by `allSources()`
- never returned by catalog/listening/search queries

The row exists so the normal playlist and queue foreign keys keep working. It
is deliberately invisible in My Music, Listen, search, libraries, and source
management. Playlist detail loads items by ID directly (not through library
catalog queries), so mixed playlists still show Apple Music rows.

## Data flow

### Browse and add

`AppleMusicController` owns MusicKit authorization, subscription capability,
library browsing, and playback. It does not own the queue.

1. Authorization is read on appearance; the user explicitly connects once.
2. Authorized users immediately see their Apple Music library as Songs, Albums,
   and Artists. A text query searches `MusicCatalogSearchRequest` and can be
   filtered to library matches.
3. Tapping a row opens the shared detail sheet and resolves nothing yet. The
   chosen action resolves the underlying `Song` values and calls
   `AppState.playAppleMusicTracks(_:)` (Play Now),
   `AppState.playAppleMusicTracksNext(_:)` (Play Next), or
   `AppState.addAppleMusicTracks(_:)` (Add to Queue).
4. `AppState` asks `LibraryStore` to upsert one hidden track/asset per song.
   Play-now replaces the queue and starts the first row; Play Next inserts
   directly after the current item; Add to Queue appends without interrupting
   playback.
5. A later MusicKit response without artwork never erases an already-stored
   cover. If MusicKit supplies no cover at all, the artwork service falls back
   to an artist/album/title iTunes lookup for Now Playing and the miniplayer.

### Queue and playlist persistence

Queue rows are the same `TrackRow` type used everywhere else. The existing
`PlaybackStateSnapshot` stores their local track IDs, so a mixed queue survives
a relaunch without a second snapshot format. Playlist items use the existing
`playlist_item.trackId` foreign key.

On restore:

- the queue is rebuilt paused, exactly like every other queue;
- an Apple Music row is not resolved until the user presses play or skips to
  it;
- resolution checks exact library membership first, so purchased and downloaded
  tracks play without a catalog subscription; catalog resolution is the
  fallback and MusicKit decides whether the item is playable;
- a saved position is re-applied through MusicKit's `playbackTime`.

### Engine routing

`AudioPlayer` remains the single queue owner. A protocol seam,
`AppleMusicPlaybackEngine`, is implemented by `AppleMusicController` in the app
target and installed at launch. Core playback logic never imports MusicKit.

| Current item | Pause / resume / seek / next / previous | Now Playing owner |
| --- | --- | --- |
| Tonearm asset | `AVPlayer` stack | `SystemPlaybackBridge` |
| Apple Music asset | `AppleMusicPlaybackEngine` | MusicKit handoff (same queue state in the app UI) |

Rules:

- Starting an Apple Music item stops the local item, cancels prefetch/crossfade,
  and pauses the local engine before MusicKit starts.
- Starting a local item stops MusicKit first, releases the external Now Playing
  slot, then loads the local item.
- `AudioPlayer` continues to advance the queue itself. MusicKit is given one
  song at a time, so queue reorder/removal and mixed next/previous always follow
  Platterhead's queue.
- Repeat-one seeks to zero. At the end of the last **manual/context** item the
  queue advances into Keep Playing; with Keep Playing off it stops, and it never
  loops the queue unless repeat-all is on.
- MusicKit has no end-of-song callback. `AppleMusicController` infers the end
  from the 500 ms `playbackTime` poll against the reported duration
  (`AppleMusicEndOfTrackPolicy`): playing at the duration, stopping at/after it,
  or pausing with the position wrapped to zero all count as the natural end. A
  stop that is genuinely early stays a visible failure; a manual pause or an
  interruption never advances the queue.
- Keep Playing extends every queue, Apple Music included, so a MusicKit item is
  never followed by dead air. Manual `Play Next`/`Add to Queue` entries are
  inserted ahead of the automatic tail, so the user's own choices always play
  first; with nothing queued, Keep Playing fills the tail from the local
  library.

### Unavailable tracks

Apple Music items can become unplayable when the catalog removes them or a
subscription lapses. The app must say so when playback is attempted:

- **Not authorized** — Apple Music access is off; the user is pointed to Find.
- **Subscription required** — the song is catalog-only and the current
  subscription cannot play catalog content.
- **Removed / unavailable** — re-resolution returned no song (or no library
  fallback).
- **Playback failed** — MusicKit returned any other error.

The queue position does not silently move. `AudioPlayer` publishes a
`PlaybackNotice`; the root shell presents it as a blocking alert with the track
name and reason, plus an explicit **Next** action. The same reason is written to
the existing transient banner for VoiceOver/lock-screen-adjacent contexts. A
restored paused queue never probes MusicKit, so an unavailable track is only
reported when the user actually tries to play it.

## UI

### Find → Apple Music

- The browser opens on one heading, **Your Apple Music Library**, with a
  right-justified info button. Authorization, subscription state, limitations,
  and attribution live in the info sheet rather than above the library.
- Inline browse replaces the system `musicPicker` sheet:
  - segmented **Songs / Albums / Artists**;
  - rows show artwork, title, artist, album, and duration;
  - tapping any row opens the shared detail sheet with **Play Now**, **Play
    Next**, **Add to Queue**, and **Dismiss**;
  - album/artist rows use the same sheet and resolve every matching library
    song only when an action is chosen;
  - no row starts playback on tap and Find has no **+** controls;
  - a query searches the catalog and library.
- There is no Apple Music overflow menu or add-to-playlist sheet in Find.
  Apple Music joins explicit playlists later from the standard Now Playing
  add-to-playlist action.

### Add to playlist

The shared add-to-playlist sheet is a standard searchable `NavigationStack`
list: manual playlists first, a single **New Playlist** action, and tap-to-add
with no second confirmation. It uses the system sheet presentation and drag
indicator instead of a content-layer material or a menu picker.

### Standard player surfaces

`NowPlayingView`, `UpNextView`, the tab-bar miniplayer, and the full-screen Now
Playing sheet are used unchanged. Apple Music rows display their stored title,
artist, album, and artwork. Controls that cannot apply (EQ, crossfade,
ReplayGain, analysis, download, Watch transfer) are hidden or disabled for the
current Apple Music item.

## Schema and migration

No new tables and no schema migration are required.

- `SourceKind.appleMusic` and `AssetKind.appleMusic` are new enum raw values.
- The identifier lives in existing `asset.remoteURL` / `track.syncID` text
  columns.
- Artwork lives in existing `asset.persistedArtworkURL`.
- Album/artist IDs live in existing `syncID` columns.

This keeps mixed queue/playlist persistence on the existing schema and avoids a
parallel item table that would need its own reorder, dedupe, and restore rules.

## Explicit non-goals

- No Apple Music content in the **local library scopes**: Listen, unified
  search, sources, CarPlay collections, the Platterhead Watch app,
  widgets-as-a-library, downloads, offline cache, or smart mixes. The My Music
  "Apple Music" scope is a MusicKit-library browser, not a local library
  projection, and the hidden rows never appear in the other scopes.
- The Watch app's projection removes Apple Music rows from every queue snapshot
  and reports no session while MusicKit owns the current item. The Watch cannot
  display, browse, or control Apple Music.
- While Apple Music is the current item, MusicKit owns the system Now Playing
  surface (lock screen, Control Center, and CarPlay's system Now Playing
  template). That is the single-client handoff, not an Apple Music entry in
  Platterhead's CarPlay library, playlists, or search.
- No BPM/key/energy analysis or analysis jobs for Apple Music rows.
- Keep Playing continues **after** an Apple Music item, but its picks come from
  the local library; Apple Music rows are never injected into Keep Playing
  recommendations.
- No writing to the user's Apple Music library, favorites, or playlists.
- No App Store submission in this change.

## Test strategy

Unit tests cover the pure contract:

- reference/locator round-trip and metadata mapping;
- availability classification and user-facing reasons;
- hidden-source catalog filtering;
- idempotent upsert and mixed playlist membership;
- mixed queue snapshot restore;
- engine routing for play/pause/resume/seek/next/previous/end/failure;
- paused restore does not contact MusicKit;
- the Watch queue projection excludes Apple Music rows and reports no session
  while an Apple Music item is current;
- wiring contracts for the inline browser and the removed session-only UI.
