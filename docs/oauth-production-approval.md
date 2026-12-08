# OAuth providers — owner runbook

Status date: **2026-12-07**. Companion to
[`app-store-submission-manual.md`](app-store-submission-manual.md). It covers
the five optional OAuth file providers: fixed console values, redirect URIs,
scopes, verification, and troubleshooting. Platterhead has no account of its
own; these are optional connections to the user's own storage.

**Current status: all five providers are configured and working.** No production
approvals, allowlists, or reviewer credentials are pending. This document is
retained as the configuration and credential-rotation reference.

## 0. Provider status

| Provider | Status | Configuration |
| --- | --- | --- |
| **Google Drive** | **Working** | iOS OAuth client; Google Picker API; non-sensitive `drive.file` scope |
| **Dropbox** | **Working** | Scoped access, Full Dropbox; read-only file metadata/content scopes |
| **Microsoft OneDrive** | **Working** | Multi-tenant + personal accounts; delegated `Files.Read`, `User.Read`, `offline_access` |
| **pCloud** | **Working** | App key + secret; All folders; write access No |
| **Box** | **Working** | User OAuth app; Client ID + secret; `root_readwrite` |

## 0.1 Fixed values

| Provider | Console | Redirect URI | Permissions |
| --- | --- | --- | --- |
| Google Drive | <https://console.cloud.google.com/apis/credentials> | `com.googleusercontent.apps.723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl:/oauth2redirect` | `https://www.googleapis.com/auth/drive.file` |
| Dropbox | <https://www.dropbox.com/developers/console/apps> | `tonearm://oauth/dropbox` | `files.metadata.read`, `files.content.read`, `account_info.read` |
| Microsoft OneDrive | <https://entra.microsoft.com> | `tonearm://oauth/oneDrive` | `Files.Read`, `User.Read`, `offline_access` |
| pCloud | <https://docs.pcloud.com/my_apps/> | `tonearm://oauth/pCloud` | All folders; write access No |
| Box | <https://app.box.com/developers/console> | `tonearm://oauth/box` | `root_readwrite` |

## 1. Build precondition: all five client IDs must be compiled in

The local `Config/Secrets.xcconfig` at the time of writing has only the Google
client ID.
`scripts/generate-project.sh` turns these values into
`Sources/Features/Ingest/GeneratedOAuthCredentials.swift`; empty values make the
app show **“OAuth is not configured for …”** and block reviewer testing.

1. Fill `TONEARM_DROPBOX_CLIENT_ID`, `TONEARM_GOOGLE_DRIVE_PICKER_CLIENT_ID`,
   `TONEARM_ONEDRIVE_CLIENT_ID`, `TONEARM_PCLOUD_CLIENT_ID`,
   `TONEARM_PCLOUD_CLIENT_SECRET`, `TONEARM_BOX_CLIENT_ID`,
   `TONEARM_BOX_CLIENT_SECRET`.
2. Run `make project`; confirm the generated file has non-empty values.
3. Archive and upload a **new** build. Do not submit a build compiled before the
   four non-Google credentials were added.
4. Confirm `project.yml` registers `tonearm` for
   Dropbox/OneDrive/pCloud/Box and the Google reversed-client scheme.

Never commit `Config/Secrets.xcconfig`; never put real passwords in this file.

## 2. Google Drive — `drive.file` + Google Picker

### 2.1 Fixed values

| Field | Value |
| --- | --- |
| Application type | **iOS** |
| Bundle ID | `guru.parso.tonearm` |
| Apple Team ID | `3264Y8YUGV` |
| Client ID | `723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl.apps.googleusercontent.com` |
| Reversed scheme | `com.googleusercontent.apps.723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl` |
| Redirect | `com.googleusercontent.apps.723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl:/oauth2redirect` (derived; iOS clients have no free-text redirect field) |
| Scope | `https://www.googleapis.com/auth/drive.file` only |

Do not replace the client unless it is lost; a new ID changes the reversed
scheme and breaks existing grants.

### 2.2 Console steps

1. **Enable APIs.** Google Cloud Console → **APIs & Services → Library** → enable
   **Google Drive API** and **Google Picker API** (`picker.googleapis.com`):
   <https://console.cloud.google.com/apis/library/drive.googleapis.com>,
   <https://console.cloud.google.com/apis/library/picker.googleapis.com>.
2. **Confirm the client.** **Google Auth Platform → Clients** → the iOS client.
   Name `Platterhead iOS`; Bundle ID `guru.parso.tonearm`; Team ID
   `3264Y8YUGV`; App Store ID optional before release.
3. **Branding.** **Google Auth Platform → Branding** → App information: name
   `Platterhead`, support email `johnarleyburns@gmail.com`, developer contact.
   Under **App domain**, use the live pages and authorized domain
   `johnarleyburns.github.io`:
   - Home: <https://johnarleyburns.github.io/parso-tonearm/>
   - Privacy: <https://johnarleyburns.github.io/parso-tonearm/privacy.html>
   - Terms: <https://johnarleyburns.github.io/parso-tonearm/terms.html>

   Do not use `github.com`; ownership cannot be verified. These links are
   required for external production apps
   (<https://support.google.com/cloud/answer/15549049>).
4. **Only the Picker scope.** **Google Auth Platform → Data Access → Add or
   remove scopes** → filter `drive.file` → select
   `https://www.googleapis.com/auth/drive.file` → **Update → Save**. It must be
   listed under **Non-sensitive scopes**. Do not add `drive.readonly` or
   `drive`; the desktop/mobile Picker permits only `drive.file` and cannot
   combine it with another scope
   (<https://developers.google.com/workspace/drive/picker/guides/desktop-mobile-picker>).
5. **Publish.** **Google Auth Platform → Audience** → User type **External**.
   While **Testing**, add test users (limit 100). When ready, **Publish app** and
   confirm; status must be **In production**. Test-user authorizations and
   refresh tokens expire after seven days; publishing removes the restriction
   (<https://support.google.com/cloud/answer/15549945>).
6. **Optional brand badge.** **Branding → Verify Branding → Publish branding**
   makes the Platterhead name/logo appear. Without it only the domain is shown,
   but non-sensitive authorization still works. Do **not** submit data-access
   verification for `drive.file`; Google’s help center says verification is not
   mandatory for non-sensitive-only apps
   (<https://support.google.com/cloud/answer/13463073>).

### 2.3 Verification and CASA applicability

`drive.file` is explicitly a **non-sensitive** Drive scope; `drive`,
`drive.readonly`, `drive.metadata*` and `drive.activity*` are sensitive or
restricted (<https://developers.google.com/workspace/drive/api/guides/api-specific-auth>).
So there is no restricted-scope verification, no CASA assessment and no annual
data-access re-verification. CASA applies only to restricted-scope data reached
through a server
(<https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification>).
If the Verification Center offers **Prepare for Verification**, it is not needed
for a `drive.file`-only app; confirm Data Access contains only `drive.file`
first. This corrects the older “Prepare for Verification” instruction in the
submission manual: with `drive.file` only, data-access verification is not
required.

### 2.4 Test the published consent screen

1. Confirm **Audience = In production** and **Data Access** shows only
   `drive.file`.
2. Revoke old access at <https://myaccount.google.com/permissions>, or use an
   account that has never authorized the app. Do not test only with a test user.
3. Install the exact TestFlight/App Store build; delete existing Google Drive
   sources; add Google Drive again.
4. Consent must describe only **files you use with this app**, not “all your
   Drive files”. Pick an audio file, return to Platterhead, play it, force-quit,
   relaunch and play again. Then test cancel, multi-select and a non-audio file.
   Missing name/logo means brand verification was skipped, not that
   authorization failed.

**Caveats.** Google labels the desktop/mobile Picker as beta
(<https://developers.google.com/workspace/drive/picker/guides/overview>). A
March 2026 Google issue-tracker reply said this Picker version does not support
refresh tokens, while the current guide still shows `access_type=offline`
(<https://issuetracker.google.com/issues/322267485>). Test a cold relaunch after
token expiry; if refresh fails, raise it with Google before launch. A Workspace
admin can also block the app for their domain. Validate the Picker redirect
itself on a physical device: some `trigger_onepick` integrations need a Web
client with an HTTPS redirect, while this app uses the iOS client/reversed
scheme. If that fails, treat it as an integration issue, not an OAuth approval
issue.

## 3. Dropbox — scoped app, Full Dropbox

### 3.1 App configuration

Register **Scoped access → Full Dropbox**; scopes `files.metadata.read`,
`files.content.read`, `account_info.read`; redirect URI
`tonearm://oauth/dropbox`; public client/PKCE on. Full Dropbox is required to
browse existing music anywhere; App Folder only sees `/Apps/Platterhead`.

### 3.2 Console steps

1. <https://www.dropbox.com/developers/console/apps> → **Create app** →
   **Scoped access** → **Full Dropbox** → name `Platterhead`.
2. **Permissions** → enable the three scopes above; no write, sharing or team
   scopes. **Save changes**.
3. **Settings → OAuth 2** → **Redirect URIs** add exactly
   `tonearm://oauth/dropbox`; **Allow public clients** = **On**; copy the
   **App key** to `TONEARM_DROPBOX_CLIENT_ID`. Do not ship the App secret.
4. **Branding** → icon, description, website, privacy policy. An icon is
   required before production review; after approval the app name cannot change
   (<https://docs.dropboxapi.com/dropbox-api/docs/developer-resources/developer-guide>).
5. **Settings → App configuration → Apply for production**. Describe API usage
   and justify Full Dropbox: the user browses their own existing library, access
   is read-only, no server stores files, nothing is shared. In **Request early
   review**, give the App Store launch date, demo video/link and privacy policy.
   Standard review begins only after 50 linked users; early review is
   discretionary.
6. **Reviewer allowlist.** **Settings → Development users → Enable additional
   users** and add the review account. Development apps allow up to 500 linked
   users; at 50 a two-week clock starts, after which linking freezes until
   approval. Unlinking does not unfreeze it.

### 3.3 Redirect-URI caveat

Dropbox’s OAuth reference says code-flow redirect URIs must be HTTPS except
`localhost` (<https://docs.dropboxapi.com/dropbox-api/docs/get-started/authorization>).
Dropbox staff confirm that the **PKCE** code flow accepts a custom scheme
(<https://community.dropbox.com/en/discussion/735146/ios-17-x-can-no-longer-login-and-allow-dropbox-access-on-app>),
and the console is expected to accept `tonearm://oauth/dropbox`; this is not in
the reference, so test the exact build. If rejected, treat Dropbox as a release
blocker until an HTTPS bridge or code change is made.

### 3.4 Test and failures

Test with the **reviewer account**, not the owner: the owner always works on a
development app. Consent should show read-only metadata/content and basic
profile access. “App not approved” means the account is not allowlisted or
production is not approved; redirect mismatch is exact-match. If Full Dropbox is
refused, App Folder cannot support the current UX; the Dropbox Chooser is a code
change. If early review is refused, either ship with Dropbox described as
limited/allowlisted or defer it; do not claim general availability.

## 4. Microsoft OneDrive / Entra ID

### 4.1 App configuration

Supported account types **Any Entra ID tenant + Personal Microsoft accounts**
(required by `/common`); platform **Mobile and desktop applications**; redirect
`tonearm://oauth/oneDrive`; delegated `Files.Read`, `User.Read`,
`offline_access`; public client/PKCE with **Allow public client flows = Yes**;
no secret.

### 4.2 Console steps

1. <https://entra.microsoft.com> → **Entra ID → App registrations → New
   registration**. Name `Platterhead`; account types **Any Entra ID tenant +
   Personal Microsoft accounts**; leave Redirect URI blank; **Register**.
2. **Authentication → Add a platform → Mobile and desktop applications** → add
   **Custom redirect URI** exactly `tonearm://oauth/oneDrive`. Do not use
   **iOS/macOS**; it generates `msauth.<bundle-id>://auth`, which the app does
   not use. Set **Allow public client flows = Yes**; **Save**. An
   `AADSTS50011` error means this URI is not an exact match.
3. **API permissions → Add a permission → Microsoft Graph → Delegated** → add
   `Files.Read`, `User.Read`, `offline_access`. `User.Read` is usually
   pre-added. No application permissions. `Files.Read` is a read-only delegated
   file scope and does not require admin consent
   (<https://learn.microsoft.com/graph/permissions-reference#filesread>).
4. **Branding & properties**: display name, logo, homepage, privacy, terms,
   publisher domain. The `johnarleyburns.github.io` pages can be reused.
5. **No secret.** Do not create a client secret; this is a public client.

### 4.3 Production, consent and publisher verification

Microsoft has no app-review or “publish” step; the app is available once
configured. Publisher verification is optional and requires a verified Microsoft
AI Cloud Partner Program account, a verified publisher domain, and specific admin
roles (<https://learn.microsoft.com/entra/identity-platform/publisher-verification-overview>).
Without it users may see “unverified”, which is expected.

A tenant admin can disable user consent, so work accounts may need admin
approval; personal accounts are unaffected. Microsoft’s **risk-based step-up
consent** can also block new, unverified multitenant apps requesting more than
basic profile access in some tenants; `Files.Read` qualifies
(<https://learn.microsoft.com/entra/identity/enterprise-apps/configure-risk-based-step-up-consent>).
This is an enterprise limitation, not a consumer OneDrive blocker.

## 5. pCloud — app key + secret

### 5.1 App configuration

Console <https://docs.pcloud.com/my_apps/>; redirect `tonearm://oauth/pCloud`;
folder access **All folders**, write access **No**; authorization code with
client secret (no PKCE). There is no read/write scope list; the only optional
`permissions` value is `manageshares`, which should not be requested.

### 5.2 Registration steps

1. Sign in at <https://docs.pcloud.com/my_apps/> → **New app** / **Create new
   app**.
2. Fill name `Platterhead`, publisher, description, optional icon, redirect URI
   `tonearm://oauth/pCloud`. If the form asks for folder access, choose **All
   folders**; write access **No**. pCloud’s own Swift SDK uses a custom scheme,
   so this URI shape is supported (<https://pcloud.github.io/swift-sdk/intro>).
3. Copy **App key** and **App secret** to `TONEARM_PCLOUD_CLIENT_ID` /
   `TONEARM_PCLOUD_CLIENT_SECRET`. The token exchange requires the secret; the
   app uses the confidential-client code flow (no PKCE)
   (<https://docs.pcloud.com/methods/oauth_2.0/oauth2_token.html>). An
   `invalid_client` error means the secret is missing or wrong.
4. Leave implicit grant off; the app uses the code flow.
5. **If “New app” is unavailable:** pCloud’s public docs do not describe this,
   but multiple 2026 developer reports say creation was temporarily limited and
   support created apps manually. Email `support@pcloud.com` with app name, **All
   folders**, write access **No**, and purpose. Treat this as an operational
   risk, not documented policy.

### 5.3 Production and review caveats

pCloud publishes **no** production-review or publishing gate. Once the app
exists, any pCloud user can authorize it; there is no “apply for production”
step. This is an absence of documented process, not a guarantee; ask support for
written confirmation if launch depends on it. pCloud tokens do not expire and
there is no refresh token, so handle re-authorization after revocation.

pCloud has US and EU data centres. The callback returns `hostname` and
`locationid`; the app must use the returned host. Test both a US account
(`api.pcloud.com`) and an EU account (`eapi.pcloud.com`)
(<https://docs.pcloud.com/methods/oauth_2.0/authorize.html>).

## 6. Box — OAuth 2.0 User app

### 6.1 App configuration

Create a **User** (OAuth 2.0) app, not Server; redirect `tonearm://oauth/box`;
application scope **Read and write all files and folders stored in Box**
(`root_readwrite`); the app uses a confidential client with secret (no PKCE).
CORS is not needed for a native app.

### 6.2 Console steps

1. <https://app.box.com/developers/console> → **New App** → **User** →
   **Create**; name `Platterhead`.
2. **Configuration → OAuth 2.0 Credentials**: copy Client ID/Secret to
   `TONEARM_BOX_CLIENT_ID` / `TONEARM_BOX_CLIENT_SECRET`. Under **OAuth 2.0
   Redirect URI** add exactly `tonearm://oauth/box`.
3. **Configuration → Application Scopes** → select **Read and write all files
   and folders stored in Box**. Box requires the write scope to download file
   content; `root_readonly` can list files but downloads fail with `403
   access_denied_insufficient_permissions`
   (<https://developer.box.com/guides/api-calls/permissions-and-errors/scopes/>).
   Do not select admin, user-management or enterprise scopes. The app never
   writes, renames, moves or shares files; say so in review notes. A `403` on
   download means `root_readwrite` is missing or the app was not re-authorized.
4. **Save changes.** Scope changes do not affect existing grants; re-authorize.
5. **Enablement.** Free Box developer accounts are authorized automatically.
   Enterprise accounts may require an admin/co-admin to enable the app by Client
   ID under **Admin Console → Platform → Platform Apps → Add**. If **Disable
   unpublished apps by default** is on, the app stays disabled until enabled
   (<https://developer.box.com/guides/authorization/platform-app-approval>).
6. **Publishing is optional.** **Publishing** tab → Box Integrations listing is
   a Box Partner review, not a requirement for OAuth use
   (<https://developer.box.com/guides/applications/integrations>).

### 6.3 Production and review caveats

Box has no review or approval gate for an OAuth app used directly by users; it is
usable once configured, except for per-enterprise enablement. There is no App
Store URL requirement and no need to wait for Box Integrations. Box’s setup guide
says HTTPS/localhost
(<https://developer.box.com/guides/authentication/oauth2/oauth2-setup>), but its
iOS SDK documents custom schemes
(<https://github.com/box/box-ios-sdk/blob/main/docs/Authentication.md>); test
`tonearm://oauth/box`. If rejected, the
`boxsdk-<clientID>://boxsdkoauth2redirect` form requires a code/config change.

The trade-off is `root_readwrite`: Box shows “read and write all files and
folders” on consent even though Platterhead only reads. Explain this in review
notes and the privacy policy. A Box admin may still refuse to enable it; that is
a customer decision, not a global pre-approval.

## 7. App Store review evidence

App Review Information is reviewer-only. Leave **Sign-in required** off:
Platterhead has no account and is fully usable via **Skip for now**. The live
Review Notes describe the five OAuth providers and state that each connection is
made directly between the device and the provider. If reviewer credentials are
attached, keep them in the attachment and out of public metadata.

The integrations are optional and do not gate local playback, bundled tracks,
archive.org, Jamendo, Subsonic/Navidrome, WebDAV, Jellyfin, Emby or Plex.

## 8. OAuth pre-submission checklist

- [x] All five client IDs/secrets compiled in; build 1126 uploaded and attached
      to iOS 1.1.
- [x] Google: Drive + Picker APIs; only `drive.file`; published consent tested.
- [x] Dropbox: Full Dropbox; three read scopes; `tonearm://oauth/dropbox`;
      PKCE/public client; working.
- [x] Microsoft: multi-tenant + personal; `tonearm://oauth/oneDrive`;
      `Files.Read`/`User.Read`/`offline_access`; public client; working.
- [x] pCloud: All folders/no write; `tonearm://oauth/pCloud`; key + secret;
      working.
- [x] Box: User app; `root_readwrite`; `tonearm://oauth/box`; working.
- [x] App Review: Sign-in required off; notes describe the available providers.

## 9. What to add next (source coverage)

The companion research report
[`source-coverage-research.md`](source-coverage-research.md) evaluates 27
additional cloud, object-storage, NAS, LAN and streaming sources. Its
priority recommendation is:

- **P0:** S3-compatible object storage (AWS S3, Cloudflare R2, Backblaze B2,
  MinIO, Wasabi) — one connector, no OAuth, full read-only streaming.
- **P1:** SMB (after the LGPL dynamic-linking review), Synology DSM, SFTP.
- **P2:** DLNA/UPnP (multicast entitlement or manual URL first), MEGA.
- **P3 / decline for now:** NFS, a native QNAP API, Proton Drive (no public
  auth yet), Jottacloud, SoundCloud (terms conflict), Bandcamp/FMA/YouTube Music
  (no usable public API), and the DRM streaming services (Apple Music, Spotify,
  Tidal, Qobuz, Deezer).

The report includes official documentation links, auth models, licensing/App
Store risks, effort estimates and iOS-specific pitfalls for each candidate.
