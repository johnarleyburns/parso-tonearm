# App Store submission — manual steps

Status date: **2026-12-07**. This is the owner checklist for the items that
cannot be completed through the App Store Connect API. It complements
[`app-store-review.md`](app-store-review.md).

## Already completed through the API

- Build **`1.1.1126`** (accepted 2026-12-07) is attached to the **iOS 1.1**
  version and is `VALID` and not expired. Confirm it is still attached
  immediately before submission; attach a newer main build if one exists.
  App Store Connect requires the build's marketing version (`1.1...`) to match
  the App Store version.
- The 2026-12-07 light/dark screenshot runs regenerated all seven languages.
  Each 1.1 localization (`en-US`, `de-DE`, `es-ES`, `fr-FR`, `ja`, `pt-BR`,
  `zh-Hans`) has 10 iPhone 6.9", 10 iPad 13" and 4 Apple Watch 46mm screenshots,
  all `COMPLETE` with real album artwork. CarPlay screenshots remain local
  because App Store Connect has no CarPlay screenshot display type.
- The app record has age rating **FOUR_PLUS**, categories **MUSIC** and
  **ENTERTAINMENT**, and content rights `USES_THIRD_PARTY_CONTENT`.
- `guru.parso.tonearm.support.dev` is a **$19.99 Consumable**, is
  `READY_TO_SUBMIT`, and has a 279-character review note. Confirm its App Review
  screenshot in the web UI; the public API does not return it.
- App Review notes are 3703 characters and contain the purpose/audience, setup
  instructions, exactly the 12 shipped remote libraries, external services,
  regional consistency, content rights and the OAuth approval disclosure. They
  no longer mention Yandex.Disk or SMB.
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

## 7. OAuth provider production approval

The exact console paths, fields and reviewer-evidence steps for all five OAuth
providers are in [`oauth-production-approval.md`](oauth-production-approval.md).


The cloud-drive integrations are optional. Google Drive now uses the
non-sensitive `drive.file` scope with Google Picker and does not need
restricted-scope verification or CASA. Until another provider approves the app,
only accounts explicitly allowlisted in that provider's developer console can
sign in. The app remains fully usable with local files, bundled CC0 tracks,
archive.org, Jamendo, Subsonic/Navidrome, WebDAV, Jellyfin, Emby and Plex.

**Short answer:** Google Drive's `drive.file` Picker flow can be published
without restricted-scope review or CASA. You can pursue production approval
before launch for Dropbox (with an early-review request), Microsoft OneDrive,
pCloud and Box. None of those require the app to be live on the App Store.

### Can approval happen before the App Store release?

| Provider | Before App Store release? | App Store URL required? | What to do |
| --- | --- | --- | --- |
| Google Drive | **Yes** | No | Publish the OAuth app to production. `drive.file` is non-sensitive, so no restricted-scope verification or CASA is required. Add the Picker API, select files rather than folders, and test the published consent screen. |
| Dropbox | **Yes, with early review** | No | Apply for production in the App Console and use the **Request early review** field. Standard review otherwise waits for 50 linked users. |
| Microsoft OneDrive | **Yes** | No | No review for delegated `Files.Read`; publisher verification is optional and needs an MPN ID. |
| pCloud | **Yes** | No | Register the app in My Apps; pCloud does not document a separate production-review gate. Confirm limits with pCloud support. |
| Box | **Yes** | No | Free developer OAuth apps are authorized automatically; enterprise admins may need to enable the app. Listing in Box Integrations is optional. |

**Bottom line:** Apple App Store release is not an official prerequisite for
Google, Dropbox, Microsoft, pCloud or Box. You can pursue production approval
before launch.

### Exact console steps and links

**Google Drive**

1. Google Cloud Console → APIs & Services → OAuth consent screen.
2. User type **External**; fill app name, support email, app homepage, privacy
   policy and authorized domains. Use only `johnarleyburns.github.io` URLs:
   - Home page: <https://johnarleyburns.github.io/parso-tonearm/>
   - Privacy policy: <https://johnarleyburns.github.io/parso-tonearm/privacy.html>
   - Terms of service: <https://johnarleyburns.github.io/parso-tonearm/terms.html>
   - Authorized domain: `johnarleyburns.github.io`

   Do not use a `github.com` URL on the consent screen. You cannot verify
   ownership of `github.com`, so Google will refuse to save the page with
   “Missing domain: github.com.”
3. Enable both the **Google Drive API** and **Google Picker API**
   (`picker.googleapis.com`).
4. Add only the non-sensitive Picker scope used by the app
   (`https://www.googleapis.com/auth/drive.file`). Do not add
   `drive.readonly`; Platterhead no longer asks for folder-wide Drive access.
5. Confirm the iOS OAuth client uses bundle ID `guru.parso.tonearm` and team ID
   `3264Y8YUGV`, and that the reversed redirect scheme matches
   `com.googleusercontent.apps.723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl`.
6. Publish the app to production, then click **Prepare for Verification**.
7. Provide the scope justification and a demo video showing the Google Picker
   file selection and playback flow.
8. Because `drive.file` is non-sensitive, no restricted-scope review or CASA
   assessment is required. Submit. Reference:
   <https://support.google.com/cloud/answer/13461325>.

**Dropbox**

1. Dropbox App Console → the Platterhead app → **Settings**.
2. Confirm the app icon, branding, scopes and redirect URI.
3. Click **Apply for production**.
4. Complete the production form and put the pre-launch explanation and demo
   evidence in **Request early review**.
5. Reference:
   <https://www.dropbox.com/developers/reference/developer-guide#app-permissions>.

**Microsoft OneDrive**

1. Microsoft Entra admin center → App registrations → Platterhead.
2. Confirm the delegated Microsoft Graph permission `Files.Read`.
3. For the verified-publisher badge, add the Microsoft Partner Network ID under
   **Branding & properties**. This is optional; without it users see
   “Unverified” on consent.
4. Reference:
   <https://learn.microsoft.com/entra/identity-platform/publisher-verification-overview>.

**pCloud**

1. pCloud App Console → **My Apps** → Platterhead.
2. Confirm the app key, redirect URIs and permissions.
3. Contact pCloud developer support if the app is limited or you need a
   production review; pCloud's public documentation does not describe a
   separate review queue.
4. Reference: <https://docs.pcloud.com/>.

**Box**

1. Box Developer Console → Platterhead → **Configuration** → OAuth 2.0
   credentials.
2. Free developer accounts are authorized automatically. If an enterprise
   admin has disabled unpublished apps, use the **Enablement** tab to request
   approval from that Box admin.
3. Listing in Box Integrations is optional; use the **Publishing** tab if you
   want a public Box listing.
4. Reference:
   <https://developer.box.com/guides/authorization/platform-app-approval>.

## 8. Screenshots

The 2026-12-07 runs regenerated all seven language sets outside the repository
in `../tonearm-screenshots` and refreshed the localized site assets. All seven
App Store localization sets are already uploaded and `COMPLETE`. The workflow
supports `--language` / `language:` for each locale; use it only if a set must be
replaced.

1. Open the iOS 1.1 version → a localization → App Store screenshots.
2. Replace the iPhone 6.9" set with `iphone-light-` and `iphone-dark-`
   `listen`, `now-playing`, `my-music`, `find` and `settings` (10 total).
3. Replace the iPad 13" set with the matching `ipad-light-`/`ipad-dark-` files
   (10 total).
4. Replace the Apple Watch 46mm set with `watch-light-`/`watch-dark-`
   `home` and `player` (4 total).
5. Do not upload `find-creative-commons`, `support-purchase` or the CarPlay
   images: the first two would exceed the 10-per-set limit, and App Store
   Connect has no CarPlay display type.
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
   - review notes still say **$19.99** and disclose the OAuth status
3. Click **Add for Review** / **Submit**.
4. Do not submit the stale macOS 1.0 version.
