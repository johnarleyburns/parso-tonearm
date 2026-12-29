# Platterhead

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="https://johnarleyburns.github.io/parso-tonearm/assets/iphone-light-listen.webp">
    <img src="https://johnarleyburns.github.io/parso-tonearm/assets/iphone-dark-listen.webp" width="30%" alt="Listen: continue your queue and see your most played songs">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="https://johnarleyburns.github.io/parso-tonearm/assets/iphone-light-now-playing.webp">
    <img src="https://johnarleyburns.github.io/parso-tonearm/assets/iphone-dark-now-playing.webp" width="30%" alt="Now Playing: artwork, controls and the queue">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="https://johnarleyburns.github.io/parso-tonearm/assets/iphone-light-find.webp">
    <img src="https://johnarleyburns.github.io/parso-tonearm/assets/iphone-dark-find.webp" width="30%" alt="Find: one search across your music">
  </picture>
</p>

[![iOS Build & TestFlight](https://github.com/johnarleyburns/parso-tonearm/actions/workflows/ios.yml/badge.svg)](https://github.com/johnarleyburns/parso-tonearm/actions/workflows/ios.yml)

**App Store:** <https://apps.apple.com/us/app/platterhead/id6787837058>

Platterhead is a privacy-first music player for people who own their music.

Local files, referenced in place — never copied, never uploaded. Plus archive.org audio:
public items, lists, collections and favorites, and private lists, streamed from links you
connect. Optional Find modes add Apple Podcasts catalog discovery and Apple Music playback
inside the app. No account. No ads. No telemetry. Platterhead never phones home; it talks
only to services you explicitly connect.

**FLAC · Opus · ALAC · MP3 · AAC · WAV/AIFF · gapless · 10-band EQ · ReplayGain**

Streamed audio is cached transparently as you listen, so music you've played is simply
there when you're offline. You can also download tracks for offline library copies and Apple Watch playback.

---

## Platterhead is free

Everything about listening, organizing, analyzing, searching, playlist building, and
Keep Playing is included. There is no Platterhead account, subscription, feature paywall, or
telemetry.

If Platterhead is useful to you, Settings includes an optional one-time contribution to
development. It unlocks nothing; it simply adds a Supporter badge as a thank-you.

### Everything, free

All formats (FLAC, Opus, ALAC, MP3, AAC, WAV/AIFF) · gapless · 10-band EQ · ReplayGain ·
parametric EQ · crossfeed · convolution · bit-perfect output · crossfade ·
unlimited cache, any size · any prefetch depth · folder watch · full Music
browse by artist, album and genre · queue and playlist editing · local import · offline downloads ·
widgets, Shortcuts, share extension · listening stats · Keep Playing ·
**all 12 remote-library providers (archive.org, Dropbox, Google Drive, OneDrive, pCloud, Box,
Subsonic/Navidrome, WebDAV, Jellyfin, Emby, Plex and Jamendo genre libraries)** ·
Find pills for Jamendo, Radio & Talk, Classical, curated archive.org collections, Podcasts and
Apple Music · BPM/key/energy analysis · zero telemetry, no account.

Apple Music is optional. Catalog playback requires an active Apple Music subscription and a
connection, purchased from Apple; it is not sold or bundled by Platterhead. Podcasts, local
playback and every other Platterhead feature work without it.

## Keep Playing

Keep Playing extends the queue when it is about to run out. It looks up to 10 tracks ahead and refills as the queue drains by building a strict Sound Index chain, one item at a time:

1. An item is in the **Sound Index** when its current musical analysis has a usable positive BPM and a Camelot key. Matching normalizes stored keys (trimmed and uppercased).
2. For the last queued item **N**, if N is in the Sound Index, compute the set **S** of every unused Sound Index track whose BPM is within **±8%** of N's BPM and whose Camelot key is compatible with N's key. Compatible keys are the same key, the same letter with the wheel number ±1 modulo 12 (12 wraps to 1), or the same number with the other letter — for `2A`, only `1A`, `3A`, `2B`, or `2A`. Exact BPM never overrides an incompatible key.
3. When S contains multiple valid candidates, choose one **uniformly at random**. That chosen track becomes **N + 1** in the queue and is the anchor for choosing N + 2. Continue this one-by-one chain (N + 1 → N + 2 → …) until the desired queue length is reached or S is empty.
4. If N is not in the Sound Index (for example an unindexed import, a remote row, or Apple Music), there is no transition to verify for N. The first appended row is a random unused Sound Index track that can start a strict chain (it has at least one valid successor); the next row is a random strict match of that seed, and every later row matches the one before it. So even when the now-playing track has no Sound Index row, the first indexed generated item still anchors the second as a real match.
5. Tracks already in the live queue, this session's play history, durable “never recommend” exclusions, and rows already chosen for this extension are never candidates.
6. If no strict candidate exists, Keep Playing never substitutes an incompatible “nearest” or exact-BPM track. The chain stops; when no analysed continuation can be produced at all, the visible shuffle fallback runs and stays labelled `Shuffled · no match`. The player appends a mix chain in provider order and never lets fallback artist/album diversification reorder it.

Every auto-added row has a “Why this track?” explanation; the regular crossfade is the only track-to-track transition.

## Find

Find is the discovery surface. Its pill rail starts with Jamendo, Radio & Talk, Classical,
and the curated archive.org collections, then ends with Podcasts and Apple Music, matching
My Music's scope rail. It is also the app's one search, and a
name can be combined with the Sound Index's BPM, key and energy. Name search stays unified across the local catalog and connected
Subsonic, Jellyfin, Emby, Plex, Box, Dropbox and OneDrive libraries. Songs in other remote
libraries are searchable once added to My Music.

Box, Dropbox and OneDrive are matched by file and folder name, so an artist's folder is found and
can be opened or added whole. Adding cloud songs to My Music also reads the artist, album and title
from the files, and from then on they are found by those too.

### Apple Podcasts

The **Podcasts** pill searches Apple's public podcast catalog through the iTunes Search API.
Playback uses the publisher's public RSS audio enclosure through Tonearm's existing
remote-audio path, so there is no Apple-hosted stream and no Apple account. Episodes persist
under a `.podcast` source and reuse the normal remote-track paths: downloads, queueing,
listening history, favorites, CarPlay and Apple Watch transfer.

Limitations: the catalog lookup returns the latest available episodes only (up to about 200),
not a guaranteed complete archive. Platterhead does not read or sync an Apple Podcasts
account, library, follows or history, cannot play subscriber-only/DRM or video episodes, and
uses a generic "Podcasts" label rather than Apple's icon. There is no Apple sponsorship or
endorsement.

### Apple Music

The **Apple Music** pill is an inline MusicKit browser. It immediately lists the user's Apple
Music songs, albums and artists. Tapping a row opens the same Listen-style detail sheet used
everywhere else in Find: artwork, title, artist, duration, source, and Play Now, Play Next, Add
to Queue, or Dismiss. Nothing starts playing until one of those buttons is chosen, and there are
no **+** controls in Find. Apple Music can mix with local, archive.org, podcast, Jamendo and
remote-library music in the same queue and explicit playlists. The queue owner stays
`AudioPlayer`: it routes the current row to MusicKit's `ApplicationMusicPlayer` when the row is
Apple Music and to Platterhead's `AVPlayer` stack otherwise. The standard miniplayer, Now Playing
screen and Up Next list are used for both engines, and mixed queues/playlists survive relaunches
through the normal queue snapshot and playlist-item rows. Apple Music artwork is remembered in
`asset.persistedArtworkURL`; if MusicKit omits a cover, Now Playing and the miniplayer fall back
to an artist/album/title iTunes lookup instead of showing a blank tile.

Find keeps the browser minimal: a single "Your Apple Music Library" heading with an info button
for subscription state, limitations and attribution. Apple Music has no separate overflow menu
or add-to-playlist sheet there; choose Play Now, Play Next or Add to Queue in the detail sheet,
then use the standard Now Playing add-to-playlist action later.

Only identifying metadata is stored: title, artist, album, artwork URL, duration and the Apple
Music IDs needed to re-resolve playback. Nothing is written back to the user's Apple Music
library. Purchased music and downloads are checked against the user's library before catalog
resolution, so they can play without a catalog subscription. If a stored track was removed or a
subscription lapsed, playback stops with an explicit alert instead of silently skipping. Because
MusicKit does not expose the audio file, Platterhead cannot analyze Apple Music tracks for
BPM/key/energy, apply its EQ, crossfade or ReplayGain, cache them for offline use, download them,
transfer them to Apple Watch, or include them in CarPlay collections, widgets, Siri queues, Mixes
or Keep Playing. Apple Music is optional and is not required for any other feature.

## TestFlight and human QA

The release system reconciles accepted uploads with App Store Connect on a
schedule. `testflight-uploaded` means Apple accepted the archive;
`testflight-processing` means it is not ready; `ready-for-qa` means the exact
version/build is processed (`VALID`). `testflight-distribution-confirmed` is
extra tester-group evidence. `testflight-access-unverified` does not mean the
build cannot be installed—it only records an unavailable or empty group query.
Testers should install the exact build named in the issue's **TestFlight
availability** comment, run its checklist, then record device, OS, build, and
pass/fail on the issue. Only the human owner closes issues.

## CarPlay

CarPlay is included. The app ID has the CarPlay Playable Content capability enabled and the
archive ships the `com.apple.developer.carplay-audio` entitlement. CarPlay is optional; the
core player works without it.

## Remote library connectors

Remote libraries are free, but they still follow Platterhead's privacy rule: Platterhead
talks only to services you explicitly connect, stores credentials in Keychain, and never
routes your music through a Platterhead server.

| Connector | Tier | Sign-in | Setup |
| --- | --- | --- | --- |
| archive.org (public lists, items, collections) | Guided | URL only | Paste an item, list, favorites, or collection URL to stream. |
| archive.org (private lists) | Guided | URL + username/password | Enter the private list URL and archive.org credentials. |
| Dropbox | Guided | OAuth + PKCE | Sign in, approve read-only file access, browse folders. |
| Google Drive | Guided | OAuth + Google Picker | Requests only `drive.file`; the user picks the exact audio files Platterhead may read. No folder-wide access and no CASA restricted-scope review. |
| OneDrive | Guided | OAuth + PKCE | Sign in with Microsoft `Files.Read`, browse folders. |
| pCloud | Guided | OAuth | Sign in, then Platterhead uses the correct pCloud API host. |
| Box | Guided | OAuth | Sign in, approve access, browse folders. Box asks for read and write access because it requires both for downloads; Platterhead only reads. |
| Subsonic/Navidrome | Guided | URL + username/password | Enter your server URL and account credentials. Also reaches Ampache (use its API key as the password) and Funkwhale (use its separate Subsonic password) through the same Subsonic-compatible API. |
| WebDAV | Guided | URL + username/password | Use a WebDAV endpoint for Nextcloud, ownCloud, rclone, or a NAS. |
| Jellyfin | Guided | URL + username/password | Enter the Jellyfin URL and an account with music-library access. |
| Emby | Guided | URL + username/password | Enter the Emby URL and an account with music-library access. |
| Jamendo genre libraries | Guided | none | Pick a genre (free, Creative-Commons music); each becomes its own library. Requires a Jamendo application `client_id` in `TONEARM_JAMENDO_CLIENT_ID`. |
| Plex | Advanced | URL + Plex token | Enter the direct Plex server URL and account token. |

Cloud OAuth credentials live in the untracked `Config/Secrets.xcconfig` (copy
`Config/Secrets.example.xcconfig`); `make project` compiles them into
`Sources/Features/Ingest/GeneratedOAuthCredentials.swift`. Configure these keys before using
the production sign-in buttons:

- `TONEARM_DROPBOX_CLIENT_ID`
- `TONEARM_GOOGLE_DRIVE_PICKER_CLIENT_ID` — the `drive.file` Google Picker client used by the Google Drive connector.
- `TONEARM_ONEDRIVE_CLIENT_ID`
- `TONEARM_PCLOUD_CLIENT_ID`
- `TONEARM_PCLOUD_CLIENT_SECRET` when your pCloud app requires it
- `TONEARM_BOX_CLIENT_ID` and `TONEARM_BOX_CLIENT_SECRET` — Box's OAuth token endpoint has no PKCE support, so a client secret is required (confidential client), same as pCloud.
- `TONEARM_JAMENDO_CLIENT_ID` — the Jamendo application credential (register at devportal.jamendo.com); it is an application key, not a user login.

Register the `tonearm://oauth/<provider>` redirect for Dropbox, OneDrive, pCloud, and Box
(where `<provider>` is `dropbox`, `oneDrive`, `pCloud`, or `box`).
**Google Drive is a special case**: Google's
"iOS" OAuth client type has no free-text redirect-URI field — it ties the redirect to a
reversed-client-ID custom scheme instead. Create the credential as type **iOS** with Bundle ID
`guru.parso.tonearm`, then derive the scheme from the resulting Client ID by stripping
`.apps.googleusercontent.com` and prepending `com.googleusercontent.apps.` (e.g. client ID
`12345-abc.apps.googleusercontent.com` → `com.googleusercontent.apps.12345-abc`). **This derived
value is not an xcconfig build setting** — hardcode it directly in both project.yml's
`CFBundleURLTypes` entry for `guru.parso.tonearm.google-oauth` and
`OAuthClientConfiguration.swift`'s `googleDriveReversedClientID` constant, and keep the two in
sync. Xcode's Info.plist `$(VAR)` build-setting substitution silently collapses to a
1-character garbage value for a string nested this deep (array > dict > array > string) —
confirmed against real archived TestFlight builds (#808/#809) — so it can't be sourced from an
xcconfig variable the way the other three providers' client IDs are.

**Google Drive:** the connector uses its own OAuth client and reversed redirect
scheme (`TONEARM_GOOGLE_DRIVE_PICKER_CLIENT_ID`) and requests only
`https://www.googleapis.com/auth/drive.file` plus Google Picker
(`trigger_onepick=true`). Enable the **Google Drive API** and **Google Picker API**
in that project and add only `drive.file` to Data Access. The user must select
files, not a folder: `drive.file` does not grant a selected folder's children. See
`docs/google-drive.md` for the console checklist and the
iOS redirect caveat.

Each provider's app-review form asks for a **Privacy Policy URL**:
<https://johnarleyburns.github.io/parso-tonearm/privacy.html> (published from this repo's
`gh-pages` branch). The app homepage is
<https://johnarleyburns.github.io/parso-tonearm/> and the Terms of Service are at
<https://johnarleyburns.github.io/parso-tonearm/terms.html>.

**OAuth production status:** Google Drive uses the non-sensitive `drive.file`
scope with Google Picker, so it does not require restricted-scope verification or
CASA. Dropbox's standard production review starts at 50 linked users; until its
production or early review is granted, only accounts explicitly allowlisted in
the Dropbox developer console can sign in. OneDrive, pCloud and Box have no
equivalent app-review gate (Box enterprise-wide enablement is decided per
organization). This does not affect local files, archive.org, Jamendo,
Subsonic/Navidrome, WebDAV, Jellyfin, Emby or Plex. The app remains fully usable
without any cloud-drive connection, and the App Review notes disclose this status.
See [`docs/app-store-submission-manual.md`](docs/app-store-submission-manual.md) and
[`docs/oauth-production-approval.md`](docs/oauth-production-approval.md) for the
per-provider pre-launch path.

All remote-library providers are optional. The complete list is archive.org, Jamendo genre
libraries, Dropbox, Google Drive, OneDrive, pCloud,
Box, Subsonic/Navidrome, WebDAV, Jellyfin, Emby and Plex. The same list is published in the privacy policy as
optional remote libraries.

Integration tests use a local fake server instead of real provider credentials:

```sh
make test-integration
```

That target starts `docker-compose.remote-test.yml`, sets
`TONEARM_REMOTE_INTEGRATION_BASE_URL`, runs `RemoteIntegrationTests`, and tears the server
down.

## Languages

Platterhead ships in seven languages: English, Deutsch, Español, Français, 日本語, Português (Brasil) and 简体中文. It follows the iPhone's language; to pick a language just for Platterhead, open Settings → Apps → Platterhead → Language. Settings → About → Language lists every language in the build and links there.

The iPhone app, Apple Watch app, widgets, Share extension, CarPlay, Siri and App Shortcuts phrases, the sound-index status, and the system permission prompts all have translated catalogs. Counts use each language's own plural rules. Genre names are translated; provider names, Platterhead, BPM and Camelot keys stay as they are.

The catalogs ship fully translated in all seven languages. Strings are extracted by the Swift compiler: after changing UI text, run `scripts/sync-localization-catalogs.sh`, add the new keys in all seven languages, and `scripts/check-localization-catalogs.sh` (part of `make ci-guards`) fails if any language is missing.

`scripts/check-localization-catalogs.sh` scans every target against its own
catalog (the app, Watch app, widgets, Watch widgets, Share/Siri extensions and
Discovery), so a newly added English literal fails CI until it is translated.

## Building

```sh
make project          # project.yml -> Tonearm.xcodeproj (wraps xcodegen)
swift test             # package tests: core, production regression and Discovery
```

`make project` rather than bare `xcodegen generate`: it first writes
`Config/models-odr.yml` from which optional model packages are actually on this
machine, so the ODR tag for a missing one is not in the project. Without that
overlay the spec has no include to read and xcodegen stops; run `make project`
once after cloning.

`make models` still fetches the Demucs package pinned in `Config/models.lock`
(~210 MB) and checksum-verifies it into `Resources/Models/`. The current app has
no DJ/stems surface, so a normal build does not need it; the overlay is a no-op
when it is absent.

Requires iOS 27.0 or later (built with the iOS 27 SDK), on iPhone or iPad. Two
dependencies: [GRDB](https://github.com/groue/GRDB.swift) 7 and the shared
[parso-audio-engine](https://github.com/johnarleyburns/parso-audio-engine) 1.6.2
for streaming, playback and analysis.

Apple Podcasts and Apple Music are optional Find modes built on system frameworks, not extra
package dependencies. Podcasts uses Apple's public iTunes Search API for catalog search and
plays the publisher's RSS enclosure. Apple Music uses MusicKit and
`ApplicationMusicPlayer`; enable the **MusicKit App Service** for the explicit App ID
`guru.parso.tonearm` in the developer portal. No MusicKit entitlement key ships in the repo.
Catalog playback requires an active Apple Music subscription; the app remains fully usable
without Apple Music, and no source or library mode is limited to local files or archive.org.

Every commit runs `swift test` via a local pre-commit hook; CI does the same on push.
That is the only automated test suite in this repo — there is no simulator-based UI
test suite, since this project's CI/CD cannot run a simulator at all.

## Architecture

Product rules live in **pure, unit-tested types** with no SwiftUI, no UIKit, no singletons
and no I/O — `URLGrammar`, `FileSelectionPolicy`, `ImportRouter`, `TrackMerger`,
`PlaybackResilience`, `QueueRestorePlanner`, `KeepPlayingPicker`, `MixPlanner`,
`AppleMusicQueueModel`. Views bind, format and dispatch; they never decide. If a view contains
an `if` that encodes a product rule, that rule belongs in a tested type instead.

```
Sources/
  App/             app lifecycle, AppState, AppleMusicController, AppState+Podcasts,
                   CarPlay/Siri glue, phone↔watch runtime
  Domain/          entities (including SourceKind.podcast) + pure policy and Mix planning
                   (no UIKit/SwiftUI)
  Data/            LibraryStore (GRDB + FTS5), migrations, artwork/bookmark stores
  Audio/           AudioPlayer, cache/prefetch, crossfade, EQ, ReplayGain, Keep Playing
  Discovery/       BPM/key/energy analysis, search/indexing, Keep Playing continuation
  Remote/          remote-library providers, ApplePodcastsAPI/Provider, OAuth/token plumbing
  IA/              archive.org URL grammar and item/list/collection resolvers
  Art/             artwork lookup, colour sampling, spectrogram detection
  Media/           artwork service and store
  Features/        SwiftUI views — thin; Find includes AppleMusicFindView and
                   PodcastsFindView
  DesignSystem/    palette, typography, shared chrome
  Intents/         Siri / App Intents
  Share/           share-extension payload handling
  Snapshot/        playback and widget snapshot stores
  WatchCore/       watch SwiftData library, playback, sync, diagnostics
  WatchProtocol/   typed phone↔watch messages and transport
  WatchSync/       phone-side watch download, transfer and projection
  Support/         optional Supporter contribution (StoreKit import fenced here)
  CLAMEBridge/     vendored LAME MP3 encoder bridge
  ObjCSupport/     AVFoundation Objective-C exception backstop
WatchApp/          standalone watchOS views
```

Apple Podcasts lives across `AppState+Podcasts` (follow/unfollow and episode persistence),
`ApplePodcastsAPI` (catalog search and episode lookup), `ApplePodcastsProvider` (resolves the
persisted public enclosure), and the `.podcast` `SourceKind`. Apple Music is isolated in
`AppleMusicController` and `AppleMusicFindView`; it has no library, queue-persistence or
analysis integration.

Offline/dev-only tooling lives in `tools/` (none of it runs at app runtime or in the normal
`swift test` gate):

```
tools/
  blend-lab/     Offline blend/beat-grid renderer and Python reference
                 (structure.py, djmix.py, lock.py, decode-prep), kept for
                 studying transitions and inspecting starter.sqlite.
  demucs-coreml/ htdemucs → Core ML conversion, numeric verification and
                 fixture export. The current app has no stems/DJ surface.
```

## Apple Watch

Platterhead includes a standalone watchOS 11 app (`guru.parso.tonearm.watchkitapp`) that
plays downloaded music completely off-grid — no iPhone required.

- **Sync**: Download music from the iPhone over WatchConnectivity at track, album, or playlist
  level from My Music → On My Watch; manage transfers in Settings → Apple Watch.
- **Playback**: Full transport (play/pause/next/prev), Up Next queue with tap-to-jump,
  shuffle/repeat, Digital Crown volume, background audio, position persistence.
- **Browse**: Playlists, albums, an alphabetical song list, and search over downloaded music,
  with on-watch content filtering when untethered.
- **Storage and recovery**: View and manage on-watch content with byte counts, per-item delete,
  sync diagnostics, and a recovery path when the watch library needs rebuilding.

## External services

Platterhead has no server and no analytics. It contacts only services the user chooses:
archive.org, Jamendo, and any remote library the user explicitly connects; Apple's public
iTunes Search API when the Podcasts pill is used; MusicKit/Apple Music for optional Apple
Music authorization and playback; Apple's Speech framework for optional CarPlay voice search
(on-device only); and StoreKit for the optional one-time contribution. Apple Podcasts audio is
served by the publisher, not by Apple or Platterhead, and Apple Music playback stays inside
MusicKit.

## Launch and directory listings

Status at 1.1: Platterhead **1.1** (build **1166**, `819bf16`, GitHub release
[`v1.1`](https://github.com/johnarleyburns/parso-tonearm/releases/tag/v1.1)) went
live on the App Store on **2026-12-15** in all seven supported locales:
<https://apps.apple.com/us/app/platterhead/id6787837058>. The subtitle/keywords
use the multi-source positioning, and the product site is live at
<https://johnarleyburns.github.io/parso-tonearm/>. The full checklist and
ready-to-submit pitch copy are in
[`marketing/directory-submissions.md`](marketing/directory-submissions.md) and
[`marketing/outreach-kit.md`](marketing/outreach-kit.md); the short version
follows.

**Launch snapshot (2026-12-21):** live on the App Store and product site;
`open-source-ios-apps` merged; Plex Forum, Emby Community and [LibHunt](https://www.libhunt.com/r/parso-tonearm)
listings live; five web listings awaiting review (AlternativeTo is in a very
long free queue per its 2026-12-17 email); six outreach emails awaiting reply.
Indie Dev Monday "Look at Me" email sent 2026-12-16; MacRumors Forums thread
live 2026-12-16 and its ReplayGain question answered by the owner on
2026-12-17. IndieAppCircle: 2 of 5 required tests sent, 2 approved, 3 more
owner-account tests needed. Next: submit MyFairShelf with the owner's Apple
sign-in and resolve the Hacking With Swift login. The
`Open-Source-Music-Streaming-Apps` list requires 50 GitHub stars (repository
has 2), so revisit later. Apple featuring is deferred until Platterhead has
reviews.

### GitHub directories

- [x] **awesome-jellyfin** — [PR #826](https://github.com/awesome-jellyfin/awesome-jellyfin/pull/826). Updated with the live App Store download link and removed the `beta` flag; checks pass, waiting on maintainer review.
- [x] **open-source-ios-apps** — [PR #2619](https://github.com/dkhamsing/open-source-ios-apps/pull/2619) merged. Follow-up [PR #2633](https://github.com/dkhamsing/open-source-ios-apps/pull/2633) merged 2026-12-16 and adds the App Store link.
- [x] **Airsonic docs** — [PR #110](https://github.com/airsonic/airsonic-docs/pull/110) adds Platterhead to the Subsonic-compatible phone apps table of the low-activity docs repo.
- [x] **OpenSubsonic docs** — [PR #319](https://github.com/opensubsonic/opensubsonic.github.io/pull/319) adds Platterhead to the Clients table.
- [ ] **Navidrome apps directory** — blocked by its **15 GitHub stars** minimum until the repository crosses 15 (currently 2). Submit at <https://www.navidrome.org/docs/developers/adding-apps/>.
- [ ] **Jellyfin official clients** — needs **1 year of active development or significant traction** plus a public release. Revisit after launch; awesome-jellyfin is the right list for now.

### Web submissions

Submitted 2026-12-16; the first four needed no account and AlternativeTo used the owner's account. All await review:

- [x] **selfh.st** — <https://selfh.st/submit/> project form accepted.
- [x] **Open Source Alternative** — free waitlist submission; [project page](https://opensourcealternative.to/project/platterhead) is under review (paid $29 priority skipped).
- [x] **Indie App Catalog** — <https://indieappcatalog.com/app/submit> confirms the app was submitted.
- [x] **AppRater** — free standard listing submitted; paid promotion skipped.
- [x] **AlternativeTo** — listing submitted from the owner's account on 2026-12-16; waiting in the free queue (2026-12-17 email: several thousand apps, unlikely to be reviewed for a very long time). Paid queue-jump skipped; the submission is owner-only until approved.

### Email outreach

Sent 2026-12-16 from `johnarleyburns@gmail.com` via Gmail MCP; awaiting replies:

- [x] **9to5Mac Indie App Spotlight** — email to `michaelb@9to5mac.com`.
- [x] **Subsonic App Gallery** — email to `mail@subsonic.org`.
- [x] **Macworld** — editorial pitch to `reviews@macworld.com`.
- [x] **Cult of Mac** — editorial pitch to `info@cultofmac.com`.
- [x] **appPicker** — short pitch to `apppicker@gmail.com`.
- [x] **Jamendo Apps list** — email to `jamendo-dev@googlegroups.com` bounced; approved alternate request sent to `talk-to-us@jamendo.com` on 2026-12-16 (message ID `1a2805ba863d8a96`).

### Forum posts

- [x] **Plex Forum — Apps & Creations** — [Platterhead topic 947366](https://forums.plex.tv/t/platterhead-one-library-for-plex-jellyfin-navidrome-webdav-and-local-files-free-open-source/947366) is live with tags `other-third-party` and `music`; Plex lifted the new-account hold and approved the post on 2026-12-16.
- [x] **Emby Community — Third Party Apps** — [Platterhead topic 151338](https://emby.media/community/topic/151338-platterhead-%E2%80%94-freeopen-source-ios-apple-watch-and-carplay-music-player-with-emby-and-more/) is live with tag `music`, posted by `johnarleyburns` on 2026-12-16.

### Launch outreach

Ready-to-send copy for every channel is in
[`marketing/outreach-kit.md`](marketing/outreach-kit.md). Plex, Emby, Subsonic
and Jamendo have community galleries/forums rather than official third-party
app directories; drafts for those posts are in the kit. The remaining items
need the owner's account or email identity:

1. **Apple featuring nomination** — <https://developer.apple.com/contact/app-store/promote/>; deferred by the owner on 2026-12-16 until the app has reviews.
2. **More unpaid channels** — [LibHunt](https://www.libhunt.com/r/parso-tonearm) is live; [Indie Dev Monday "Look at Me"](https://indiedevmonday.com/look-at-me) email sent 2026-12-16; [MacRumors Forums thread](https://forums.macrumors.com/threads/platterhead-one-private-music-player-for-local-files-plex-jellyfin-navidrome-emby-and-cloud-drives-free-open-source.2496771/) is live with the ReplayGain question answered. Owner actions: [MyFairShelf](https://myfairshelf.com/en/submit) (Sign in with Apple), [Hacking With Swift App Announcements](https://www.hackingwithswift.com/forums/app-announcements) (login failed; needs owner check), and the remaining three [IndieAppCircle](https://www.indieappcircle.com/) tests (2 of 5 sent, 2 approved). [Open-Source-Music-Streaming-Apps](https://github.com/chayotic/Open-Source-Music-Streaming-Apps) is blocked until 50 GitHub stars. Optional/next: [OpenAlternative](https://openalternative.co/submit) after the repo grows.
3. **Remaining editorial contact forms** — iMore, AppleToolBox, MakeUseOf, How-To Geek (Macworld and Cult of Mac emailed 2026-12-16). Skip MacStories (site corrections only).
4. **Product Hunt** — needs an account or a friend to hunt it.
5. **Reddit / Hacker News** — r/navidrome, r/jellyfin, r/selfhosted, r/DataHoarder, r/musichoarder, r/DJs, Show HN. Account age/karma rules apply.
6. **YouTube and podcasts** — Techno Tim, Wolfgang's Channel, DB Tech, Christian Lempa, Self-Hosted, 2.5 Admins, Jeff Geerling.
7. **Optional** — claim the AppRater listing later with `contact@parso.guru`; only if the AlternativeTo free-queue submission is ever approved, suggest alternatives such as Plexamp from the owner's account.
8. **Revisit later** — Navidrome at 15 stars, Jellyfin after a year/traction, and the awesome-privacy lists once Platterhead has 6+ months of steady history and a real user base.
9. **Skip** — 148Apps (dormant), AppAdvice (shut down January 2026), paid review networks (Apps 400/AppMarketingPlus and affiliated sites), Indie App Santa (paid promotion from $150), TouchArcade (games), and Mac-only directories (no macOS app).

### Pitch rules

- Lead with **one library for every shelf**: Plex, Navidrome, Jellyfin, WebDAV, cloud drives, local files and Apple Music in one player.
- Say **free and open source**, not "free Plex". Plexamp is free; Plex's remote-streaming paywall is about video, and third-party remote playback is a policy risk. Never market Platterhead as a Plex Pass bypass.
- Be precise about NAS support: **WebDAV-compatible NAS** today. Do not claim SMB, NFS, SFTP or S3.
- Use **Data Not Collected**, no account, no ads, no telemetry, no Platterhead server, GPLv3 and Keychain credentials as proof.
- Platforms are **iPhone, iPad, Apple Watch and CarPlay**; there is no macOS app.
- Follow provider trademark rules: say "works with Plex" or "connects to Emby", never use provider logos, and never imply endorsement.
- Honest comparison: "Choose Plexamp if you only use Plex; choose Platterhead if your music lives in more than one place."

## Terms

Tonearm is the historical codename used by the source project.

Platterhead is free software, licensed under the GNU General Public License v3.0 or later, with an
additional permission under GPLv3 §7 allowing distribution through Apple's App Store — see
[`LICENSE`](LICENSE). Platterhead is a clean-room app inspired by foobar2000's *values* — format
breadth, gapless, zero telemetry, power-user transparency. It shares no code with it.
