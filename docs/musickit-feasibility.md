# MusicKit feasibility: purchases, local library, and subscription

Status: research complete. The session-only MVP shipped in `docs/apple-music-mvp.md`;
the current unified queue/playlist design is specified in
[`docs/unified-apple-music-integration.md`](unified-apple-music-integration.md).
Where this research document says MusicKit items cannot enter
`Track`/`Asset`/`TrackRow`, that conclusion is superseded: Apple Music rows are
now hidden identifying rows that MusicKit still plays through its own engine.
The DRM, analysis, download, and AVPlayer limitations below remain true.

Research date: 9 December 2026. Target: iOS 27 and the current MusicKit / Apple
Music API.

Labeling: **[Community]** marks developer-forum or GitHub reports, not Apple
documentation. Everything else is backed by Apple documentation, WWDC sessions,
the Developer Program License Agreement, or App Review Guidelines.

## Bottom line

MusicKit can reach all three content categories the owner asked about, but the
boundaries matter more than the feature list:

1. **Purchased iTunes/Apple Music Store content** — yes, when the purchase is
   present in the user's Music library. It can play without an Apple Music
   subscription. There is no purchase-history API, no buy API, and no file
   access.
2. **Local music** — yes for music in the **Music app's own on-device
   library**, including computer-synced tracks and downloaded Apple Music
   items. No for arbitrary files in Files, iCloud Drive, app containers, or
   Platterhead-imported folders.
3. **Apple Music subscription catalog** — yes, with an active subscription and
   `MusicSubscription.canPlayCatalogContent == true`. Without a subscription,
   catalog metadata/search can still be read, but full catalog playback is
   unavailable; the Music Picker shows only the user's library.

The architectural consequence is decisive: **MusicKit items cannot be played
through Platterhead's `AVPlayer`/`AudioPlayer`, cannot receive its EQ,
ReplayGain, crossfade curves, BPM/key analysis, or offline cache, and cannot be
merged into `Track`/`Album`/`Asset` as first-class library rows.** MusicKit
playback is a separate playback stack with its own queue and Now Playing
behavior.

**Recommended split:** keep Platterhead's local/remote library on `AVPlayer`;
add a separate, optional **Apple Music mode** using MusicKit's
`ApplicationMusicPlayer` — ideally the iOS 27 Music Picker — for library,
purchased, synced, and subscription playback.

## The four content buckets

| Content | Where it lives | MusicKit can read? | MusicKit can play? | Custom `AVPlayer` can play? | Key caveat |
|---|---|---:|---:|---:|---|
| **iTunes Store purchase** | User's Music library / iCloud Music Library | Yes, if in library | Yes, even without subscription | Only if a DRM-free local file exists outside MusicKit | No purchase-history API; no file URL from MusicKit |
| **Matched/uploaded iCloud Music Library item** | iCloud Music Library | Yes | Yes, via MusicKit | No | May have no catalog ID; may play the catalog match rather than the user's upload |
| **Apple Music subscription catalog** | Apple Music service | Yes (metadata/search) | Yes, with subscription | No | FairPlay-protected; full songs only through MusicKit |
| **Downloaded Apple Music track** | Music app's on-device downloads | Yes; filter with `includeOnlyDownloadedContent` | Yes, via MusicKit | No | No download API; user must download in Music app |
| **Computer-synced local file in Music app** | Music app's on-device library | Yes, per Apple's 2026 “synced music” wording and **[Community]** reports | Yes, via MusicKit (device-test) | Possibly if a DRM-free `assetURL` is available through MediaPlayer | Not an arbitrary-files API |
| **Local file outside Music app** (Platterhead import, Files, iCloud Drive, folder) | App container / filesystem | **No** | **No** | Yes — Platterhead's existing path | MusicKit cannot see or import it |
| **Podcast/audiobook** | Separate Apple services | No (not MusicKit music) | No | Existing Platterhead podcast path | Apple Podcasts catalog is separate |

Official wording that settles the big questions:

> “An Apple Music subscription is not required to use MusicKit, but the app will
> only be able to access purchased or synced music without one.”
> — [WWDC26 session 254, “Integrate MusicKit into your app”](https://developer.apple.com/videos/play/wwdc2026/254/)

> “On iOS, unlike other requests to fetch content from the music catalog,
> `MusicLibraryRequest` will not actually load data from the network. Instead,
> it will load items from the copy of the user's library that is stored on
> device.”
> — [WWDC22 session 110347, “Explore more content with MusicKit”](https://developer.apple.com/videos/play/wwdc2022/110347/)

> “iCloud Music Library contains only those resources the user adds to their
> personal library. For example, it contains items from Apple Music, songs
> purchased from iTunes Store, and imports from discs and other apps. This
> library can include content that's not in the Apple Music Catalog.”
> — [Apple Music API overview](https://developer.apple.com/documentation/applemusicapi)

> “A Boolean value that indicates whether the library response should only
> include items downloaded on the user's device.”
> — [`MusicLibraryRequest.includeOnlyDownloadedContent`](https://developer.apple.com/documentation/musickit/musiclibraryrequest/includeonlydownloadedcontent)

## What MusicKit can read and play

### Subscription catalog

MusicKit exposes catalog search, resource requests, charts, recommendations,
and related metadata through `MusicCatalogSearchRequest`,
`MusicCatalogResourceRequest`, and related types. Catalog metadata requests
require the **developer token**, not a Music User Token, so Platterhead can
search the catalog before the user authorizes personal library access.

Playback is different. Full catalog playback requires an active Apple Music
subscription, represented by `MusicSubscription.canPlayCatalogContent`. Without
it, catalog playback should be disabled and the app can present
`MusicSubscriptionOffer`.

### User library

`MusicLibraryRequest<Song>`, `<Album>`, `<Playlist>`, etc. fetch from the user's
music library. On iOS the request reads the **on-device copy** of the library,
so it works without a network round trip and can support offline browsing. It
supports filtering, sorting, pagination, and `includeOnlyDownloadedContent`.

MusicKit also has write APIs (`MusicLibrary.shared.add`, playlist editing). They
add **catalog items** to the user's library; they do not import local files.

### Purchases

There is no documented “purchases” endpoint in the Apple Music API and no
MusicKit API to buy music or enumerate purchase history. Purchases appear as
**library items** when they are in the user's library. Apple's 2026 session
explicitly says purchased music is accessible without an Apple Music
subscription.

A **[Community]** report from the Music Assistant project describes iTunes
purchases in a library as sometimes having a `purchasedId` and no `catalogId`;
that is consistent with Apple's library model but is not official API
documentation.

Practical consequences:

- A purchase hidden, removed from the library, or never re-downloaded may not
  be visible to MusicKit.
- MusicKit can play a purchase in the library, but does not give Platterhead the
  purchased file.
- To play a purchased DRM-free file inside Platterhead's own engine, the user
  must import that file through the existing local-file path.
- Deep-linking to the **library page** of a computer-synced/purchased album is
  not supported; normal Apple Music links open the catalog version. A
  **[Community]** report describes this limitation.

### Local files, synced files, and downloads

**A. Music app's on-device library.** MusicKit reads it. Apple's 2026 session
calls out “purchased or synced” music as accessible without a subscription. A
2026 **[Community]** report confirms MusicKit can read albums and tracks from a
computer-synced library.

**B. Downloaded Apple Music subscription content.**
`includeOnlyDownloadedContent = true` lets the app list only downloaded items.
Apple documents that library fetching can support a fully offline experience.
It does **not** document a third-party download API or a guarantee that every
downloaded item plays offline. Playback still goes through
`ApplicationMusicPlayer` and should be device-tested.

**C. Arbitrary local files.** MusicKit cannot see files in the app container,
Files/iCloud Drive, external folders imported into Platterhead, or a Mac folder
not added to the Music app. There is no MusicKit API to import a local file into
the Music library. Platterhead's existing local-folder + `AVPlayer` path remains
the correct solution.

**D. Local files in the Music app but not in iCloud Music Library.** These are
the computer-synced case. They are in the Music app's on-device database, so
MusicKit may see them. Apple does not publish a per-item guarantee, and some
personal-library songs can fail with playback errors
**[Community]**.

### What MusicKit cannot see

- Files in Files/iCloud Drive/app containers.
- Local folders imported into Platterhead.
- Podcasts and audiobooks.
- Purchase history not represented in the library.
- Audio bytes, FairPlay keys, decrypted PCM, or downloadable file URLs.
- A purchased track removed or hidden from the library.

## Playback: engines, DRM, and coexistence

### Player comparison

| Engine | Queue ownership | Now Playing | Background | Can play | Audio/EQ access | Verdict |
|---|---|---|---|---|---|---|
| **`ApplicationMusicPlayer`** | App owns a full read/write queue | App is Now Playing app | Continues with audio background mode | Catalog, library, purchases, synced/downloaded items | None | Best in-app Apple Music mode |
| **`SystemMusicPlayer`** | Controls Music app; queue write-only except current entry | Music app is Now Playing app | Continues after app quits | Same Apple Music/library content | None | Not recommended; hijacks Music app state |
| **`MPMusicPlayerController`** | App queue; legacy API | App can publish/handle remote events | Application player stops in background | Local Music library and Apple Music play parameters | None | Legacy fallback only |
| **`AVPlayer`** (Platterhead today) | Platterhead owns | Platterhead publishes | Yes with audio mode | Local/remote files, DRM-free audio | Full — EQ, taps, crossfade, ReplayGain, analysis | Keep for Platterhead's own library |

`ApplicationMusicPlayer` has full read/write queue access: set a queue from a
`Song`, `Album`, or `Playlist`; insert/remove entries; observe
`state.playbackStatus`; call `prepareToPlay()`, `play()`, `pause()`,
`skipToNextEntry()`. `SystemMusicPlayer` lets you set the queue but you cannot
inspect it except for the current item.

### DRM/FairPlay and why `AVPlayer` cannot play MusicKit items

Apple Music catalog streams and downloaded subscription tracks are
FairPlay-protected. MusicKit obtains the license and decrypts content inside
Apple's playback service. The app never receives a playable asset URL, FairPlay
key, decrypted PCM, or `AVPlayerItem`.

`PlayParameters` is explicitly opaque: it represents parameters to initiate
playback through a music player, not a URL. `Song.url` is a web URL, not an
audio stream. Therefore:

- `AVPlayer` cannot play Apple Music catalog, downloaded subscription tracks,
  or protected library items.
- Platterhead's EQ, audio tap, ReplayGain, BPM/key analysis, fingerprinting,
  custom caching, and crossfade cannot be applied to MusicKit content.
- MusicKit's own crossfade is the only supported crossfade. It exposes only a
  duration, not dual-deck control or a custom curve **[Community]**.

A local purchased file may be DRM-free (iTunes Plus), but MusicKit still does
not expose it. MediaPlayer can expose `MPMediaItem.assetURL` for local,
non-DRM assets and `hasProtectedAsset` for DRM. That is a possible route for
local DRM-free files, but it is **not** a MusicKit route and does not solve
subscription content.

### Can MusicKit playback coexist with Platterhead's player?

Technically yes, but only as **one active engine at a time**. They should not
play simultaneously.

Key issues:

1. **Two Now Playing clients.** MusicKit automatically publishes Now Playing and
   handles remote commands. A **[Community]** iOS 27 report says an app playing
   both its own audio and Apple Music has two MediaRemote clients; MediaRemote
   elects the active source, but `CPNowPlayingTemplate` can stay on the wrong
   client — relevant because Platterhead has CarPlay audio.
2. **Remote command conflicts.** If both engines register
   `MPRemoteCommandCenter` handlers, play/pause/skip can target the wrong
   engine. Use one coordinator and dispatch commands to the active engine.
3. **Audio-session conflicts.** Use one `.playback` session, pause the other
   engine before starting, and handle interruptions/route changes.
4. **No app-level volume.** `MusicPlayer` exposes no volume property; use system
   volume.
5. **No cross-engine crossfade.** Platterhead cannot crossfade a local track
   into a MusicKit track because MusicKit exposes no volume/audio access.

Design rule: pause and park Platterhead's queue before entering Apple Music
mode; pause MusicKit before resuming Platterhead's queue; make the active engine
obvious. Do not attempt simultaneous playback.

### Queue, history, and Now Playing

- `ApplicationMusicPlayer.shared.queue` is observable and editable.
- `SystemMusicPlayer`'s queue is effectively write-only.
- `affectsListeningHistory` (new in 2026) controls whether a MusicKit queue
  appears in the Music app's Recently Played; it defaults to `true`.
- MusicKit handles Now Playing and remote commands automatically. Do not publish
  a competing Platterhead Now Playing session for MusicKit items.
- iOS 27's new `NowPlaying` framework is a separate opportunity for
  Platterhead's existing engine; it is not MusicKit playback.

## Authorization, tokens, subscription, and offline

### Authorization

- Add `NSAppleMusicUsageDescription` with a clear purpose string.
- Request permission with `MusicAuthorization.request()` at a user-initiated
  point. `MusicAuthorization.currentStatus` returns `notDetermined`, `denied`,
  `restricted`, or `authorized`.
- Handle denied/restricted with a Settings deep link and no prompt loops.

### Developer token and Music User Token

**Apple platforms, recommended path:** enable the **MusicKit App Service** for
an explicit App ID whose bundle identifier matches the app. MusicKit then
generates the developer token automatically; no private key or token server is
needed.

**Manual/server path:** create a MusicKit private key (`.p8`) in the developer
portal and sign a JWT with `alg: ES256`, `kid`, `iss` (Team ID), `iat`, and
`exp` (no more than 15,777,000 seconds, about 6 months). Never embed the `.p8`
in the app. Apple Music rejects unsigned or non-ES256 tokens with 401;
excessive requests get 429.

**Music User Token:** required for personalized endpoints such as
`/v1/me/library`. MusicKit obtains and attaches it automatically on Apple
platforms; a server must receive the token and send `Music-User-Token`.

**Entitlement/provisioning note:** Apple documents the MusicKit App Service as
a runtime service associated with the bundle ID, not a separately reviewed
entitlement. Enable the capability in Xcode and verify the signed profile
contains it; a **[Community]** 2026 report describes profiles missing it despite
the portal checkbox.

### Subscription detection

`MusicSubscription.current` and `subscriptionUpdates` expose:

| Property | Meaning | Use |
|---|---|---|
| `canPlayCatalogContent` | User can play Apple Music catalog content | Gate catalog play buttons, not library play |
| `canBecomeSubscriber` | User is eligible to subscribe | Show `MusicSubscriptionOffer` |
| `hasCloudLibraryEnabled` | User has iCloud Music Library enabled | Show/refresh cloud-library features |

Do not gate **all** Apple Music UI on `canPlayCatalogContent`. A user with only
purchased/synced music has `canPlayCatalogContent == false` but can still play
their library. Gate catalog playback separately.

### Offline and downloads

- **Browsing:** `MusicLibraryRequest` on iOS reads the on-device library and
  supports offline browsing.
- **Filtering:** `includeOnlyDownloadedContent = true` restricts results to
  downloaded items.
- **Playback:** downloaded Apple Music items are expected to play offline
  through `ApplicationMusicPlayer`, but Apple does not document a per-item
  guarantee. Device-test downloaded, purchased, synced, and uploaded cases.
- **No download API:** MusicKit cannot download Apple Music content. Do not write
  Apple Music items into Platterhead's cache or `Asset` table.

### Storefront and availability

Catalog IDs differ by storefront; explicit/clean equivalents exist. Use
`MusicDataRequest.currentCountryCode` and, on iOS 27, `findEquivalents` in
catalog resource requests. Handle “resource not available in this storefront”
gracefully.

## App Review, entitlement, and privacy constraints

### App Review Guideline 4.5.2 — Apple Music

Key requirements:

- MusicKit on iOS lets users play Apple Music and their local library natively.
- Users must initiate Apple Music stream playback and be able to use standard
  play/pause/skip controls.
- The app may not require payment or indirectly monetize access to Apple Music
  (IAP, advertising, requesting user info, etc.).
- Do not download, upload, or enable sharing of music files sourced from
  MusicKit except as explicitly permitted.
- Cover art and metadata may only be used in connection with music playback or
  playlists, not in marketing/advertising without rights-holder authorization.
- Apps that access Apple Music user data must disclose it in the purpose string;
  the data may not be shared with third parties except to support/improve the
  app, and may not identify users/devices or target advertising.

Practical implications:

- **No paywall around Apple Music.** Platterhead currently has no gated Pro
  features, only an optional consumable support IAP; keep Apple Music outside
  any future supporter/Pro gate.
- **No ads tied to Apple Music access.**
- **No “sign in to Platterhead” requirement** to use Apple Music.
- **Users must initiate playback.**
- **Standard controls must work.**
- **Full songs, not previews,** if using MusicKit playback.
- **No downloading, caching, converting, exporting, or sharing** Apple Music
  audio.
- **Do not use Apple Music artwork/metadata in a standalone catalog browser**
  unrelated to playback or playlist management.

### Developer Program License Agreement — MusicKit

The ADPLA adds contract terms:

- Do not call MusicKit APIs for purposes unrelated to facilitating access to the
  user's Apple Music subscription.
- Do not require payment or indirectly monetize Apple Music access.
- If offering MusicKit playback, full songs must be enabled, playback must be
  user-initiated, and standard media controls must work.
- Do not download, upload, modify, or synchronize MusicKit content unless Apple
  permits it.
- Play MusicKit content only as rendered by MusicKit APIs; artwork and
  music-related text may not be used separately from playback or playlist
  management.

This is stricter than many developers assume. A pure “search Apple Music and
show artwork” screen is risky unless tied to playback or playlist management.
Mixing Apple Music audio with local audio/video could be characterized as
synchronization; avoid cross-engine mixing. Applying EQ or other processing is
not technically possible and the “modify” language reinforces that it is not
permitted. Do not persist Apple Music metadata into Platterhead's library and
then use it for unrelated discovery, recommendations, or marketing.

### Apple Music Identity Guidelines

If Platterhead uses the Apple Music name, badge, lockup, or icon:

- use only Apple-provided badge/lockup artwork,
- link to Apple Music wherever a badge/lockup is used online,
- do not imply Apple sponsorship or endorsement,
- use correct “Apple Music” typesetting and credit line where legal copy
  appears.

### Privacy

- `NSAppleMusicUsageDescription` is mandatory; explain access to the music
  library, playlists, and favorites if applicable.
- If Apple Music data is processed only on device, it is not “collected” under
  Apple's privacy definition. If Platterhead sends it to a backend or to
  Last.fm/ListenBrainz, declare the relevant data types — likely **Product
  Interaction** and/or **Other User Content** — and purpose.
- App Review 4.5.2(iii) restricts sharing Apple Music user data with third
  parties. Platterhead has optional Last.fm/ListenBrainz scrobbling; **do not
  scrobble Apple Music playback without legal review**, or disable scrobbling
  for Apple Music in the MVP. This is a real risk, not just a privacy-label
  issue.
- Do not use Apple Music data to identify users/devices or target advertising.

## Recommendation matrix

| Option | What the user gets | Relevant APIs | Fits Platterhead's engine/EQ/crossfade? | Compliance risk | Effort | Verdict |
|---|---|---|---:|---|---:|---|
| **A. Connection + subscription status + “Open in Apple Music” links** | Apple Music status, upsell, catalog links; no playback | `MusicAuthorization`, `MusicSubscription`, `MusicSubscriptionOffer`, `Song.url` | N/A | Low | XS (0.5–1 day) | **Do first** |
| **B. iOS 27 Music Picker + `ApplicationMusicPlayer`** | Real playback of library, purchases, synced/downloaded items, and catalog (with subscription) using Apple's picker | `.musicPicker`, `ApplicationMusicPlayer` | No — separate engine | Medium | S (3–5 days) | **Recommended MVP** |
| **C. Custom Apple Music browse + `ApplicationMusicPlayer`** | Branded library/catalog browse and playback | `MusicLibraryRequest`, `MusicCatalogSearchRequest`, `ApplicationMusicPlayer` | No — separate engine | Medium | M (1–2 weeks) | Good phase 2 if B validates |
| **D. Catalog search + 30-second previews + link-out** | Discovery/preview only; no full playback | iTunes Search API / `Song.previewAssets` + `AVPlayer` + Apple Music link | Previews can use Platterhead's player, but no full songs | Low–Medium | S (2–4 days) | Good if full playback is not the goal |
| **E. Import Music app local DRM-free files into Platterhead** | Local files from Music app in Platterhead's engine | MediaPlayer (`MPMediaQuery`, `assetURL`), not MusicKit | Yes, for DRM-free files only | Medium | M (1–2 weeks) | Optional; avoid copying/exporting |
| **F. Unified queue + EQ + crossfade for Apple Music** | Seamless Platterhead experience across all sources | None — MusicKit exposes no audio | **No** | High/impossible | XL | **Not feasible** |
| **G. Download Apple Music for offline / analyze audio** | Offline/analysis of Apple Music | None | No | Prohibited | — | **Do not build** |
| **H. Apple Music playback on Watch** | Apple Music in Watch app | None — no MusicKit player on watchOS | No | — | — | **Not feasible** |

Interpretation:

- **A** is the cheapest compliant integration, but gives no playback.
- **B** is the smallest path that actually satisfies “let users access their
  Apple Music.” The iOS 27 Music Picker already provides catalog + library
  selection and handles the no-subscription case by showing only the library.
  It avoids building a custom catalog browser and reduces metadata-use risk.
- **C** is the best long-term experience if the owner wants Apple Music browsing
  inside Platterhead's design, but it is more UI, more metadata exposure, and
  more App Review surface.
- **D** is a reasonable fallback if full playback is not required; use the
  iTunes Search API for public catalog search/previews/link-out rather than
  MusicKit catalog metadata for a standalone browser. It still must follow the
  “link to Apple Music” preview rule.
- **E** is only for local DRM-free files and risks duplicating Platterhead's
  existing local import.
- **F/G/H** are not viable.

## Suggested MVP

### Phase 0 — Connect and disclose (small, low risk)

Add an “Apple Music” row in Settings or the source picker:

- “Connect Apple Music” button → `MusicAuthorization.request()`.
- Show authorization status and subscription status.
- If `canBecomeSubscriber`, show `MusicSubscriptionOffer`.
- If authorized but `canPlayCatalogContent == false`, show honest copy: “Your
  purchased and synced music is available. Apple Music catalog playback needs a
  subscription.”
- Provide “Open Apple Music” links for catalog items.
- Add `NSAppleMusicUsageDescription`, MusicKit App Service, and capability.

**Do not** add playback or library persistence in this phase.

### Phase 1 — Native Apple Music playback mode (recommended MVP)

- Add a separate **Apple Music** screen/tab, not a `SourceKind`.
- Use the iOS 27 **Music Picker** (`.musicPicker(isPresented:selection:)`) to
  select songs/albums/playlists. It surfaces catalog + library and shows only
  library content when there is no subscription.
- Play the selection through `ApplicationMusicPlayer`:

  ```swift
  let player = ApplicationMusicPlayer.shared
  player.queue = ApplicationMusicPlayer.Queue(for: songs)
  try await player.prepareToPlay()
  try await player.play()
  ```

- Observe `player.state.playbackStatus`, `player.queue.currentEntry`, and
  handle `playbackStatus` changes.
- Use `skipToNextEntry()`, `skipToPreviousEntry()`, and `pause()`.
- Before starting Apple Music: pause Platterhead's `AudioPlayer`, preserve its
  queue/position, and mark Apple Music as the active engine.
- Before resuming Platterhead: pause `ApplicationMusicPlayer`, restore the local
  queue, and mark local as active.
- While Apple Music is active: let MusicKit own Now Playing and remote commands;
  do not publish competing `MPNowPlayingInfoCenter` metadata.
- Do not offer download, EQ, crossfade, analysis, scrobbling, or “Add to
  Platterhead library” for Apple Music items.

### Phase 2 — Optional custom browse

Only after Phase 1 passes device QA and App Review:

- `MusicLibraryRequest<Song/Album/Playlist>` for library sections, with
  `includeOnlyDownloadedContent` as a filter.
- `MusicCatalogSearchRequest` for catalog search.
- Album/playlist detail views using MusicKit models.
- “Open in Apple Music” for catalog links.
- `findEquivalents` for storefront/clean equivalents.
- No persistence of MusicKit items; keep models ephemeral.

### Explicit non-goals for the MVP

> Historical MVP boundaries. The unified design intentionally reverses the
> first two items: Apple Music uses a hidden `SourceKind.appleMusic` /
> `AssetKind.appleMusic` row so the ordinary queue and explicit playlists can
> mix it with Tonearm content. It still cannot use Platterhead's EQ, crossfade,
> ReplayGain, analysis, downloads, Watch transfer, or CarPlay collections.

- ~~No `SourceKind.appleMusic`, no `AssetKind.musicKit`, no `LibraryStore`
  rows.~~ Superseded: hidden identifying rows are required for unified
  queue/playlist persistence.
- ~~No Apple Music items in Platterhead's queue/EQ/crossfade engine.~~
  Superseded for the queue: the queue contains them, but playback routes to
  MusicKit and the EQ/crossfade engine never processes them.
- No Apple Music downloads or offline cache.
- No Apple Music audio analysis.
- No Last.fm/ListenBrainz scrobbling of Apple Music playback without legal
  review.
- No Watch playback via MusicKit.
- No purchase-history browser or buying flow.

### Acceptance criteria

- A purchased or computer-synced library item plays without an Apple Music
  subscription (device test).
- A catalog item plays with an active subscription.
- With no subscription, catalog play is disabled and the subscription offer is
  available; library playback still works.
- Music Picker shows only library content when there is no subscription.
- Starting Apple Music pauses Platterhead's local player and preserves its
  queue/position; switching back resumes correctly.
- Lock Screen/Control Center show correct metadata and play/pause/skip for the
  active engine.
- CarPlay behavior is tested; if the `CPNowPlayingTemplate` issue is
  reproducible, Apple Music mode is hidden in CarPlay for the MVP.
- No Apple Music item is written to `LibraryStore`, `Asset`, or Platterhead's
  cache.
- Denied/restricted authorization, expired subscription, signed-out Apple Music,
  offline non-downloaded item, and unavailable storefront item all show useful
  errors.
- Watch app either hides Apple Music or says “Apple Music playback is available
  on iPhone.”

## Implementation risks

| Risk | Why it matters | Mitigation |
|---|---|---|
| **Two Now Playing clients / CarPlay** | MusicKit publishes its own Now Playing; Platterhead publishes another; **[Community]** reports `CPNowPlayingTemplate` can stick to the wrong client on iOS 27 | Single playback coordinator; disable custom Now Playing/remote handlers while MusicKit is active; test CarPlay early; hide Apple Music in CarPlay if broken |
| **Audio-session conflicts** | Two engines can fight over route/interruptions | One active engine; `.playback`; pause before switch; handle interruptions and route changes |
| **No EQ/crossfade/analysis** | MusicKit exposes no PCM/asset URL | Product copy: Apple Music mode is standard playback; do not promise Platterhead DSP features |
| **No app volume** | `MusicPlayer` has no volume property; `MPVolumeView` reportedly does not work with `ApplicationMusicPlayer` **[Community]** | Use system volume; hide app volume slider for Apple Music |
| **Downloads/offline** | No download API; downloaded playback not guaranteed per item | Hide “Make Offline”; use `includeOnlyDownloadedContent` only as a filter; test offline; show errors |
| **Metadata persistence** | ADPLA restricts using artwork/metadata separately from playback/playlists | Keep Apple Music models ephemeral; do not write to `LibraryStore`; no export |
| **Scrobbling/privacy** | 4.5.2(iii) restricts sharing Apple Music user data; Platterhead has Last.fm/ListenBrainz | Disable scrobbling for Apple Music in MVP; legal review before enabling |
| **Monetization** | 4.5.2/ADPLA prohibit payment or indirect monetization of Apple Music access | Keep Apple Music outside support/Pro gates; no ads tied to it |
| **App Review metadata use** | A standalone catalog browser may violate “art/metadata only with playback or playlists” | Tie catalog UI to playback or link-out; prefer Music Picker for MVP |
| **Token/provisioning** | Automatic token requires correct App ID/MusicKit service; profiles can omit entitlement | Explicit App ID, Xcode capability, verify signed profile in CI; manual token fallback |
| **Storefront/region** | Catalog IDs and availability differ | Use current country code; `findEquivalents`; handle unavailable/clean equivalents |
| **Subscription/account changes** | Expiry, sign-out, family changes | Observe `subscriptionUpdates`; re-check authorization; handle errors |
| **Queue mixing** | Historical **[Community]** reports of library + catalog queue items stopping | Keep queue sources separate; rebuild/validate; test mixed queues if used |
| **Performance** | Large libraries and macOS library requests can be slow | Paginate; limit; async; in-memory cache only |
| **Watch** | No MusicKit player on watchOS | iPhone-only Apple Music; Watch keeps local playback |
| **Swift 6 concurrency** | MusicKit observable classes/async sequences need main-actor discipline | Wrap in a `@MainActor` service; avoid sending MusicKit types across actors |
| **Simulator** | Apple's MusicKit sample says it does not work in the simulator | Device QA for playback; unit-test gating/coordinator with mocks |
| **Service fragility** | **[Community]** report: Music app “What's New” onboarding can break third-party MusicKit playback until the Music app is opened | Graceful error with “Open Music app” guidance |

## What is not feasible

Do not plan these:

- Playing Apple Music catalog or downloaded subscription tracks in Platterhead's
  `AVPlayer`.
- Applying Platterhead EQ, ReplayGain, audio tap, BPM/key analysis,
  fingerprinting, or custom crossfade curves to Apple Music.
- A single seamless queue containing local files and Apple Music tracks with
  crossfades.
- Downloading, caching, exporting, converting, or sharing Apple Music audio.
- Importing MusicKit items into `Track`/`Album`/`Asset` as first-class library
  rows.
- Browsing the user's complete iTunes purchase history or buying music.
- Seeing arbitrary local files outside the Music app library.
- Apple Music playback in the watchOS app via MusicKit.
- Custom Now Playing metadata or app-level volume while
  `ApplicationMusicPlayer` is active.
- Using MusicKit playback for 30-second previews — the ADPLA says full songs
  must be enabled if you offer MusicKit playback. Use the iTunes Search API
  preview/link-out path instead if previews are the goal.

## Sources

### Official Apple documentation

- [MusicKit](https://developer.apple.com/documentation/musickit)
- [ApplicationMusicPlayer](https://developer.apple.com/documentation/musickit/applicationmusicplayer)
- [SystemMusicPlayer](https://developer.apple.com/documentation/musickit/systemmusicplayer)
- [MusicPlayer](https://developer.apple.com/documentation/musickit/musicplayer)
- [MusicPlayer.Transition](https://developer.apple.com/documentation/musickit/musicplayer/transition)
- [MusicLibrary](https://developer.apple.com/documentation/musickit/musiclibrary)
- [MusicLibraryRequest](https://developer.apple.com/documentation/musickit/musiclibraryrequest)
- [MusicLibraryRequest.includeOnlyDownloadedContent](https://developer.apple.com/documentation/musickit/musiclibraryrequest/includeonlydownloadedcontent)
- [MusicSubscription](https://developer.apple.com/documentation/musickit/musicsubscription)
- [MusicSubscription.canPlayCatalogContent](https://developer.apple.com/documentation/musickit/musicsubscription/canplaycatalogcontent)
- [MusicSubscription.canBecomeSubscriber](https://developer.apple.com/documentation/musickit/musicsubscription/canbecomesubscriber)
- [MusicSubscription.hasCloudLibraryEnabled](https://developer.apple.com/documentation/musickit/musicsubscription/hascloudlibraryenabled)
- [MusicAuthorization](https://developer.apple.com/documentation/musickit/musicauthorization)
- [MusicSubscriptionOffer](https://developer.apple.com/documentation/musickit/musicsubscriptionoffer)
- [PlayParameters](https://developer.apple.com/documentation/musickit/playparameters)
- [PickableMusicItem (Music Picker)](https://developer.apple.com/documentation/musickit/pickablemusicitem)
- [Integrating MusicKit into your app](https://developer.apple.com/documentation/musickit/integrating-musickit-into-your-app)
- [Using automatic developer token generation](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api)
- [Using MusicKit to integrate with Apple Music](https://developer.apple.com/documentation/musickit/using-musickit-to-integrate-with-apple-music)
- [Apple Music API](https://developer.apple.com/documentation/applemusicapi)
- [Generating developer tokens](https://developer.apple.com/documentation/applemusicapi/generating-developer-tokens)
- [User authentication for MusicKit](https://developer.apple.com/documentation/applemusicapi/user-authentication-for-musickit)
- [LibrarySongs attributes (`playParams`)](https://developer.apple.com/documentation/applemusicapi/librarysongs/attributes-data.dictionary)
- [`NSAppleMusicUsageDescription`](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapplemusicusagedescription)
- [MPMusicPlayerController](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller)
- [MPMediaItem.assetURL](https://developer.apple.com/documentation/mediaplayer/mpmediaitem/asseturl)
- [MPMediaItem.hasProtectedAsset](https://developer.apple.com/documentation/mediaplayer/mpmediaitem/hasprotectedasset)
- [MPMediaItem.isCloudItem](https://developer.apple.com/documentation/mediaplayer/mpmediaitem/isclouditem)

### Apple WWDC sessions

- [WWDC26 session 254 — Integrate MusicKit into your app](https://developer.apple.com/videos/play/wwdc2026/254/)
- [WWDC26 session 312 — Meet the Now Playing framework](https://developer.apple.com/videos/play/wwdc2026/312/)
- [WWDC22 session 110347 — Explore more content with MusicKit](https://developer.apple.com/videos/play/wwdc2022/110347/)
- [WWDC21 session 10294 — Meet MusicKit for Swift](https://developer.apple.com/videos/play/wwdc2021/10294/)

### Apple policies

- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) — especially 4.5.2, 5.2.3, 5.2.5
- [Apple Developer Program License Agreement](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) — MusicKit section
- [Apple Music Identity Guidelines](https://marketing.services.apple/apple-music-identity-guidelines)
- [App privacy details](https://developer.apple.com/app-store/app-privacy-details/)

### Community reports (not Apple documentation)

- [Forum 851990 — MusicKit reads computer-synced albums/tracks](https://developer.apple.com/forums/thread/851990)
- [Forum 851981 — some personal library songs fail in MusicKit](https://developer.apple.com/forums/thread/851981)
- [Forum 847151 — two Now Playing clients with ApplicationMusicPlayer on iOS 27](https://developer.apple.com/forums/thread/847151)
- [Forum 843627 — ApplicationMusicPlayer crossfade/DJ limitations](https://developer.apple.com/forums/thread/843627)
- [Forum 862682 — crossfade behavior and dual-deck limits](https://developer.apple.com/forums/thread/862682)
- [Forum 854096 — supported path for two-deck Apple Music DJ playback](https://developer.apple.com/forums/thread/854096)
- [Forum 711209 — library + catalog queue mixing issue](https://developer.apple.com/forums/thread/711209)
- [Forum 825433 — MusicKit playback broken after Music app “What's New” screen](https://developer.apple.com/forums/thread/825433)
- [Forum 815604 — MusicKit entitlement missing from Ad Hoc profile](https://developer.apple.com/forums/thread/815604)
- [Music Assistant discussion 6653 — iTunes purchases in library and playback](https://github.com/orgs/music-assistant/discussions/6653)

## Recommendation

Treat Apple Music as a separate, optional playback provider, not as a new
`SourceKind` or `Asset` type. Start with connection/status/link-out, then ship
the iOS 27 Music Picker + `ApplicationMusicPlayer` MVP. Keep Platterhead's
local/remote library on its existing `AVPlayer` engine so EQ, crossfade,
ReplayGain, analysis, offline files, Watch playback, and the current queue model
remain intact. Do not attempt to route Apple Music through Platterhead's audio
engine, download it, analyze it, or merge it into `LibraryStore`.
