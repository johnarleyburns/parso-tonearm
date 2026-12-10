# Apple Podcasts plan

Status: shipped on `main` as PR #540 (merge `a098488`, 2026-12-09).

Release status: shipped on `main`. TestFlight build **1.1.1136 (1136)** included
this MVP together with the Apple Music MVP; it is the first build recorded with
both features. The current build as of 2026-12-09 is **1.1.1138 (1138)**. Device
verification against the builds remains a separate QA step.

## Decision

Add a **Podcasts** discovery pill to Find and a **Podcasts** scope to My Music.
The feature uses Apple's public podcast catalog for discovery, then plays the
publisher's public RSS enclosure through Platterhead's existing player.

This is the easy, compliant win:

- Apple explicitly makes the catalog available to third-party podcasting
  services and points developers at the iTunes Search API.
- The audio is publisher-hosted; Apple is a directory, not the stream host.
- Playback, queueing, history, favorites, downloads, Now Playing, CarPlay and
  Watch reuse the existing long-form remote-audio paths.
- No Apple account is required, and no personal Apple Podcasts data is read.

## What Apple provides

- `https://itunes.apple.com/search?media=podcast&entity=podcast&term=…`
  returns show name, publisher, artwork, genre, episode count and `feedUrl`.
- `https://itunes.apple.com/lookup?id=<show>&entity=podcastEpisode&limit=200`
  returns recent episodes, including public `episodeUrl` values for audio.
- No API key or Apple account.
- About 20 requests/minute; cache and debounce.
- Episode lookup is capped at 200 and may be sparse for high-frequency shows.
  The app labels the list as the latest available episodes rather than
  claiming a complete archive.
- Creators can opt out of third-party catalog distribution. We use the API as
  the source of truth and do not work around an absent show.

## What we will not do

- Do not read or sync the user's Apple Podcasts library, follows or play
  history. There is no documented public API for that; the web endpoint used
  by Apple's own player is not a supported third-party API.
- Do not play subscriber-only/DRM episodes. They are Apple Podcasts-only.
- Do not scrape the Apple Podcasts app or website.
- Do not use the Apple Podcasts icon or present the tab as Apple Podcasts.
- Do not re-host, convert, or redistribute publisher audio.

## Compliance notes

- App Review 5.2.2: Apple's public catalog documentation is the authorization
  evidence. Keep it in the review notes.
- App Review 5.2.1/5.2.5/4.1: use a generic "Podcasts" label and Platterhead's
  own UI; do not imitate Apple Podcasts.
- Apple Podcasts identity guidelines: the approved "Listen on Apple Podcasts"
  badge is promotional artwork for outbound links. This MVP uses a plain text
  link plus the Apple trademark credit rather than reproducing the badge, and
  never uses Apple's icon as the tab icon. If the badge is added later, use
  Apple-provided artwork unmodified and link it to the show.
- Add "Catalog from Apple Podcasts" attribution on the Podcasts surface.
- Do not imply Apple sponsorship or endorsement.

## MVP scope

### Find > Podcasts

- New discovery pill in Find's pill rail.
- Search the Apple catalog by show name/publisher with the existing Find query
  field and a 350 ms debounce.
- Show results: artwork, show title, publisher, genre, episode count.
- Tap a show to open the show page.
- Show page: artwork, publisher, genre, "Follow" toggle, latest episodes,
  "Listen on Apple Podcasts" outbound link.
- Tap an episode to open the shared detail sheet; Play Now, Play Next, or Add
  to Queue persists it under the show's `.podcast` source through
  `RemoteFindActions` and adds it to the show's automatic playlist.
- Empty state includes search suggestions; failed state names the real error
  and offers Retry.

### My Music > Podcasts

- New My Music scope.
- Lists followed podcast shows (`.podcast` sources), with episode count and a
  generic podcast fallback icon.
- Tap a show to open the same show page.
- Recently played podcast episodes appear as a section, using the existing
  `TrackRow` list and player actions.
- Swipe/context menu unfollows a show (deletes its source and episodes) after
  confirmation.

### Data model

Add `SourceKind.podcast`.

A show is one `Source`:

- `kind`: `.podcast`
- `iaIdentifier`: Apple `collectionId` (durable show identity)
- `originalURL`: publisher `feedUrl`
- `title`: show title
- `followUpdates`: true while followed
- `licenseText`: "Apple Podcasts catalog"

An episode is a `Track` under that source, with the show as its album:

- `remoteURL`: public `episodeUrl`
- `remoteNodeID`: episode GUID / track ID
- metadata: episode title, show artist, release year, duration, artwork,
  genre, track number (newest-first index)
- `Asset.kind`: `.remote`

Playback and persistence reuse `RemoteFindActions.play`,
`AppState.persistRemoteTrack`, `RemotePlaylistIngest`, downloads,
play history, favorites and queue restore.

### New remote provider

`ApplePodcastsProvider` implements `RemoteLibraryProvider`:

- `sourceKind == .podcast`
- `resolve(node:)` returns the node's public audio URL
- `browse(path:)` returns an empty list (episode browsing is the catalog view)
- `refresh()` is a no-op

This is enough for the existing remote-item persistence path; it does not
pretend a podcast show is an archive.org or music-server library.

### Apple catalog client

`ApplePodcastsAPI`:

- `searchShows(term:country:limit:)`
- `episodes(showID:country:limit:)`
- Decodes `podcast` and `podcastEpisode` results.
- Filters to audio episodes with an HTTPS `episodeUrl`.
- Maps artwork, publisher, duration, date, description and GUID.
- Uses a shared `URLSession`, a small in-memory cache, and no server proxy.
- Errors are `LocalizedError` with actionable copy.

No XML/RSS parser is needed for the MVP because Apple's episode lookup already
returns public enclosure URLs. If a show's archive is visibly truncated, the
UI says "latest episodes"; RSS parsing can be a follow-up for deeper archives.

### Non-goals

- Variable playback speed, skip silence, chapters, transcripts.
- Apple Podcasts account/library sync.
- Subscriber/DRM episodes.
- Video podcasts.
- Full historical archive guarantees.

## Implementation checklist

- [x] Written plan and compliance notes.
- [x] Add `SourceKind.podcast` and handle every switch that needs a case.
- [x] Add `ApplePodcastsAPI` models/client and tests.
- [x] Add `ApplePodcastsProvider` and factory wiring.
- [x] Add `AppState` follow/unfollow/source helpers.
- [x] Add Find pill, `PodcastsFindView`, show page and episode playback.
- [x] Add My Music Podcasts scope and library view.
- [x] Add localized strings and attribution.
- [x] Keep podcast episodes out of My Music's music-only browse scopes.
- [x] Persist public Apple artwork for episode rows.
- [x] Add tests for API decoding/filtering, provider dispatch, durable
      identity, the shared row model, and music-library scoping.
- [x] Run PR validation and merge to `main` (PR #540, merge `a098488`).

## Implementation notes

- A podcast show is a `.podcast` source keyed by the Apple collection ID; its
  episodes are ordinary `Track` rows, so playback, history, favorites,
  downloads, queue restore, CarPlay and Watch all reuse existing paths.
- My Music's Songs/Artists/Albums/Genres scopes filter `.podcast` rows via
  `AmbientLibraryPolicy.musicRows`; Podcasts and Jump Back In/Favorites keep
  them available.
- `ApplePodcastsProvider.resolve` returns the persisted public enclosure URL.
  Apple's catalog is only used for discovery and the latest-episode list; the
  app never proxies or re-hosts the audio.
- Episodes with a non-HTTPS enclosure, a non-audio content type, or no public
  `episodeUrl` are excluded. Subscriber-only/DRM episodes do not expose a
  public enclosure and therefore cannot enter the app through this path.

## MusicKit research

See `docs/musickit-feasibility.md` for the separate background research on
purchased Apple Music, the user's local/iCloud library, and subscription
playback. The Podcasts MVP deliberately does not depend on MusicKit.

Short version: MusicKit can play purchases, Music-app local/synced/downloaded
items, and the subscription catalog, but only inside Apple's own playback stack.
It cannot feed Platterhead's `AVPlayer`, EQ, crossfade, analysis, offline cache,
or `LibraryStore` rows. The Apple Music MVP is the iOS 27 Music Picker plus
`ApplicationMusicPlayer` as a separate, optional in-app playback mode. It never
links out to or hands off to the Apple Music app. See
`docs/apple-music-mvp.md`.
