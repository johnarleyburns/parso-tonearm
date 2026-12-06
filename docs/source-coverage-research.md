# Source coverage research: additional OAuth/cloud/media-server sources (2026)

**Date:** 2026-12-06 · **Repo:** `parso-tonearm` (Platterhead, `guru.parso.tonearm`)

**Scope.** Official APIs, SDKs, and protocols for sources that would materially improve coverage for a self-hosted/owned-music audience. Current providers (archive.org, Jamendo, Dropbox, Google Drive, OneDrive, pCloud, Box, Subsonic/Navidrome/Ampache/Funkwhale, WebDAV, Jellyfin, Emby, Plex) are treated as covered; legacy Yandex.Disk/SMB rows as decode-only. Effort is rough engineer-weeks for one experienced iOS engineer reusing the existing provider abstraction and Keychain store. Not legal advice.

**Confidence tags:** **[V]** official spec/docs/source checked 2026-12-06; **[L]** strong inference/secondary sources; **[U]** conflicting or undocumented.

## Summary priority table

| Candidate | Auth | Full audio? | Effort | Priority | Recommendation |
|---|---|---|---|---|---|
| **S3-compatible** (AWS, R2, B2, MinIO, Wasabi) | SigV4 keys | Yes | 2–4 wk | **P0** | One connector covers all five. |
| **SMB** (libsmb2/AMSMB2) | User/password, NTLMv2 | Yes | 3–5 wk + legal | **P1** | Restore after LGPL review. |
| **Synology DSM** | User/password + OTP | Yes | 2–3 wk | **P1** | Direct DSM; QuickConnect later. |
| **SFTP** | Password/key | Yes | 3–4 wk | **P1** | Citadel is a clean MIT path. |
| **FTPS** | User/password | Yes | 2–3 wk | **P3** | Only with SFTP; low demand. |
| **DLNA/UPnP** | None | Yes | 4–6 wk | **P2** | Manual URL first; SSDP later. |
| **NFS** | User/Kerberos | Not practical | 6+ wk | **P3** | Decline. |
| **QNAP QTS** | WebDAV/SMB | Yes | 0 | **P3** | Use existing WebDAV/SMB. |
| **MEGA** | Email/password + 2FA | Yes | 4–6 wk | **P2** | Good demand, heavy SDK. |
| **Proton Drive** | None yet | No | 0 | **P3** | Watch SDK GA. |
| **Yandex.Disk** | OAuth | Yes | 1–2 wk | **P3** | Keep legacy only. |
| **Koofr** | OAuth/app password | Yes | 1–2 wk | **P3** | WebDAV covers it. |
| **Jottacloud** | Unofficial token | Yes, fragile | 2–3 wk | **P3** | No official API. |
| **SoundCloud** | OAuth 2.1 PKCE | Playable/preview | 2–3 wk | **P3** | Terms conflict; decline. |
| **Bandcamp** | Partner OAuth | No | 0 | **P3** | No catalog API. |
| **Free Music Archive** | None | No | 0 | **P3** | API shut down. |
| **ccMixter** | None | Yes | 1 wk | **P3** | Low incremental value. |
| **Apple Music** | MusicKit | DRM only | 3–4 wk | **P3** | Product mismatch. |
| **Spotify** | OAuth | No | 2 wk metadata | **P3** | Metadata only; policy risk. |
| **Tidal** | OAuth 2.1 | Previews only | 2 wk metadata | **P3** | Full playback partner-only. |
| **Qobuz** | Partner keys | Partner-only | 0 | **P3** | No public API. |
| **Deezer** | OAuth | 30 s only | 1–2 wk metadata | **P3** | No full tracks. |
| **YouTube Music** | Google OAuth | No | 0 | **P3** | No official API. |
| **MPD** | Password | No (control only) | 1 wk control | **P3** | Not a library source. |
| **Koel** | Subsonic | Yes | 0 | **P3** | Covered by Subsonic. |
| **Airsonic** | Subsonic | Yes | 0 | **P3** | Covered by Subsonic. |
| **Astiga** | Subsonic | Yes | 0 | **P3** | Covered by Subsonic. |
| **Audiobookshelf** | Bearer/JWT | Audiobooks only | 2–3 wk | **P3** | Only if audiobook scope. |

**Priority key:** **P0** build next; **P1** high value, de-risk first; **P2** backlog/niche; **P3** watch/decline/already covered/blocked.

---

## 1. Object storage

### S3-compatible object storage (AWS S3, Cloudflare R2, Backblaze B2, MinIO, Wasabi)

**What/why.** The de facto standard for self-hosted music archives and seedboxes: one bucket is reachable anywhere without exposing a home server, and one protocol covers five major providers.

**API/docs.** AWS S3 REST <https://docs.aws.amazon.com/AmazonS3/latest/API/Welcome.html> and SigV4 <https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-authenticating-requests.html>; R2 <https://developers.cloudflare.com/r2/api/s3/>; B2 <https://www.backblaze.com/docs/cloud-storage-s3-compatible-api>; MinIO <https://docs.min.io/aistor/developers/s3-api-compatibility/>; Wasabi <https://docs.wasabi.com/apidocs/wasabi-api>. AWS SDK for Swift is Apache-2.0 (<https://github.com/awslabs/aws-sdk-swift>), but a small in-app SigV4 signer is lighter.

**Auth/storage.** SigV4 access key + secret (optional session token), stored in Keychain. Recommend a read-only policy (`ListBucket`, `GetObject`); no OAuth/account.

**Browse/stream.** `ListObjectsV2` with delimiter `/` gives folder-like prefixes; `HeadObject` gives size/type; `GetObject` supports Range. Play via short-lived presigned GET URLs (AWS allows up to 7 days with IAM credentials). Full audio, no DRM. One connector needs endpoint, region, bucket, optional prefix, and path-style toggle.

| Provider | Endpoint / region | Notes |
|---|---|---|
| AWS S3 | Regional; virtual-hosted or path-style | Mature; presigned GET; read-only IAM policy. |
| Cloudflare R2 | `<account>.r2.cloudflarestorage.com`, region `auto` | No egress fees; presigned URLs supported. |
| Backblaze B2 | `s3.<region>.backblazeb2.com` | Presigned URLs; some ACL/tagging features unsupported. |
| MinIO | Self-hosted, often path-style | May use private CA/self-signed cert; server is AGPLv3, client unaffected. |
| Wasabi | Region-specific | Bit-compatible S3; region endpoint matters for writes. |

**Terms/App Store.** No special risk: reading the user's own storage. SDK Apache-2.0 or custom code. Ordinary provider terms; credential handling is the real risk.

**Effort/priority.** **2–4 wk. P0.** Best coverage-per-effort item.

**Pitfalls.** `AVPlayer` cannot reliably set custom auth headers; use presigned URLs. Clock skew causes `SignatureDoesNotMatch`; handle `301/307` region redirects; URL-encode canonical query exactly; paginate `ListObjectsV2`; let users type the bucket (some providers disable `ListBuckets`); do not silently disable TLS validation for self-signed MinIO. **[V]** API/auth; **[L]** provider edge cases.

---

## 2. LAN and NAS file protocols

### SMB (libsmb2/AMSMB2)

**What/why.** Native sharing on Windows, most NAS boxes (Synology, QNAP, TrueNAS, Unraid), and routers. Retiring SMB left a major gap for users who want a music share without installing WebDAV or a media server.

**API/docs.** [MS-SMB2] <https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-smb2/5606ad47-5ee0-437a-817e-70c366052962>; libsmb2 <https://github.com/sahlberg/libsmb2>; AMSMB2 <https://github.com/amosavian/AMSMB2>; Apple local-network privacy <https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy>.

**Auth/storage.** Username/password (NTLMv2), optional domain/guest; Kerberos only if libsmb2 is built with it. Keychain storage; no OAuth. libsmb2 supports SMB3 signing/encryption.

**Browse/stream.** Yes: enumerate shares, list folders, read at offsets, stream full audio. No DRM. Wrap reads in `AVAssetResourceLoaderDelegate` (or cache first) because there is no HTTP URL.

**Terms/App Store.** The gate is **LGPL-2.1**: AMSMB2's wrapper is MIT, but its README says the static link to libsmb2 makes the combined project LGPL-2.1 and requires dynamic linking for App Store distribution. SPM defaults to static linking, so naive integration is a licence problem. Options: build libsmb2 as an embedded dynamic XCFramework, write a thin wrapper, or get counsel on LGPL relinking on iOS. App Store has accepted SMB apps (Infuse, FileBrowser, Documents); the risk is legal, not categorical rejection. **[V]** licence text; **[U]** App Store legal acceptance.

**Effort/priority.** **3–5 wk + legal. P1.** Restore if dynamic linking is acceptable; otherwise keep legacy rows and steer users to WebDAV/SFTP.

**Pitfalls.** No public SMB client API in the iOS SDK. `NSLocalNetworkUsageDescription` required. TCP 445 blocked on many public networks; SMB1-only NAS is insecure/unsupported; handle sleep/wake reconnect, DFS, Unicode, large directories, clock skew. SMB3 encryption may affect export-compliance answers.

### DLNA/UPnP

**What/why.** Built into many NAS boxes, routers, and TVs; zero-config LAN browsing for users who do not want WebDAV or a media server.

**API/docs.** UPnP Device Architecture 2.0 <https://upnp.org/specs/arch/UPnP-arch-DeviceArchitecture-v2.0.pdf>; ContentDirectory:4 <https://upnp.org/specs/av/UPnP-av-ContentDirectory-v4-Service.pdf>; AVTransport:3 <https://upnp.org/specs/av/UPnP-av-AVTransport-v3-Service-20101231.pdf>; DLNA overview <https://www.dlna.org/>.

**Auth/storage.** None; unauthenticated LAN. No credentials.

**Browse/stream.** SSDP discovery → device description → `ContentDirectory.Browse` → parse DIDL-Lite → play the `res` URL over HTTP. Full audio; some servers transcode/low-bitrate. No DRM.

**Terms/App Store.** UPnP specs are public; DLNA certification/logo is a separate programme and unnecessary for an unbranded client. The App Store gate is Apple's restricted **multicast entitlement** for SSDP (`com.apple.developer.networking.multicast`); without it, discovery fails on device. Manual URL browsing can ship without it. <https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.multicast>

**Effort/priority.** **4–6 wk. P2.** Manual URL + ContentDirectory first; SSDP only if entitlement approved.

**Pitfalls.** Multicast approval; simulator does not reflect device local-network privacy; SSDP is flaky across VLANs/APs; DIDL-Lite/namespace quirks; unstable object IDs; no auth/remote access; folder-based rather than tag-based.

### SFTP / FTPS

**What/why.** SFTP is standard for seedboxes, Linux servers, and NAS; FTPS remains on legacy hosting. Both give direct file access without a media server and fit the owned-files model.

**API/docs.** SFTP draft <https://datatracker.ietf.org/doc/html/draft-ietf-secsh-filexfer-13>; Citadel MIT <https://github.com/orlandos-nl/Citadel>; SwiftNIO SSH Apache-2.0 <https://github.com/apple/swift-nio-ssh>; FTPS RFC 4217 <https://datatracker.ietf.org/doc/html/rfc4217>; libcurl <https://curl.se/libcurl/>.

**Auth/storage.** SFTP: password or public key (Ed25519/RSA), optional keyboard-interactive/2FA; Keychain. FTPS: username/password, explicit/implicit TLS; Keychain. No OAuth.

**Browse/stream.** SFTP: Citadel exposes `openSFTP`, `listDirectory`, `openFile`, chunked reads; serve Range via resource loader. FTPS: libcurl `LIST`/`MLSD` + `RETR` with `REST` offsets. Full audio, no DRM.

**Terms/App Store.** Citadel MIT, NIOSSH Apache-2.0, libcurl MIT-like: compatible. The real issue is **export compliance**: SSH/FTPS add bundled encryption beyond HTTPS; Platterhead currently declares `ITSAppUsesNonExemptEncryption=false`, so revisit that answer with counsel. App Store accepts SFTP/FTPS file managers.

**Effort/priority.** **SFTP 3–4 wk, P1; FTPS 2–3 wk, P3.** SFTP first; FTPS only on demand.

**Pitfalls.** Verify host keys explicitly. Citadel's README notes RSA auth currently lives in a NIOSSH fork; prefer Ed25519 and test keyboard-interactive. Large directories/high latency need cancellation/pagination. Background SFTP is limited; resource-loader seeking needs careful range handling. FTPS passive mode/self-signed certs are common.

### NFS

**What/why.** Common in Linux homelabs/enterprise NAS; a user with an NFS-only export may want direct access without SMB/WebDAV. Rare on consumer iOS and usually behind a VPN.

**API/docs.** No public NFS client API in the iOS SDK. Practical userspace option: libnfs (LGPL-2.1-or-later) <https://github.com/sahlberg/libnfs>. NFSv3/v4, RPC/XDR, optional Kerberos.

**Auth/storage.** NFSv3 typically host/IP-based exports (no user password); NFSv4 can use Kerberos/AUTH_SYS. iOS cannot join a Kerberos realm like a desktop. Little to store locally beyond server/export.

**Browse/stream.** Technically libnfs can list/read and full audio would work, but RPC/portmapper/NFSv4 state/Kerberos is a large project with poor demand. No DRM.

**Terms/App Store.** libnfs LGPL-2.1-or-later has the same dynamic-linking/App Store ambiguity; complexity is the bigger deterrent.

**Effort/priority.** **6+ wk. P3 — decline.** SMB/SFTP/WebDAV cover the same users.

**Pitfalls.** No system NFS mount; RPC ports/firewalls; NFSv4 Kerberos impractical without MDM; background/sleep interrupts; LGPL. **[L]** no public iOS NFS API.

---

## 3. NAS vendor APIs

### Synology DSM / QuickConnect

**What/why.** Synology is one of the most common home NAS brands; users want direct `music`-share browsing with 2FA, without enabling WebDAV.

**API/docs.** FileStation official API PDF <https://global.download.synology.com/download/Document/Software/DeveloperGuide/Package/FileStation/All/enu/Synology_File_Station_API_Guide.pdf>; DSM Login Web API PDF <https://global.download.synology.com/download/Document/Software/DeveloperGuide/Os/DSM/All/enu/DSM_Login_Web_API_Guide_enu.pdf>; KB <https://kb.synology.com/en-global/DG/DSM_Login_Web_API_Guide/3>; QuickConnect <https://www.synology.com/en-global/dsm/feature/quickconnect>.

**Auth/storage.** `SYNO.API.Auth` v6/7 username/password + optional OTP (`otp_code`), returns `_sid` and `SynoToken`; store in Keychain. 2FA/device tokens supported. No OAuth. QuickConnect is a relay; I found no official public QuickConnect API docs — direct DSM/DDNS is the reliable path. **[U]** QuickConnect.

**Browse/stream.** `SYNO.FileStation.List` (`list_share`, `list`), `SYNO.FileStation.Info`, `SYNO.FileStation.Download`. Full audio, no DRM. AudioStation metadata endpoints exist but are not in the official FileStation guide; parse tags client-side instead.

**Terms/App Store.** Public API guides; no SDK fee. Normal App Store/local-network rules. Review Synology terms for API/trademark use; QuickConnect may have separate terms.

**Effort/priority.** **2–3 wk direct DSM, P1. QuickConnect +2–4 wk uncertain, P3.**

**Pitfalls.** DSM 6 vs 7 API versions; `entry.cgi` paths; `SynoToken` CSRF; self-signed certs/reverse proxies; login rate limits; 2FA device tokens; session expiry during playback; download URLs need `_sid`/token and should not be logged. Test DSM 7.2 + 2FA.

### QNAP QTS

**What/why.** QNAP is the other major consumer/SMB NAS brand. QTS already supports WebDAV, SMB, and DLNA, so coverage is possible without a proprietary API.

**API/docs.** I found no official public QTS File Station API; QNAP's public developer resources are app-development tools (QDK) <https://github.com/qnap-dev/QDK-Guide>. QTS supports WebDAV/SMB; QuickConnect/myQNAPcloud is not a documented public API. **[L]** no official file API.

**Auth/storage.** Via WebDAV/SMB: username/password or app password in Keychain. No QNAP OAuth. Native QTS session auth is undocumented.

**Browse/stream.** Yes through WebDAV/SMB: list folders, full audio, no DRM. A native connector adds onboarding polish, not playback capability.

**Terms/App Store.** No special risk for WebDAV/SMB. Do not ship undocumented QTS endpoints as supported.

**Effort/priority.** **0 with WebDAV/SMB. P3.** Add a QNAP preset/guide to the WebDAV connector.

**Pitfalls.** Firmware/model variation; WebDAV path/port; myQNAPcloud relay undocumented; self-signed certs; SMB port blocking; QNAP PROPFIND quirks.

---

## 4. Consumer cloud drives

### MEGA

**What/why.** Popular privacy-oriented consumer cloud with E2E encryption and a generous free tier; fits the privacy positioning better than most clouds.

**API/docs.** MEGA C++ SDK (BSD-2-Clause) with iOS ObjC bindings/example <https://github.com/meganz/sdk>; developer overview <https://mega.io/developers>; licence <https://github.com/meganz/sdk/blob/master/LICENSE>; `startStreaming` range API in <https://github.com/meganz/sdk/blob/master/include/megaapi.h>.

**Auth/storage.** Email/password + 2FA; SDK handles zero-knowledge keys/session. Store session/credentials in Keychain; no OAuth. Free transfer quota can throttle streaming.

**Browse/stream.** List nodes/folders and `startStreaming` decrypted audio at offsets. Full audio, no DRM.

**Terms/App Store.** SDK BSD-2-Clause is closed-source-App-Store compatible; MEGA service terms apply; official MEGA iOS app uses it, proving acceptance. Main cost is C++/ObjC++ build complexity and binary size.

**Effort/priority.** **4–6 wk. P2.** Build if demand is real; after P0/P1.

**Pitfalls.** XCFramework + ObjC bridge; 2FA/session UX; transfer quota; binary size/launch cost; minimum streaming rate; cancellation/background transitions.

### Proton Drive

**What/why.** Privacy-focused E2E cloud from Proton; natural fit, but not ready for third-party production integration.

**API/docs.** SDK preview <https://github.com/ProtonDriveApps/sdk>; announcement <https://proton.me/blog/proton-drive-sdk-preview>; Jan 2026 update <https://proton.me/blog/drive-sdk-january-2026>. SDK covers Drive crypto/metadata/file logic but **not authentication, login, session management, or user address provider**; Proton says it is not production-ready.

**Auth/storage.** No supported third-party auth today. Proton uses SRP login/PGP key unlocking internally; do not reverse-engineer or store Proton passwords.

**Browse/stream.** Not viable today: no auth/session, so no user-facing source. No DRM issue; API readiness is the blocker.

**Terms/App Store.** Preview interfaces are changing; hosted-service terms apply. Wait for GA and explicit third-party terms.

**Effort/priority.** **0 now; revisit at GA (target late 2026/early 2027). P3 — watch.**

**Pitfalls.** Crypto model migration end 2026/early 2027; no auth/session; limited docs; official iOS app does not grant API access. **[V]** missing auth; **[U]** GA timing.

### Yandex.Disk

**What/why.** Large consumer cloud, especially Russia/CIS. Legacy `.yandexDisk` decode support exists; new connections are hidden. Technically easy, geopolitically risky.

**API/docs.** REST API v1 <https://yandex.com/dev/disk/rest/>; quickstart/scopes <https://yandex.ru/dev/disk-api/doc/en/concepts/quickstart.html>. Host `cloud-api.yandex.net/v1/`; scopes `cloud_api:disk.read/write/app_folder/info`. App-folder scope uses `app:/`, not `disk:/`.

**Auth/storage.** OAuth 2.0; tokens in Keychain. App-folder scope limits to a dedicated folder; full-disk read is broader. No Platterhead account.

**Browse/stream.** List resources, get download URLs, stream full audio, Range supported. No DRM. Existing `CloudDriveProvider` has a Yandex branch; effort is OAuth/UI restoration.

**Terms/App Store.** Yandex API terms; sanctions/payment restrictions, Russian OAuth/legal changes in 2026, and App Store availability are volatile. I did not verify a specific current Yandex.Disk removal; treat distribution as jurisdiction-dependent. **[U]** current App Store/sanctions posture.

**Effort/priority.** **1–2 wk if re-enabled. P3.** Keep legacy only unless demand + legal sign-off.

**Pitfalls.** `app:/` vs `disk:/` 403s; token expiry; OAuth registration availability; regional restrictions; support burden.

### Koofr

**What/why.** Privacy-friendly European cloud with a free tier, app passwords, and WebDAV. Already reachable via WebDAV; native API is polish, not new coverage.

**API/docs.** API V2 OAS3 <https://app.koofr.net/developers/api>; app passwords <https://koofr.eu/help/linking-koofr-with-desktops/how-to-generate-an-application-specific-password-in-koofr/>. Supports OAuth2 device code and app-password/HTTP Basic.

**Auth/storage.** OAuth2 device code or email + app-specific password; Keychain. No account.

**Browse/stream.** List mounts/folders, get content/download URLs; full audio, no DRM. WebDAV `https://app.koofr.net/dav/Koofr` already works.

**Terms/App Store.** Standard API terms; no special App Store risk; check OAuth client registration requirements.

**Effort/priority.** **1–2 wk native, 0 with WebDAV. P3.** Add a WebDAV preset first.

**Pitfalls.** Device-code UX; refresh-token details are JS-docs-heavy (app password fallback); WebDAV path quirks.

### Jottacloud

**What/why.** Norwegian privacy-focused cloud with free 5 GB and backup plans; some users keep music there, but integration is poor.

**API/docs.** Help center <https://docs.jottacloud.com/en/>; I found no official public API. The rclone backend uses an undocumented JFS API + personal login token/OIDC <https://rclone.org/jottacloud/>. Third-party reports conflict on WebDAV; Jottacloud support has previously said no official public API. **[L]** no official API; **[U]** WebDAV.

**Auth/storage.** Unofficial personal token/OIDC; Keychain. No official third-party OAuth registration; reverse-engineered territory.

**Browse/stream.** Technically list/download full audio via JFS, but unsupported. No DRM; risk is breakage/terms, not playback.

**Terms/App Store.** Service terms/undocumented API risk; provider blocking more likely than App Store rejection. Do not build a supported connector on it.

**Effort/priority.** **2–3 wk but fragile. P3 — decline/watch.**

**Pitfalls.** Undocumented XML, HTTP 429 rate limits, token refresh, changing endpoints, no support commitment.

---

## 5. Public and independent catalogs

### SoundCloud

**What/why.** Main home for independent music, DJ mixes, and podcasts; large catalog otherwise unavailable. API is now self-service, but only for Artist Pro subscribers.

**API/docs.** Guide <https://developers.soundcloud.com/docs/api/guide>; registration <https://developers.soundcloud.com/docs/api/register-app>; terms <https://developers.soundcloud.com/docs/api/terms-of-use>. OAuth 2.1 PKCE, `Authorization: OAuth`, `stream_url`/transcodings. Access levels `playable`, `preview`, `blocked`; Go+ content unavailable.

**Auth/storage.** OAuth 2.1 PKCE; tokens in Keychain. App credentials require a SoundCloud **Artist Pro** subscription — an ongoing developer cost/gate.

**Browse/stream.** Playable tracks full; preview snippets; blocked metadata-only; Go+ off-limits. No DRM beyond access control; can list users/playlists/likes/search.

**Terms/App Store.** Fatal fit issues: terms prohibit file-save/cache/persistent storage except session caching, and prohibit an "alternative digital content service" that aggregates/streams User Content with content from other services. Platterhead's persistent cache, offline downloads, and multi-source library conflict directly. A no-cache mode reduces one conflict, not the aggregation clause. Attribution/branding requirements add UI work. **[V]** terms.

**Effort/priority.** **2–3 wk technically. P3 — decline.** Revisit only with written SoundCloud clarification and a strictly separated, no-cache, no-download browser.

**Pitfalls.** Artist Pro gate; single-use refresh tokens; stream URL expiry; region restrictions; preview/blocked; rate limits; mandatory attribution/backlinks; no offline.

### Bandcamp

**What/why.** Leading artist-direct store for independent music; users own Bandcamp purchases (FLAC/MP3) and want them in their player.

**API/docs.** <https://bandcamp.com/developer>. API is for **labels and merch fulfillment partners**, OAuth 2.0 client credentials, covering account/sales/merch orders. No catalog, fan library, or streaming API. Embed/oEmbed exists for web players only.

**Auth/storage.** Partner OAuth client credentials, not fan login. A normal listener cannot authorize a library.

**Browse/stream.** No: no API to list purchases or stream catalog. Purchased files can be imported manually; no DRM on purchases, but no API.

**Terms/App Store.** Partner-gated and not designed for playback clients; undocumented fan endpoints violate terms/break. Not a review issue — no supported integration.

**Effort/priority.** **0. P3 — not viable.** A file-based "import Bandcamp purchase" share-sheet flow is separate.

**Pitfalls.** No fan library API; HTML purchase pages; no streaming rights; partner approval is for labels/merch.

### Free Music Archive (FMA)

**What/why.** Curated CC music catalog; license-clean and fits the archive.org/Jamendo public-catalog model.

**API/docs.** <https://freemusicarchive.org/app-developers>: API was shut down due to load; **hotlinking is not allowed**; apps must host FMA music themselves and follow each track's CC license; search scraping without approval is prohibited.

**Auth/storage.** None; no API/credentials. Hosting would require a Platterhead server or bundled content, conflicting with the no-server architecture.

**Browse/stream.** No supported API; streaming from FMA servers prohibited. Not viable as a live source.

**Terms/App Store.** Track-level CC (BY/BY-SA/BY-ND/BY-NC/CC0/FMA-Limited), attribution and sometimes non-commercial limits; hosting/redistribution needs care. App Store is not the blocker.

**Effort/priority.** **0. P3 — not viable.** Use archive.org/Jamendo for CC.

**Pitfalls.** No API; hotlink ban; scraping ban; NC/ND restrictions.

### ccMixter

**What/why.** Community of CC remixes, samples, and a cappellas; small but license-clean, especially for DJ/remix users.

**API/docs.** Query API 2.0 beta <https://ccmixter.org/query-api>; permission statement <https://ccmixter.org/about>. URL-based queries returning RSS/Atom/JSON; no key; supports search/tags/user/license/file URLs.

**Auth/storage.** None; public CC content.

**Browse/stream.** Yes via download URLs; full tracks, no DRM. Small catalog; beta API; parse RSS/JSON and map licenses/attribution. Verify HTTPS/ATS.

**Terms/App Store.** Per-track CC licenses; attribution required; some NC/ND. ccMixter explicitly welcomes third-party apps. App Store fine with correct license display.

**Effort/priority.** **~1 wk. P3.** Low incremental value vs archive.org/Jamendo.

**Pitfalls.** Beta API, inconsistent file availability, license metadata, ATS/HTTPS, small catalog.

---

## 6. Streaming services

### Apple Music / MusicKit

**What/why.** Default streaming service for iPhone users; MusicKit browses catalog/library. Poor fit for a "files you own, no account" app.

**API/docs.** MusicKit <https://developer.apple.com/documentation/musickit>; Apple Music API <https://developer.apple.com/documentation/applemusicapi>. MusicKit auto-generates the developer token when the App Service is enabled; user authorization yields a Music User Token; playback uses `ApplicationMusicPlayer`/`SystemMusicPlayer`.

**Auth/storage.** MusicKit authorization + Apple Music subscription; Apple manages tokens; the app never gets the Apple ID password. Adds an account/subscription dependency.

**Browse/stream.** Catalog/library browsable; full tracks play only through Apple's player with an active subscription. **DRM:** no raw audio, so Platterhead cannot cache, export, analyze, or play through its own engine. Breaks gapless/EQ/ReplayGain/offline/Watch exports. No folder model.

**Terms/App Store.** Apple Developer Program + MusicKit App Service + Apple Media Services terms; MusicKit playback is allowed, but it is a separate streaming mode, not an owned-library source.

**Effort/priority.** **3–4 wk for a separate mode. P3 — decline for the core app.** If ever added, isolate it with no cache/analysis/Watch export.

**Pitfalls.** Subscription/DRM; no raw audio; no offline copies outside Apple's player; token lifecycle; catalog regions; conflicts with a custom AVAudioEngine; undermines "no account" positioning. **[L]** no raw audio.

### Spotify

**What/why.** Largest streaming service; users ask for it, but the API is for metadata/playlists, not playing Spotify audio inside a third-party player.

**API/docs.** Web API <https://developer.spotify.com/documentation/web-api>; iOS SDK/App Remote <https://developer.spotify.com/documentation/ios>; policy <https://developer.spotify.com/policy>; quota modes <https://developer.spotify.com/documentation/web-api/concepts/quota-modes>; 2026 dev-mode changes <https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide>.

**Auth/storage.** OAuth/PKCE; tokens in Keychain. App Remote requires the Spotify app installed and Premium for on-demand playback.

**Browse/stream.** Metadata/playlists yes; full audio no. Playback delegated to the Spotify app; no stream URLs to third parties; DRM.

**Terms/App Store.** Policy restricts commercial streaming integrations and requires the Spotify platform; no content caching/alteration. 2026 dev mode requires the owner to have Premium and limits apps to 5 users; production/extended quota needs approval. A controller is possible; a library source is not.

**Effort/priority.** **2 wk metadata/remote control. P3 — decline.** Adds an account dependency and second playback UI.

**Pitfalls.** Spotify app installed; Premium; App Remote lifecycle; no own-engine/background audio; policy; user cap; no offline.

### Tidal

**What/why.** High-fidelity service with a technical audience; real developer platform, but third-party playback is preview-only unless partnered.

**API/docs.** Developer platform <https://developer.tidal.com/documentation/api-sdk/api-sdk-overview>; auth <https://developer.tidal.com/documentation/api-sdk/api-sdk-authorization>; iOS SDK <https://github.com/tidal-music/tidal-sdk-ios>; terms <https://developer.tidal.com/documentation/guidelines/guidelines-developer-terms-1_0>.

**Auth/storage.** OAuth 2.1 (code + PKCE) and client credentials; Keychain. Free to start but non-commercial by default; commercial/quota needs written approval.

**Browse/stream.** Metadata/collections yes. Official docs say third-party apps can include playback of **TIDAL previews** using the unmodified Player module; full playback is partner-only; manifests/DRM restricted to the official SDK.

**Terms/App Store.** Developer terms require approval for commercial use; no databases of TIDAL content. App Store is not the blocker; partner gate + DRM are.

**Effort/priority.** **2 wk metadata; full playback unavailable. P3 — decline.**

**Pitfalls.** Preview-only; approval; DRM; no raw audio; non-commercial default; token rotation; no offline.

### Qobuz

**What/why.** Audiophile lossless/hi-res service; attractive catalog, but partner-only and not publicly documented.

**API/docs.** Partnerships <https://www.qobuz.com/us-en/page/annonceurs-partenariats>; API terms <http://static.qobuz.com/apps/api/QobuzAPI-TermsofUse.pdf>. No public portal/self-serve key; request via `api@qobuz.com` as a professional partner. App_id/app_secret + user auth tokens; signed `track/getFileUrl`.

**Auth/storage.** Partner app credentials + user auth; Keychain possible, but credentials require a partnership; no public OAuth onboarding.

**Browse/stream.** Metadata and signed stream URLs are partner API; full quality needs subscription + agreement. Not available to a self-serve app.

**Terms/App Store.** Partner terms; streaming endpoints heavily restricted. Leaked/undocumented credentials violate terms.

**Effort/priority.** **0 until approved; 2–3 wk after. P3 — decline.**

**Pitfalls.** No public docs; approval; secret handling; signed URLs; regional catalog; no SDK.

### Deezer

**What/why.** Broad catalog and public REST API, but public API is metadata + 30-second previews, not full playback.

**API/docs.** API <https://developers.deezer.com/api>; guidelines <https://developers.deezer.com/guidelines>; FAQ <https://support.deezer.com/hc/en-gb/articles/360011538897-Deezer-FAQs-For-Developers>. REST exposes 30 s `preview` URLs; full-length URLs must not be exposed; offline storage prohibited.

**Auth/storage.** OAuth for user data; Keychain. Public catalog without key. Full playback requires Deezer SDK/partner + Premium; support FAQ says native SDK is deprecated. **[U]** SDK status (guidelines table conflicts).

**Browse/stream.** Metadata/albums/playlists/search yes; full audio no; 30 s previews only. JS SDK is web-only; native iOS SDK deprecated. Not viable for Platterhead's player.

**Terms/App Store.** API terms prohibit exposing full URLs/offline; App Store not the issue.

**Effort/priority.** **1–2 wk metadata/preview. P3 — decline.**

**Pitfalls.** 30 s limit; deprecated native SDK; no offline; URL privacy; regional rights.

### YouTube Music

**What/why.** Huge catalog, but no official YouTube Music API; only the video-centric YouTube Data API exists.

**API/docs.** YouTube Data API v3 <https://developers.google.com/youtube/v3>; API Services Terms <https://developers.google.com/youtube/terms/api-services-terms-of-service>. Google publishes no standalone YT Music API; `ytmusicapi` is unofficial/unsupported.

**Auth/storage.** Google OAuth for YouTube Data API; Keychain possible; but no YT Music library resources — map video playlists manually.

**Browse/stream.** Metadata partial; full audio no. Playback requires YouTube IFrame or stream extraction, violating terms/DRM. Not viable.

**Terms/App Store.** Terms restrict downloading/caching/playback outside the player; unofficial endpoints risk suspension. No review issue — no official API.

**Effort/priority.** **0. P3 — not viable.**

**Pitfalls.** No YT Music API; video metadata; IFrame/DRM; ToS; no offline; account dependency.

---

## 7. Self-hosted servers

### MPD

**What/why.** Long-running remote-controlled player for Linux/DIY audio; users ask for "MPD support," but it is a control protocol, not a file-distribution API.

**API/docs.** Protocol <https://mpd.readthedocs.io/en/latest/protocol.html>; user manual <https://mpd.readthedocs.io/en/latest/user.html>; plugins <https://mpd.readthedocs.io/en/latest/plugins.html>. Line-based TCP; `password` plaintext; commands control the server queue/player.

**Auth/storage.** Optional plaintext password (no TLS by default); Keychain. No per-user library model.

**Browse/stream.** MPD can list its database/control playback, but has no standard per-track file download API. The `httpd` output is a single live Icecast-style stream of whatever is playing, not seekable per-track audio. Not a library source. No DRM.

**Terms/App Store.** MPD server GPL-2.0-or-later; protocol docs open; a control-only client has no licence issue. App Store fine, but it does not solve file browsing.

**Effort/priority.** **1 wk control. P3 — decline as a library source.** Position as "control an MPD server" if added; users wanting files should use SMB/SFTP/WebDAV on the same box.

**Pitfalls.** Plaintext password; no TLS; server-side playback; live-only HTTP output; no per-track seek; reconnection; not offline.

### Koel

**What/why.** Popular self-hosted music server (Laravel); users want their Koel library without another server.

**API/docs.** Koel speaks Subsonic/OpenSubsonic <https://docs.koel.dev/usage/subsonic>; MIT <https://github.com/koel/koel>. Existing Subsonic connector should work.

**Auth/storage.** Subsonic username/password or token; existing Keychain. No OAuth.

**Browse/stream.** Yes via Subsonic: artists/albums/tracks, stream/download, playlists; full audio, no DRM. Koel's own REST API is unnecessary.

**Terms/App Store.** Koel MIT; Subsonic API open; no new licence. App Store fine.

**Effort/priority.** **0; test/verify. P3 — already covered.** Add Koel to the Subsonic guide; test a real instance.

**Pitfalls.** Subsonic version/feature variability; auth setup; reverse-proxy paths; transcoding.

### Airsonic

**What/why.** Classic self-hosted Subsonic-compatible server; many homelab users still run it.

**API/docs.** <https://airsonic.github.io/docs/api/>; embeds Subsonic API 1.15; maintained fork <https://github.com/airsonic-advanced/airsonic-advanced>. Server GPLv3; API open.

**Auth/storage.** Subsonic username/password/token; existing Keychain.

**Browse/stream.** Yes via existing Subsonic connector; full audio, no DRM.

**Terms/App Store.** Server GPLv3, but Platterhead only speaks the API (no linking); App Store fine.

**Effort/priority.** **0; test/verify. P3 — already covered.** Add Airsonic/Airsonic-Advanced to the Subsonic guide; note original Airsonic is largely unmaintained.

**Pitfalls.** Subsonic 1.15 lacks newer OpenSubsonic extensions; endpoint differences; transcoding; old TLS quirks.

### Astiga

**What/why.** Cloud music player with a Subsonic-compatible API; users can point Platterhead at it.

**API/docs.** <https://asti.ga/developers/>; base `https://play.asti.ga/rest/`; token/hex/plain auth; some endpoints unsupported; numeric playlist IDs.

**Auth/storage.** Subsonic email + password/token; existing Keychain. Astiga prefers plain/hex auth over token auth — a quirk.

**Browse/stream.** Yes: browse/stream/download/playlists; full audio, no DRM. Paid Astiga account required.

**Terms/App Store.** Commercial service; docs permit third-party clients; App Store fine. No new SDK.

**Effort/priority.** **0; test/verify. P3 — already covered.** Add Astiga to the Subsonic guide.

**Pitfalls.** Plain/hex preference; numeric playlist IDs; unsupported endpoints (`getNowPlaying`, HLS, lyrics); parser tolerance.

### Audiobookshelf

**What/why.** Popular self-hosted audiobook/podcast server with progress sync and an official mobile app. Adjacent to music, not a music library.

**API/docs.** <https://api.audiobookshelf.org/> (docs self-describe as out of date); API keys <https://audiobookshelf.org/docs/documentation/server-management/api-keys/>; server GPL-3.0 <https://github.com/advplyr/audiobookshelf>. Bearer token/JWT via `/login` or web UI; optional OIDC server-side.

**Auth/storage.** Bearer token/JWT in Keychain; no Platterhead account.

**Browse/stream.** Yes for audiobooks/podcasts: libraries/items, stream/download, progress sync; full audio, no DRM. Not a music library (no album/artist model). Official Audiobookshelf iOS app exists.

**Terms/App Store.** Server GPLv3; API docs Apache-2.0; no linking issue. App Store fine; scope is the issue.

**Effort/priority.** **2–3 wk. P3 for music; P2 only if audiobook scope is explicit.**

**Pitfalls.** Stale API docs; token/JWT; websocket progress; library types; audiobook/podcast models differ; official app competition.

---

## 8. Cross-cutting recommendations

1. **S3 first (P0).** One connector, five providers, no DRM, no legal gate; endpoint/region/path-style + read-only SigV4 covers AWS/R2/B2/MinIO/Wasabi.
2. **Then SMB after a licence decision (P1).** High demand, but LGPL-2.1 + iOS static linking is a real risk. If counsel approves dynamic linking, ship it; otherwise keep legacy rows and steer users to WebDAV/SFTP.
3. **Add Synology direct DSM + SFTP (P1).** Highest-value self-hosted additions after S3/SMB; official FileStation/login APIs and Citadel are solid. Treat QuickConnect as separate/uncertain.
4. **DLNA + MEGA as P2.** DLNA manual-URL first; SSDP depends on Apple's multicast entitlement. MEGA is popular but heavy.
5. **Do not build DRM streaming services.** Apple Music, Spotify, Tidal, Qobuz, Deezer, YouTube Music require subscriptions/partners, expose previews, or prohibit caching/offline. SoundCloud's terms conflict with persistent cache/offline and multi-source aggregation — decline.
6. **Do not duplicate Subsonic/WebDAV.** Koel/Airsonic/Astiga speak Subsonic; QNAP/Koofr work over WebDAV. Add guides/presets and tests instead of new providers.
7. **Watch Proton, not Jottacloud/NFS/Yandex.** Proton lacks auth/session and is pre-GA; Jottacloud has no official API; NFS has no practical iOS client; Yandex is geopolitically/App Store risky.
8. **Reuse the architecture.** New providers should implement the existing browse/stream contract, use `CredentialStore`/Keychain, and be read-only. Prefer presigned HTTP URLs (S3, Synology, Yandex, Koofr); use `AVAssetResourceLoaderDelegate` only for non-HTTP (SMB, SFTP, MEGA). Keep credentials out of logs/URLs.
9. **Pre-release legal checklist.** SMB LGPL dynamic linking; SFTP/FTPS export compliance (`ITSAppUsesNonExemptEncryption`); DLNA multicast entitlement; SoundCloud terms if revisited; streaming DRM/partner terms.

*All URLs checked 2026-12-06 unless marked uncertain. Provider policies, SDK previews, and App Store rules change; re-verify before implementation.*
