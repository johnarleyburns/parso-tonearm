# App Store review readiness — Platterhead

Audit date: 2026-12-07 · Build source: `main` after PR #530 (`1.1.1126` uploaded and attached to iOS 1.1)

This is the submit/review checklist for the iPhone app plus its Watch, widget,
Share, Siri and CarPlay surfaces. Code-side findings are fixed in the associated
PR; owner/App Store Connect actions are listed separately.

**Audit verdict:** repository-side checks are green and no code blocker was
found. Submission is still gated by owner actions in App Store Connect and by
physical-device evidence, listed below. The latest CI run passed the full Swift
suite, structural guards, iOS/watchOS builds and the TestFlight upload
(`1.1.1126`, accepted 2026-12-07). App Store version **1.1** now has build 1126
attached and all seven localized screenshot sets uploaded, with real artwork
throughout.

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
dark mode: Listen, My Music (Songs), Find, Creative Commons, Now Playing,
Settings and the attempted-contribution confirmation on both devices. Separate
watchOS and CarPlay captures cover both watch screens and a 1920×1080 CarPlay
surface.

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

As of 2026-12-07, every localization has 10 iPhone 6.9"
(`APP_IPHONE_67`), 10 iPad 13" (`APP_IPAD_PRO_3GEN_129`) and 4 Apple Watch 46mm
(`APP_WATCH_SERIES_10`) screenshots, all `COMPLETE`. App Store Connect has no
CarPlay screenshot display type, so the CarPlay captures remain local; use them
in review notes/support material if useful. The 10-per-set limit also leaves
`find-creative-commons` and `support-purchase` local-only.

The 2026-12-07 runs regenerated the English, German, Spanish, French, Japanese,
Portuguese and Chinese sets after the Jamendo artwork fix. Every captured
library row now shows real album art; the fallback Now Playing capture uses the
public-domain 1914 "St. Louis Blues" sheet-music cover, and the German captures
use the original 78 rpm label scans. The same assets refresh the localized
website screenshot sections.

The attempted-purchase capture must never start StoreKit. Like
`../parso-voxglass`, the app first shows its own `PurchaseConfirmationSheet`
(price, what it supports, Continue/Cancel); StoreKit's purchase sheet and the
Apple Account prompt begin only after Continue. Capturing after a direct
`purchase()` call is what previously produced an Apple sign-in screenshot.
The Now Playing capture starts a bundled CC0 track so its timer and
progress are genuinely moving even when a live Jamendo stream is still
resolving; every other screen keeps the live Creative Commons chart content.

## Live App Store Connect audit (2026-12-07)

The read-only `scripts/app_store_listing.rb` audit reports:

- App record: SKU `Platterhead`, primary locale `en-US`, content rights
  `USES_THIRD_PARTY_CONTENT`.
- Version **1.1** is `PREPARE_FOR_SUBMISSION`, release type `AFTER_APPROVAL`,
  copyright “2026 John Arley Burns”.
- Build **1126** is attached, `VALID`, not expired, and declares
  `usesNonExemptEncryption=false`.
- Age rating **FOUR_PLUS**; categories **MUSIC** and **ENTERTAINMENT**.
- All seven localizations (`en-US`, `de-DE`, `es-ES`, `fr-FR`, `ja`, `pt-BR`,
  `zh-Hans`) have complete description, keywords, promotional text, support URL
  and marketing URL fields within App Store limits.
- Review notes are 3817 characters and pass the no-sign-in, demo-server, IAP,
  privacy, content-rights and OAuth checks. The review attachment is absent.
- `guru.parso.tonearm.support.dev` is a `CONSUMABLE`, `READY_TO_SUBMIT`, with a
  279-character review note.
- Accessibility declarations for iPhone, iPad and Apple Watch exist but are all
  `DRAFT`.
- Every public listing URL returns HTTP 200: the seven marketing, privacy and
  terms pages, the GitHub support page, and <https://parso.guru/>.

The public API does not expose App Privacy answers, pricing/availability, the
IAP review screenshot, or the IAP-to-version link. Those remain web-UI checks.

## Owner actions before submission

The exact manual steps are in
[`docs/app-store-submission-manual.md`](app-store-submission-manual.md). The
current state:

1. Confirm the Paid Apps Agreement, tax and banking information are active in
   App Store Connect.
2. Confirm App Privacy answers are **Data Not Collected** and tracking is off.
3. Confirm `guru.parso.tonearm.support.dev` is a **Consumable** IAP at **$19.99**
   and still `READY_TO_SUBMIT`; its 279-character review note is set. Confirm the
   App Review screenshot in the web UI, then add the IAP in the version's
   **In-App Purchases and Subscriptions** section before the version is
   submitted.
4. Build `1.1.1126` (accepted 2026-12-07) is attached to the **iOS 1.1**
   version and is `VALID`. Confirm it is still attached immediately before
   submission. App Store Connect requires the build's
   `CFBundleShortVersionString` (`1.1...`) to match the App Store version.
5. The 2026-12-07 light/dark screenshot sets are uploaded to all seven 1.1
   localizations (10 iPhone 6.9", 10 iPad 13", 4 Apple Watch 46mm each; CarPlay
   and the two 11th/12th extras stay local). Re-check the Jamendo artwork only if
   a later run replaces this set.
6. Add the Platterhead physical-device review recording and finish the
   Guideline 2.1 packet. The generic `app-review-recording.mp4` currently in the
   workspace is a Voxglass recording, not Platterhead.
7. Test the exact submitted build on a device with VoiceOver at a large
   Dynamic Type size, Reduce Motion on, and CarPlay if available.
8. Publish the accessibility nutrition declarations after that device QA
   (drafts exist for iPhone, iPad and Apple Watch).
9. Publish the Google Drive OAuth app and test its `drive.file` Picker flow
   (no restricted-scope review or CASA). Submit Dropbox, OneDrive, pCloud and Box
   for production approval; until then only allowlisted
   accounts can connect those providers. Exact console steps are in
   [`oauth-production-approval.md`](oauth-production-approval.md).
10. Verify the Support URL and Privacy Policy URL in App Store Connect; both are
    live, but confirm they are the values saved on the version.

## Review Notes (current App Store Connect text)

> Purpose and audience: Platterhead is a privacy-first music player for people who own their music. It plays local files in place and streams public-domain/Creative Commons libraries and the user's own remote servers. No account, ads, analytics, or tracking.
>
> No sign-in: On first launch tap **Skip for now**. Three CC0 ambient tracks are bundled and playable offline. Onboarding also offers archive.org public-domain items and two demo servers: Navidrome `https://demo.navidrome.org` (demo/demo) and Jellyfin `https://demo.jellyfin.org/stable` (demo, blank password). These third-party demos may be unavailable; bundled and local playback do not depend on them.
>
> Main features: local file import; playback of FLAC, Opus, ALAC, MP3, AAC, WAV and AIFF; queue and playlists; EQ; Find; My Music; Apple Watch sync and playback; widgets; Siri; CarPlay (optional); and optional remote libraries.
>
> Optional remote libraries: archive.org; Jamendo genre libraries; Dropbox; Google Drive; OneDrive; pCloud; Box; Subsonic/Navidrome; WebDAV; Jellyfin; Emby; and Plex. Each connection is made directly between the device and the provider; files never pass through a Platterhead server. Credentials and tokens are stored in Keychain.
>
> **OAuth production approval:** Google Drive uses the non-sensitive `drive.file` scope with Google Picker; no restricted-scope approval or CASA is required. We are awaiting production approval for Dropbox, OneDrive, pCloud and Box. Until each of those providers approves the app, only Apple Accounts explicitly allowlisted in that provider's developer console can complete that provider's sign-in. This does not affect local files, bundled tracks, archive.org, Jamendo, Subsonic/Navidrome, WebDAV, Jellyfin, Emby or Plex. Reviewers can use the demo servers and bundled content.
>
> In-app purchase: The only IAP is the optional **Contribute to Development** consumable tip (**$19.99**). It unlocks nothing; every feature is free. No restore is needed because nothing is gated by it. It is submitted with this version.
>
> Privacy: **Data Not Collected**. There is no Platterhead server, account, analytics, advertising or tracking. Privacy Policy: https://johnarleyburns.github.io/parso-tonearm/privacy.html · Support: https://github.com/johnarleyburns/parso-tonearm/issues . Privacy manifests ship in the app, Watch app, widgets and extensions.
>
> Content rights: Bundled ambient loops are CC0/Freesound; background videos are Mixkit Free License; Jamendo content is covered by the owner's account agreement; archive.org libraries are public-domain/Creative Commons items; imported local files and remote-library files remain the user's own. There is no social feed, public profile or user-generated content shared between users.
>
> External services: archive.org, Jamendo, Apple's iTunes Search API, Apple's Speech framework (on-device only, used by optional CarPlay voice search), StoreKit, and only the optional remote libraries listed above that the user explicitly connects.
>
> Regional differences: None; behavior is the same in every region. The interface follows the device language and ships in English, German, Spanish, French, Japanese, Brazilian Portuguese and Simplified Chinese.
>
> CarPlay and Siri are optional. CarPlay voice search runs only with an on-device Speech model and requests microphone and Speech Recognition permission only when the user starts it.
>
> Contact: John Burns, johnarleyburns@gmail.com, 7135827183.

## Residual review risks

- Third-party demo servers and OAuth provider review status are outside the app
  binary. Review notes name the demos and make clear the bundled content works
  without them.
- The German site (`/de/`) and German App Store metadata (`marketing/de-DE.json`)
  must be kept in sync with the English feature set; do not translate claims that
  the app does not ship.
- The screenshots seed live Jamendo chart tracks. Their album artwork can change
  between runs and is third-party content; inspect any replacement set before
  upload. The 2026-12-07 sets were regenerated and verified with real album
  artwork in every library row. The offline fallback uses only the bundled CC0
  ambient tracks.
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
