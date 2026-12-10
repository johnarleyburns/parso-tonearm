# App Store submission — manual steps

Status date: **2026-12-07**; docs/metadata sync **2026-12-09**. This is the owner
checklist for the items that cannot be completed through the App Store Connect
API. It complements [`app-store-review.md`](app-store-review.md).

## Already completed through the API

- Build **`1.1.1126`** (accepted 2026-12-07) is attached to the **iOS 1.1**
  version and is `VALID` and not expired. Build **`1.1.1136`** is the first
  TestFlight build with both Apple Podcasts and Apple Music; the current
  TestFlight build as of 2026-12-09 is **`1.1.1138`**. Attach the newest verified
  build immediately before submission and confirm it is still attached. App
  Store Connect requires the build's marketing version (`1.1...`) to match the
  App Store version.
- The 2026-12-07 light/dark screenshot runs regenerated all seven languages.
  The pending 1.1 screenshot refresh uses 5 light + 5 dark per device: Listen,
  Now Playing, My Music, Find and Find-Apple-Music (10 iPhone 6.9", 10 iPad 13"
  and 4 Apple Watch 46mm). The 2026-12-07 uploads predate Apple Music and used the
  previous set, so re-upload the target set for each 1.1 localization (`en-US`,
  `de-DE`, `es-ES`, `fr-FR`, `ja`, `pt-BR`, `zh-Hans`) and confirm `COMPLETE`.
  Settings remains a local/website capture and is no longer in the App Store
  set. CarPlay screenshots remain local because App Store Connect has no CarPlay
  screenshot display type.
- The app record has age rating **FOUR_PLUS**, categories **MUSIC** and
  **ENTERTAINMENT**, and content rights `USES_THIRD_PARTY_CONTENT`.
- `guru.parso.tonearm.support.dev` is a **$19.99 Consumable**, is
  `READY_TO_SUBMIT`, and has a 279-character review note. Confirm its App Review
  screenshot in the web UI; the public API does not return it.
- App Review notes are 3948 bytes (`wc -c`, under the 4000-character limit) and
  contain the purpose/audience, setup instructions, exactly the 12 shipped
  remote libraries, external services, regional consistency, content rights,
  the OAuth provider details, and the optional Podcasts and Apple Music modes
  with a reviewer test path. They do not mention Yandex.Disk or SMB. The live
  App Store Connect text still needs the current file pushed with the notes
  command before submission.
- Accessibility nutrition-label drafts exist for iPhone, iPad and Apple Watch.
  They cover VoiceOver, Larger Text, Reduce Motion, Dark Interface and
  Sufficient Contrast. Do not publish them until the device QA below passes.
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

Use the newest `VALID` build (`1.1.1126` is attached; substitute a newer build
if one exists).

1. Install it on a physical iPhone and iPad.
2. Run through launch, local import, playback, queue, Find, My Music, Settings,
   the Supporter sheet (Cancel, do not purchase), and remote-library browsing.
3. Repeat with VoiceOver on, a large Dynamic Type size, and Reduce Motion on.
4. Test Apple Watch sync/playback.
5. Test CarPlay if a CarPlay-equipped vehicle or head unit is available.
6. Record device, OS version, build number and pass/fail in the release issue or
   a local checklist. Do not mark QA complete based only on TestFlight upload.

## 6. Publish accessibility declarations

After step 5 passes:

1. Open **App Store Connect → Apps → Platterhead → Accessibility**.
2. Review the three drafts (iPhone, iPad, Apple Watch).
3. Publish them. If you prefer the API, the declarations are
   `accessibilityDeclarations` resources and are published with
   `attributes.publish = true`.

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

The 2026-12-07 runs regenerated all seven language sets outside the repository
in `../tonearm-screenshots` and refreshed the localized site assets. Those
uploads used the earlier set. The 1.1 target set adds `find-apple-music` and
drops Settings from the App Store upload; Settings is still generated for the
website and local use. The workflow supports `--language` / `language:` for each
locale; use it to replace each set.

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

1. Finish steps 1–8.
2. In the iOS 1.1 version, confirm:
   - build 1.1.1126 (or newer) is `VALID` and attached
   - screenshots are present for iPhone, iPad and Apple Watch in all seven
     localizations
   - each listing uses the matching `marketing/<locale>.json` metadata and its
     localized captures
   - IAP is attached
   - review attachment is present
   - review notes still say **$19.99** and describe the optional OAuth
     libraries, Podcasts and Apple Music accurately
3. Click **Add for Review** / **Submit**.
4. Do not submit the stale macOS 1.0 version.
