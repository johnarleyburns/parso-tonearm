# App Store review readiness — Platterhead

Audit date: 2026-11-30 · Build source: `main` after PR #485

This is the submit/review checklist for the iPhone app plus its Watch, widget,
Share, Siri and CarPlay surfaces. Code-side findings are fixed in the associated
PR; owner/App Store Connect actions are listed separately.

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
- Public privacy policy: <https://johnarleyburns.github.io/parso-tonearm/>.
  The same policy is reachable in-app at Settings → About → Privacy Policy.
- OAuth connections are for the user's own file providers, not a Platterhead
  account, so Guideline 4.8 does not apply as a primary-account login. State
  this in Review Notes.

### Purchases

- The only purchase is the optional **Contribute to Development** consumable
  (`guru.parso.tonearm.support.dev`, $9.99 in the local StoreKit config). It
  unlocks nothing and is a tip, which Guideline 3.1.1 permits via in-app
  purchase. Consumables have nothing to restore.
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
  catalog, so a new English literal fails CI. Non-English entries remain marked
  `needs_review` until a native-speaker pass.

## Screenshots

`scripts/generate-app-store-screenshots.sh` (and the **App Store Screenshots**
workflow) build a Debug app and capture deterministic iPhone and iPad sets in
light and dark mode: Listen, My Music (Songs), Find, Creative Commons, Now
Playing, Settings and the attempted-contribution confirmation on both devices. Separate
watchOS and CarPlay jobs capture both watch screens and a 1920×1080 CarPlay
surface. Every mode runs on its own macOS runner. Locally the script writes to
the sister directory `../tonearm-screenshots` (outside this repository). The
workflow runs after a successful `iOS Build & TestFlight` run and uploads the
per-mode and combined artifact bundles. Review the generated images for
accidental explicit Jamendo chart titles/artwork before uploading them to App
Store Connect.

The attempted-purchase capture must never start StoreKit. Like
`../parso-voxglass`, the app first shows its own `PurchaseConfirmationSheet`
(price, what it supports, Continue/Cancel); StoreKit's purchase sheet and the
Apple Account prompt begin only after Continue. Capturing after a direct
`purchase()` call is what previously produced an Apple sign-in screenshot.
The Now Playing capture plays the bundled CC0 ocean loop so its timer and
progress are genuinely moving even when a live Jamendo stream is still
resolving; every other screen keeps the live Creative Commons chart content.

## Owner actions before submission

1. Confirm the Paid Apps Agreement, tax and banking information are active in
   App Store Connect.
2. Create/verify `guru.parso.tonearm.support.dev` as a **Consumable** IAP, add
   its review screenshot, and attach it to the submitted version.
3. Confirm App Privacy answers are **Data Not Collected** and tracking is off.
4. Verify the Support URL and Privacy Policy URL in App Store Connect.
5. Submit the provider OAuth apps (Dropbox, Google Drive, OneDrive, pCloud, Box,
   Yandex.Disk) for production approval; until then only allowlisted accounts
   can connect those providers.
6. Test the exact TestFlight build on a device with VoiceOver at a large
   Dynamic Type size, Reduce Motion on, and CarPlay if available.
7. Complete the App Store accessibility nutrition labels and age rating. Music
   category, 4+ is a reasonable starting assessment for a player with no
   built-in social/UGC feed; revisit if curated content changes.

## Review Notes (paste into App Store Connect)

> Platterhead is a music player for the user's own files and public-domain /
> Creative Commons libraries. No account or sign-in is required. On first launch
> you can tap **Skip for now**; three public-domain ambient tracks are bundled
> and playable offline. To try remote libraries, the onboarding screen offers
> public-domain archive.org items and two demo servers:
> Navidrome `https://demo.navidrome.org` (demo/demo) and Jellyfin
> `https://demo.jellyfin.org/stable` (demo, blank password). These third-party
> demos may be unavailable; the bundled tracks and local-file import do not
> depend on them.
>
> The only in-app purchase is the optional **Contribute to Development**
> consumable tip. It unlocks nothing; every feature is free, so there is no
> restore flow.
>
> There is no social feed, public profile, or user-generated content shared
> between users; each library stays private to the device.
>
> CarPlay voice search is optional, runs only with an on-device Speech model,
> and asks for microphone and Speech Recognition permission only when the user
> starts it. Siri control is optional.
> The app talks to archive.org, Jamendo, Apple's artwork search, and only the
> remote libraries the user explicitly connects.
>
> Privacy Policy: https://johnarleyburns.github.io/parso-tonearm/
> Support: https://github.com/johnarleyburns/parso-tonearm

## Residual review risks

- Third-party demo servers and OAuth provider review status are outside the app
  binary. Review notes name the demos and make clear the bundled content works
  without them.
- CarPlay and Siri require the app's approved entitlements; they are not needed
  to evaluate the core player.
- The consumable tip is intentionally not restorable. If the product is ever
  changed to a non-consumable, add a Restore Purchases path in the same change.
