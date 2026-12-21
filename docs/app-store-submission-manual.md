# App Store submission — manual steps

Status date: **2026-12-14**; docs/metadata sync **2026-12-14**. This is the owner
checklist for the items that cannot be completed through the App Store Connect
API. It complements [`app-store-review.md`](app-store-review.md).

## Submitted 2026-12-14

iOS version **1.1** (build **`1.1.1166`**) and the consumable IAP
`guru.parso.tonearm.support.dev` were submitted together on
**2026-12-14T18:01:57Z** in review submission
`a6ff92e6-cd3b-46d4-8757-04f905494849`. Both items are attached and
`READY_FOR_REVIEW`; the submission, the version and the IAP all report
`WAITING_FOR_REVIEW`. The owner confirmed the four manual checks (App Privacy,
Paid Apps Agreement/tax/banking, IAP, physical-device QA) before authorizing
submission.

The manual steps below are kept as the checklist record; items 1–9 were
completed for this submission. Repeat them only for a rejected or new version.

## Already completed through the API

- Build **`1.1.1166`** (`main` at `819bf16`, ASC build id
  `d2dde2ab-f248-4006-b8b9-d19bd39b2da1`) is attached to the **iOS 1.1** version
  and reports `VALID`, not expired. Re-confirm the attached build immediately
  before any future submission; App Store Connect requires the build's marketing
  version to match the App Store version.
- The 2026-12-12 captures refreshed Listen and the Find screens for all seven
  languages from build 1153 and every set is uploaded: 5 light + 5 dark per
  device — Listen, Now Playing, My Music, Find and Find-Apple-Music (10 iPhone
  6.9", 10 iPad 13" and 4 Apple Watch 46mm) for `en-US`, `de-DE`, `es-ES`,
  `fr-FR`, `ja`, `pt-BR` and `zh-Hans`. All 21 sets (7 locales × 3 devices) are
  `COMPLETE` and were reordered dark-first on 2026-12-14: 5 dark then 5 light on
  iPhone and iPad, 2 dark then 2 light on Apple Watch, preserving existing order
  within the dark and light groups and leaving screenshot IDs unchanged.
  Settings remains a local/website capture and is no longer in the App Store
  set. CarPlay screenshots remain local because App Store Connect has no CarPlay
  screenshot display type.
- The app record has age rating **FOUR_PLUS**, categories **MUSIC** and
  **ENTERTAINMENT**, and content rights `USES_THIRD_PARTY_CONTENT`.
- `guru.parso.tonearm.support.dev` is a **$19.99 Consumable** with a
  279-character review note, and its App Review screenshot is `COMPLETE`
  (`61ed9763-ba78-4afe-b017-920e2213188a`). It is attached to the version's
  review submission and is `WAITING_FOR_REVIEW` alongside version 1.1.
- App Review notes are 3969 bytes (`wc -c`, under the 4000-character limit) and
  contain the purpose/audience, setup instructions, exactly the 12 shipped
  remote libraries, external services, regional consistency, content rights,
  the OAuth provider details, and the optional Podcasts and Apple Music modes
  with the shared detail sheet and a reviewer test path. They do not mention
  Yandex.Disk or SMB. The live App Store Connect text matches
  `docs/app-store-review-notes.txt` (3968 bytes live; App Store Connect trims
  the trailing newline).
- The physical-device review recording (`ScreenRecording_12-12-2026 20-50-24_1.MP4`,
  attachment `816ed5a5-2724-4109-ab3b-767b99e1d1ed`) is attached to App Review
  Information and reports `COMPLETE`.
- Accessibility nutrition-label declarations exist for iPhone, iPad and Apple
  Watch. They cover VoiceOver, Larger Text, Reduce Motion, Dark Interface and
  Sufficient Contrast (all five `true` on all three). At the 2026-12-14T18:46Z
  API read they still report `DRAFT`, and Apple rejects publishing with
  HTTP 409 — “An app with the 'iOS' platform must be available on the App Store
  to publish an 'accessibilityDeclarations' with an 'IPHONE' device family”
  (same for `IPAD` and `APPLE_WATCH`). Platterhead has no released iOS version
  yet (1.1 is `WAITING_FOR_REVIEW`), so the labels can only be published after
  1.1 is approved and available on the App Store.
- The stale macOS 1.0 version could not be deleted because a Mac build exists.
  It is not part of the iOS submission. Leave it unsubmitted.

## 1. App Privacy answers

1. Open **App Store Connect → Apps → Platterhead → App Privacy**.
2. If asked, choose **No, we do not collect data from this app**.
3. Set **Tracking** to **No**.
4. Publish/confirm. The app's privacy manifests already declare no tracking and
   no collected data types.
5. The policy is live at <https://johnarleyburns.github.io/parso-tonearm/privacy.html>.

## 2. Agreements, tax and banking

1. Open **Business → Agreements, Tax, and Banking**.
2. Confirm the **Paid Apps Agreement** is active for the Apple Developer
   account.
3. Confirm tax forms and banking information are complete. The $19.99 consumable
   cannot be submitted without them.

## 3. Physical-device review recording (Guideline 2.1)

The existing `app-review-recording.mp4` in the workspace is a **Voxglass**
recording (its frames show “My Books”), not Platterhead. Record a new one.

1. Use a physical iPhone on the latest iOS, not the simulator.
2. Record 3–5 minutes starting at app launch. Show:
   - onboarding and **Skip for now**
   - a bundled CC0 track playing
   - My Music → Songs and Find
   - Settings → Contribute to Development (open the app-owned confirmation,
     then Cancel)
   - Apple Watch sync/playback if available
   - CarPlay if available
3. Keep the status bar clean and do not show personal data.
4. Export as H.264 `.mp4` or `.mov` (1080p is fine). If App Store Connect
   rejects the attachment size, compress it and retry.
5. In App Store Connect → the iOS 1.1 version → **App Review Information**,
   attach the recording under **Attachment**.
6. If the review notes need to mention the attachment, add one sentence:
   “A physical-device screen recording of the reviewed build is attached.”

## 4. Attach the IAP to the version submission

Completed 2026-12-14: `guru.parso.tonearm.support.dev` is attached and
`WAITING_FOR_REVIEW` with version 1.1.

The first In-App Purchase must be linked in the web UI; the public API has no
`reviewSubmissionItems` relationship for IAPs.

1. Open **Apps → Platterhead → In-App Purchases** and confirm
   **Contribute to Development** has its App Review screenshot.
2. Open the iOS 1.1 version page.
3. Find **In-App Purchases and Subscriptions**.
4. Click **Add** (or **Edit**), select **Contribute to Development**
   (`guru.parso.tonearm.support.dev`), and save.
5. Confirm the IAP shows **Waiting for Review** with the app version.
6. Do not submit until all owner steps in this manual are complete.

## 5. Device QA on the exact submitted build

Use the newest code-bearing `VALID` build (the submitted 1.1 build is
`1.1.1166`; use an even newer build if one exists).

1. Install it on a physical iPhone and iPad.
2. Run through launch, local import, playback, queue, Find, My Music, Settings,
   the Supporter sheet (Cancel, do not purchase), and remote-library browsing.
3. Repeat with VoiceOver on, a large Dynamic Type size, and Reduce Motion on.
4. Test Apple Watch sync/playback.
5. Test CarPlay if a CarPlay-equipped vehicle or head unit is available.
6. Record device, OS version, build number and pass/fail in the release issue or
   a local checklist. Do not mark QA complete based only on TestFlight upload.

## 6. Publish accessibility declarations

Published **2026-12-21**. The three declarations (iPhone, iPad, Apple Watch)
support VoiceOver, Larger Text, Reduce Motion, Dark Interface and Sufficient
Contrast, and all read `PUBLISHED` in App Store Connect.

To publish again after changing a declaration, either use **App Store Connect →
Apps → Platterhead → Accessibility**, or run the guarded API command from the
App Store Listing workflow:

```sh
gh workflow run app-store-listing.yml --ref main \
  -f command=accessibility -f confirm=PUBLISH
```

The command publishes every non-published declaration with
`attributes.publish = true` and skips declarations already `PUBLISHED`. Apple
returns HTTP 409 while the app has no released iOS version
(`WAITING_FOR_REVIEW` does not count).

## 7. OAuth providers

Status: Google Drive, Dropbox, OneDrive, pCloud and Box are configured and
working. No provider production approval is pending. The review notes describe
the optional libraries and state that each connection is made directly between
the device and the provider.

If a client ID or secret changes:

1. Update the matching GitHub Actions secret (`TONEARM_*_CLIENT_ID` /
   `TONEARM_*_CLIENT_SECRET`).
2. Rebuild and upload a new build, then reconnect-test each affected provider.
3. Use [`oauth-production-approval.md`](oauth-production-approval.md) as the
   configuration and troubleshooting reference.

The integrations remain optional; the app is fully usable with local files,
bundled CC0 tracks, archive.org, Jamendo, Subsonic/Navidrome, WebDAV, Jellyfin,
Emby and Plex without signing in to any cloud drive.

## 8. Screenshots

The 2026-12-12 captures refreshed Listen and the Find screens for all seven
languages from build 1153, and every set is uploaded to App Store Connect. The
localized site assets were refreshed the same day. The 1.1 target set adds
`find-apple-music` and drops Settings from the App Store upload; Settings is
still generated for the website and local use. The workflow supports
`--language` / `language:` for each locale if a set ever needs replacing.

On 2026-12-14 all 21 sets were reordered dark-first through
`PATCH /v1/appScreenshotSets/{id}/relationships/appScreenshots` with an ordered
`data` array (existing order within the dark/light groups preserved; screenshot
IDs and counts unchanged). Reordering requires temporarily removing and
restoring the app-version item on the review submission when the version is
`READY_FOR_REVIEW`; see `.tmp/final-audit/reorder_with_unstage.rb` if it ever
needs repeating.

1. Open the iOS 1.1 version → a localization → App Store screenshots.
2. Replace the iPhone 6.9" set with `iphone-light-` and `iphone-dark-`
   `listen`, `now-playing`, `my-music`, `find` and `find-apple-music`
   (5 light + 5 dark = 10 total).
3. Replace the iPad 13" set with the matching `ipad-light-`/`ipad-dark-` files
   (5 light + 5 dark = 10 total).
4. Replace the Apple Watch 46mm set with `watch-light-`/`watch-dark-`
   `home` and `player` (4 total).
5. Do not upload `settings`, `find-creative-commons`, `support-purchase` or the
   CarPlay images: Settings remains a local/website capture, the next two would
   exceed the 10-per-set limit, and App Store Connect has no CarPlay display
   type. `find-apple-music` is the App Store Find capture.
6. Repeat for `de-DE` (`de/`), `es-ES` (`es/`), `fr-FR` (`fr/`), `ja` (`ja/`),
   `pt-BR` (`pt/`) and `zh-Hans` (`zh/`).
7. Inspect every image for third-party Jamendo artwork before saving, and
   confirm each uploaded set reads `COMPLETE`.

## 9. Final submission order

Completed 2026-12-14 for version 1.1 (build `1.1.1166`) and
`guru.parso.tonearm.support.dev`.

1. Finish steps 1–8.
2. In the iOS 1.1 version, confirm:
   - build 1.1.1166 is attached and `VALID`
   - screenshots are present for iPhone, iPad and Apple Watch in all seven
     localizations, ordered dark first
   - each listing uses the matching `marketing/<locale>.json` metadata and its
     localized captures
   - IAP is attached
   - review attachment is present
   - review notes still say **$19.99** and describe the optional OAuth
     libraries, Podcasts and Apple Music accurately
3. Click **Add for Review** / **Submit**.
4. Do not submit the stale macOS 1.0 version.
