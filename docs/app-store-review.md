# App Store review readiness — Platterhead

Audit date: 2026-12-14 · Build source: `main` at `819bf16` (build **`1.1.1166`**,
submitted) · Docs sync: 2026-12-14 after submission

This is the submit/review checklist for the iPhone app plus its Watch, widget,
Share, Siri and CarPlay surfaces. Code-side findings are fixed in the associated
PR; owner/App Store Connect actions are listed separately. The historical
2026-12-07 audit details below predate the two optional Apple Find modes; the
current boundaries are in `apple-podcasts-plan.md` and
`unified-apple-music-integration.md`.

**Audit verdict:** repository-side checks are green and no code blocker was
found. Version **1.1** (build **1.1.1166**) and the consumable IAP
`guru.parso.tonearm.support.dev` were submitted together on
**2026-12-14T18:01:57Z** in review submission
`a6ff92e6-cd3b-46d4-8757-04f905494849`; the submission, the version and the IAP
all report `WAITING_FOR_REVIEW`. All 21 App Store screenshot sets
(7 locales × iPhone 6.9", iPad 13", Apple Watch 46mm) are `COMPLETE` and ordered
dark-first, the physical-device review recording is attached and `COMPLETE`, and
the owner confirmed the four manual checks before authorizing submission.

## Verified in the repository

### Privacy

- **App Privacy answer: Data Not Collected.** No Platterhead server, account,
  analytics, advertising or tracking. `NSPrivacyCollectedDataTypes` is empty and
  `NSPrivacyTracking` is `false` in every privacy manifest.
- Privacy manifests ship in the app, Watch app, widgets, Watch widgets, Share
  extension and Siri extension. The app declares UserDefaults, file timestamps,
  disk space and system boot time required-reason APIs.
- `ITSAppUsesNonExemptEncryption` is `false`; only standard HTTPS/TLS and
  CryptoKit hashing are used.
- Permission usage strings are present and translated for Local Network, Siri,
  Microphone and Speech Recognition. CarPlay voice search runs only with an
  on-device Speech model; without one it reports unavailable rather than sending
  audio to Apple. The Privacy Policy states this.
- Public privacy policy: <https://johnarleyburns.github.io/parso-tonearm/privacy.html>.
  The app homepage is <https://johnarleyburns.github.io/parso-tonearm/> and the
  Terms of Service are at <https://johnarleyburns.github.io/parso-tonearm/terms.html>.
  The same policy is reachable in-app at Settings → About → Privacy Policy.
  Corrected 2026-12-05: the live pages had still described Google Drive as
  `drive.readonly` and listed Yandex.Disk/SMB as current connectors. They now
  disclose `drive.file` + Google Picker, the 12 current providers, and legacy
  Yandex.Disk/SMB rows separately.
- OAuth connections are for the user's own file providers, not a Platterhead
  account, so Guideline 4.8 does not apply as a primary-account login. State
  this in Review Notes.

### Purchases

- The only purchase is the optional **Contribute to Development** consumable
  (`guru.parso.tonearm.support.dev`, **$19.99** in App Store Connect and in the
  local StoreKit config). It unlocks nothing and is a tip, which Guideline
  3.1.1 permits via in-app purchase. Consumables have nothing to restore.
- The StoreKit product ID in the app and `Resources/Tonearm.storekit` match.
- All features remain available with no purchase.

### Content and reviewer access

- No account or sign-in is required.
- The app seeds three bundled public-domain ambient tracks, so it is usable
  offline before any library is added.
- Onboarding offers public-domain archive.org recordings and two demo servers
  (Navidrome `demo` / `demo`, Jellyfin `demo` / blank password). Skip is always
  available.
- Content rights: bundled ambient loops are CC0/Freesound, background videos are
  Mixkit Free License, Jamendo content is covered by the owner's account
  agreement, archive.org libraries are public-domain/CC items, and imported
  local files remain the user's own. There is no social feed or public UGC
  surface.
- CarPlay and Siri are optional; the core player does not require them.

### Optional Apple Find modes

- **Podcasts** is an optional Find pill over Apple's public iTunes Search API
  catalog. Playback is the publisher's public RSS audio through the existing
  remote path; episodes can be downloaded, queued and transferred to Watch.
  There is no Apple Podcasts account, library, follow or history access, and no
  subscriber/DRM or video episodes.
- **Apple Music** is an optional, user-initiated, in-app-only MusicKit
  `ApplicationMusicPlayer` mode. Its inline browser opens the shared detail
  sheet (artwork, title, artist, duration, source, Play Now, Play Next, Add to
  Queue, Dismiss) and never starts playback on tap. It joins the same
  Platterhead queue and explicit playlists as every other source, so mixed
  queues survive relaunches; one hidden `appleMusic` source row stores only the
  IDs and metadata needed to re-resolve playback. It is not a visible library,
  search or recommendation source and writes nothing back to the user's Apple
  Music library. It has no Platterhead downloads or offline cache (offline
  playback depends on what Apple Music has already downloaded), no
  EQ/crossfade/ReplayGain, no BPM/key/energy analysis and no Watch transfer, and
  catalog playback needs an Apple Music subscription. Apple Music rows are
  excluded from Watch, CarPlay collections, widgets, Siri queues and Mixes; Keep
  Playing continues after an Apple Music item using local-library picks and
  never suggests Apple Music rows. Artwork is stored in
  `asset.persistedArtworkURL`; when MusicKit omits a cover, Now Playing and the
  miniplayer use an artist/album/title iTunes lookup.
- Neither mode is required to use the app. Both are part of the 1.1 candidate
  build; their detailed release status is recorded in the two docs above.

### Accessibility

- Semantic Dynamic Type fonts are used throughout; VoiceOver labels are present
  for icon-only controls and settings back buttons.
- Watch-track rows expose a named **Remove from Apple Watch** VoiceOver action
  in addition to swipe-to-delete.
- Decorative Settings glyphs are hidden from VoiceOver; collection headings have
  header traits.
- Custom one-shot transitions honor Reduce Motion.
- Accessibility nutrition labels can truthfully advertise VoiceOver, Larger
  Text/Dynamic Type and Reduce Motion for the main player; only claim features
  verified on device.

### Localization

- The 44 strings added or directly touched by the field-testing cleanup now ship
  in all seven catalog languages: English, German, Spanish, French, Japanese,
  Brazilian Portuguese and Simplified Chinese. Non-English entries carry
  `needs_review` until a native speaker checks them in context.
- The former backlog of English-only UI literals is closed: every extracted
  literal in the app, Watch app, widgets, Watch widgets, Share extension, Siri
  extension and Discovery target now has a catalog entry in all seven languages.
  `scripts/check-localization-catalogs.sh` now scans each target against its own
  catalog and requires a value for every supported locale on every key, so a new
  English literal or a missing translation fails CI. Brand names and genre labels
  may legitimately keep their English spelling. Non-English entries remain marked
  `needs_review` until a native-speaker pass.

## Screenshots

`scripts/generate-app-store-screenshots.sh` (and the **App Store Screenshots**
workflow) build a Debug app and capture seeded iPhone and iPad sets in light and
dark mode: Listen, My Music (Songs), Find, Apple Music Find, Creative Commons,
Now Playing, Settings and the attempted-contribution confirmation on both
devices. Separate watchOS and CarPlay captures cover both watch screens and a
1920×1080 CarPlay surface.

The generator now has light/dark pair modes that mirror `parso-voxglass`:
`--mode iphone-pair|ipad-pair|watch-pair|carplay-pair` captures both
appearances in one job, reusing the same build and simulator process;
`--mode all-pairs` runs all four locally. The workflow's `all` default fans out
four pair jobs (one device family per macOS runner) instead of eight separate
jobs. Individual `*-light`/`*-dark` modes remain available for debugging.
Locally the script writes to the sister directory `../tonearm-screenshots`
(outside this repository). The workflow runs after a successful `iOS Build &
TestFlight` run and uploads the per-mode and combined artifact bundles. Review
the generated images for accidental explicit Jamendo chart titles/artwork
before uploading them to App Store Connect.

The App Store target set is 5 light + 5 dark per device: Listen, Now Playing,
My Music, Find and Find-Apple-Music. That is 10 iPhone 6.9" (`APP_IPHONE_67`)
and 10 iPad 13" (`APP_IPAD_PRO_3GEN_129`) images, plus 4 Apple Watch 46mm
(`APP_WATCH_SERIES_10`) images. `find-apple-music` is the App Store Find capture
and shows the post-PR-#562 browser with artwork and no **+** controls. Settings
remains generated for website/local use but is no longer part of
`SCREENSHOT_FILES` in `scripts/app_store_listing.rb`; `find-creative-commons` and
`support-purchase` also remain local-only extras. The 2026-12-12 runs refresh
Listen and the Find captures for all seven languages from build 1153, replacing
the iPhone and iPad sets; the Watch sets remain complete. Confirm every set
reads `COMPLETE` after upload. App Store Connect has no CarPlay screenshot
display type, so CarPlay captures remain local.

The 2026-12-12 runs use real album artwork in every captured library row; the
fallback Now Playing capture uses the public-domain 1914 "St. Louis Blues"
sheet-music cover, and the German captures use the original 78 rpm label scans.
The same assets refresh the localized website screenshot sections.

The attempted-purchase capture must never start StoreKit. Like
`../parso-voxglass`, the app first shows its own `PurchaseConfirmationSheet`
(price, what it supports, Continue/Cancel); StoreKit's purchase sheet and the
Apple Account prompt begin only after Continue. Capturing after a direct
`purchase()` call is what previously produced an Apple sign-in screenshot.
The Now Playing capture starts a bundled CC0 track so its timer and
progress are genuinely moving even when a live Jamendo stream is still
resolving; every other screen keeps the live Creative Commons chart content.

## Live App Store Connect audit (2026-12-14)

The read-only `scripts/app_store_listing.rb` audit and final verification report:

- App record: SKU `Platterhead`, primary locale `en-US`, content rights
  `USES_THIRD_PARTY_CONTENT`.
- Version **1.1** (`e6468abf-b12e-42dc-b552-0514982e54ea`) is
  `WAITING_FOR_REVIEW`, release type `AFTER_APPROVAL`, copyright “2026 John
  Arley Burns”.
- Build **1166** (`d2dde2ab-f248-4006-b8b9-d19bd39b2da1`) is attached and
  `VALID`, not expired, and declares `usesNonExemptEncryption=false`.
- Review submission `a6ff92e6-cd3b-46d4-8757-04f905494849` was submitted
  **2026-12-14T18:01:57.026Z** and is `WAITING_FOR_REVIEW`. Its two items
  (app version and IAP version `c1a99e01-55b5-4945-873a-4ad921e98f01`) are both
  `READY_FOR_REVIEW` and attached.
- Age rating **FOUR_PLUS**; categories **MUSIC** and **ENTERTAINMENT**.
- All seven localizations (`en-US`, `de-DE`, `es-ES`, `fr-FR`, `ja`, `pt-BR`,
  `zh-Hans`) have complete description, keywords (99 characters each),
  promotional text, support URL and marketing URL fields within App Store
  limits, matching `marketing/<locale>.json`. Every screenshot set is
  `COMPLETE`: 10 iPhone 6.9", 10 iPad 13" and 4 Apple Watch 46mm, with the
  iPhone/iPad Listen and Find captures refreshed from build 1153. The Find
  description bullet names Jamendo, Radio & Talk, Classical, archive
  collections, Podcasts and Apple Music in every localization. On 2026-12-14
  all 21 sets were reordered dark-first (5 dark then 5 light on iPhone/iPad,
  2 dark then 2 light on Watch); screenshot counts and IDs are unchanged.
- The 2026-12-10 review notes are 3969 bytes on disk (`wc -c`; 3968 live,
  trailing newline trimmed), name only the 12 shipped remote libraries, include
  “Skip for now” and the Apple Music detail-sheet behavior, and pass the
  no-sign-in, demo-server, IAP, privacy, content-rights, OAuth and
  stale-provider checks. The live App Store Connect copy matches the repository.
  The physical-device review recording
  (`ScreenRecording_12-12-2026 20-50-24_1.MP4`, attachment
  `816ed5a5-2724-4109-ab3b-767b99e1d1ed`) is attached and `COMPLETE`.
- `guru.parso.tonearm.support.dev` (id `6833581073`) is a `CONSUMABLE`,
  **$19.99**, one localization, 279-character review note, App Review screenshot
  `61ed9763-ba78-4afe-b017-920e2213188a` `COMPLETE`, and is
  `WAITING_FOR_REVIEW` with the version.
- Accessibility declarations for iPhone, iPad and Apple Watch exist and carry
  all five supported flags. They read `DRAFT` in the 2026-12-14 audit; Apple
  rejects publishing with HTTP 409 until the app has an iOS version available on
  the App Store, so they were published on **2026-12-21** after 1.1 went live
  and now read `PUBLISHED`.
- Every public listing URL returns HTTP 200: the seven marketing, privacy and
  terms pages, the GitHub support page, and <https://parso.guru/>.

The public API does not expose App Privacy answers or pricing/availability.
Those remain web-UI checks.

## Owner actions (completed 2026-12-14)

The exact manual steps are in
[`docs/app-store-submission-manual.md`](app-store-submission-manual.md). The
owner confirmed all four manual checks before authorizing submission:

1. Paid Apps Agreement, tax and banking information are active.
2. App Privacy answers are **Data Not Collected** and tracking is off.
3. `guru.parso.tonearm.support.dev` is a **Consumable** IAP at **$19.99** with
   its App Review screenshot and review note, attached to the version
   submission and `WAITING_FOR_REVIEW`.
4. Build `1.1.1166` is attached to the **iOS 1.1** version and `VALID`.
   Device QA on the submitted build was completed by the owner.
5. Screenshots are complete and ordered dark-first: every localization has
   5 dark + 5 light (Listen, Now Playing, My Music, Find, Find-Apple-Music) for
   iPhone 6.9" and iPad 13", plus 2 dark + 2 light Apple Watch 46mm.
   Settings remains local/website; `find-creative-commons`, `support-purchase`
   and CarPlay stay local.
6. The Platterhead physical-device review recording is attached and `COMPLETE`.
7. VoiceOver, large Dynamic Type, Reduce Motion and CarPlay device QA were
   confirmed by the owner. Accessibility nutrition declarations still read
   `DRAFT` in the API; publishing is blocked by Apple until 1.1 is available on
   the App Store, then publish all three via the web UI or the API.
8. OAuth: Google Drive, Dropbox, OneDrive, pCloud and Box are configured and
   working. No provider production approval is pending.
9. Support and Privacy Policy URLs are live and saved on the version.

## Review Notes

The canonical App Review notes are in
[`docs/app-store-review-notes.txt`](app-store-review-notes.txt) (3969 bytes by
`wc -c`, under the 4000-character limit). They name only the 12 shipped remote
libraries (no Yandex.Disk or SMB), and cover no-sign-in, the demo servers, IAP,
privacy, content rights, external services, regional consistency, the OAuth
provider sign-in, the optional Podcasts and Apple Music modes, the shared detail
sheet, and the reviewer test path. The live App Store Connect text matches this
file (3968 bytes live; App Store Connect trims the trailing newline).

Update the live text from that file with:

```sh
scripts/app_store_listing.rb notes --notes docs/app-store-review-notes.txt \
  --version 1.1 --confirm UPDATE
```

or run the **App Store Listing** workflow with `command=notes` and
`confirm=UPDATE`. Do not hand-edit the App Store Connect copy.

## Residual review risks

- Third-party demo servers are outside the app binary. Review notes name the
  demos and make clear the bundled content works without them.
- The German site (`/de/`) and German App Store metadata (`marketing/de-DE.json`)
  must be kept in sync with the English feature set; do not translate claims that
  the app does not ship.
- The screenshots seed live Jamendo chart tracks. Their album artwork can change
  between runs and is third-party content; inspect any replacement set before
  upload. The 2026-12-12 Listen/Find refresh uses build 1153 with real album
  artwork in every library row. The Apple Music fixture uses bundled
  public-domain 78 rpm art, never Apple Music branding. The offline fallback
  uses only the bundled CC0 ambient tracks.
- The Settings capture shows the **$19.99** tip price. Prices vary by storefront
  and some reviewers prefer screenshots without them; if that becomes a problem,
  swap in the local `find-creative-commons` capture or a Settings section
  without the price. The local-only `support-purchase` capture also shows the
  price.
- iPad simulator screenshots include the current date in the system status area.
  It is cosmetic, not a review-guideline violation.
- The iPad Now Playing capture now uses the wide two-column layout and a square
  real-music cover; the old tall-sheet issue is fixed.
- The app requires iOS 27.0. That is a product decision, not a review blocker;
  confirm it is the intended audience floor before submission.
- Google, Dropbox (with an early-review request), Microsoft, pCloud and Box can
  be approved before App Store release. See `app-store-submission-manual.md`.
- CarPlay and Siri require the app's approved entitlements; they are not needed
  to evaluate the core player. The app ID's CarPlay Playable Content capability
  is enabled.
- The consumable tip is intentionally not restorable. If the product is ever
  changed to a non-consumable, add a Restore Purchases path in the same change.
