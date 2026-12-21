# Directory and launch submissions

Status date: **2026-12-21**. This is the working list for Platterhead's
multi-source launch. Platterhead 1.1 went live on the App Store on 2026-12-15 in
all seven supported locales:
<https://apps.apple.com/us/app/platterhead/id6787837058>. This file tracks what
has already been submitted, what the directory requires, and which channels
need the owner's account. Ready-to-send pitch copy is in
[`outreach-kit.md`](outreach-kit.md). On 2026-12-16 the no-login web forms
(selfh.st, Open Source Alternative, Indie App Catalog, AppRater) were submitted
automatically where the sites allowed it; owner-only actions are listed at the
bottom.

## Where we stand (2026-12-21)

**Live and published**

- **App Store:** Platterhead 1.1 is live in all seven locales.
- **Product site:** <https://johnarleyburns.github.io/parso-tonearm/> and
  `parso.guru` carry the App Store link.
- **GitHub lists:** `open-source-ios-apps` PR #2619 and follow-up PR #2633
  (App Store link) are merged.
- **Plex Forum:** [Apps & Creations topic 947366](https://forums.plex.tv/t/platterhead-one-library-for-plex-jellyfin-navidrome-webdav-and-local-files-free-open-source/947366)
  is live with tags `other-third-party` and `music`.
- **Emby Community:** [Third Party Apps topic 151338](https://emby.media/community/topic/151338-platterhead-%E2%80%94-freeopen-source-ios-apple-watch-and-carplay-music-player-with-emby-and-more/)
  is live with tag `music`, posted by `johnarleyburns`.
- **MacRumors Forums:** [iOS Apps and Apple Arcade thread 2496771](https://forums.macrumors.com/threads/platterhead-one-private-music-player-for-local-files-plex-jellyfin-navidrome-emby-and-cloud-drives-free-open-source.2496771/)
  is live, posted by `johnarleyburns` with the Universal prefix. A reply from
  `kokororyo` on 2026-12-17 asked whether Platterhead reads embedded ReplayGain
  tags or analyses files on import; `johnarleyburns` answered on 2026-12-17
  (post `35009331`), noting that embedded tags are read on import and that
  Plex's API does not pass ReplayGain fields, so Plex streams currently play
  without the adjustment. No reply is pending.
- **LibHunt:** [Platterhead listing](https://www.libhunt.com/r/parso-tonearm) was
  submitted and approved automatically on 2026-12-16.

**Submitted or sent; awaiting review or reply**

- Open GitHub PRs (checked 2026-12-21): awesome-jellyfin #826 (created
  2026-12-13; polite nudge comment posted 2026-12-21), Airsonic docs #110 and
  OpenSubsonic docs #319 (both created 2026-12-16; no maintainer activity).
  Nudges on #110/#319 are deferred: the Airsonic docs repo is low-activity and
  OpenSubsonic already has several recent unreviewed client PRs.
- Web listings awaiting review: selfh.st, Open Source Alternative (free
  waitlist), Indie App Catalog, AppRater. AlternativeTo is in the free queue;
  a 2026-12-17 email warned it holds several thousand apps and is unlikely to
  be reviewed for a long time without the paid queue-jump (skipped).
- Emails awaiting reply: 9to5Mac Indie App Spotlight, Subsonic App Gallery,
  Macworld, Cult of Mac, appPicker, the Jamendo alternate request to
  `talk-to-us@jamendo.com` and Indie Dev Monday "Look at Me".
- IndieAppCircle testing exchange: Platterhead was submitted; as of the
  2026-12-19 email the account has sent **2 of 5 required tests** with 4 days
  left, and the 2026-12-21 weekly email reports 2 approved tests and 3–8
  credits in the chest. Tester Gianfranco Bianchi left feedback on 2026-12-21:
  Settings was hard to find (he had to go back to the beginning), and under
  Find tapping Jamendo looked like a search term rather than loading that
  library. Both UX fixes are in PR #593 (always-visible Settings toolbar button
  and clearer collection-browsing labels in Find). The feedback email still
  needs the owner to click **Read and approve** (pays Gianfranco 5 credits;
  auto-approved after 48 hours), and a reply draft is in Gmail. Three more
  tests are needed from the owner's account to keep Platterhead in the
  first-week queue.

**Next up, in priority order**

1. **Additional unpaid channels** — LibHunt is live, the Indie Dev Monday
   "Look at Me" email was sent on 2026-12-16, and the MacRumors Forums thread is
   live. Owner-account tasks remaining: MyFairShelf (Sign in with Apple) and
   Hacking With Swift Forums (account password login failed; needs owner check).
   The
   `Open-Source-Music-Streaming-Apps` list is blocked until the repository
   reaches 50 GitHub stars. IndieAppCircle requires three more owner-account
   tests.
2. **AlternativeTo follow-through** — the free queue is very long; the 2026-12-17
   email says most normal-queue apps will not be reviewed for a long time. Paid
   priority was skipped, so treat this as waiting/paused. If it is ever
   approved, use the account to suggest Plexamp and the other alternatives.
3. **YouTube and podcast pitches** — public contact routes were verified on
   2026-12-21 (see `outreach-kit.md`). Gmail drafts are ready from
   `johnarleyburns@gmail.com` for Techno Tim, Wolfgang's Channel, DB Tech,
   Christian Lempa, 2.5 Admins and Jeff Geerling; owner review/send pending.
   Self-Hosted publishes only a contact form, so that pitch still needs the
   owner to submit it at <https://selfhosted.show/contact>.
4. **Remaining editorial contact forms** — iMore, AppleToolBox, MakeUseOf and
   How-To Geek, if worth the effort.
5. **Product Hunt** — needs an owner account or a hunter.
6. **Reddit and Hacker News** — post only after the accounts meet each
   community's age/karma rules and after reading each community's rules.

**Deferred or blocked**

- **Apple featuring nomination** — deferred by the owner on 2026-12-16 until
  Platterhead has reviews.
- **Navidrome apps catalog** — needs 15 GitHub stars (repository has 2).
- **Jellyfin official clients** — needs a year of active development or clear
  traction.
- **awesome-privacy lists** (`pluja`, `Lissy93`) — need 6+ months of steady
  history and a real user base.

**Skipped:** paid review networks, Indie App Santa paid promotion, 148Apps,
AppAdvice, TouchArcade, paid directory queue-jumps, and Mac-only sites (no
macOS app).

## Submitted

| Directory | Submission | Status | Notes |
| --- | --- | --- | --- |
| [awesome-jellyfin](https://github.com/awesome-jellyfin/awesome-jellyfin) | [PR #826](https://github.com/awesome-jellyfin/awesome-jellyfin/pull/826) | Open; checks passed; awaiting maintainer review | Removed `beta: true` and added the `app-store` download (`6787837058`) after launch. |
| [open-source-ios-apps](https://github.com/dkhamsing/open-source-ios-apps) | [PR #2619](https://github.com/dkhamsing/open-source-ios-apps/pull/2619) | Merged 2026-12-13 | Original entry added to `contents.json`. |
| [open-source-ios-apps](https://github.com/dkhamsing/open-source-ios-apps) | [PR #2633](https://github.com/dkhamsing/open-source-ios-apps/pull/2633) | Merged 2026-12-16 | Follow-up adds the live `itunes` App Store link to the Platterhead entry. |
| [Airsonic docs](https://github.com/airsonic/airsonic-docs) | [PR #110](https://github.com/airsonic/airsonic-docs/pull/110) | Open | Adds Platterhead to the Subsonic-compatible phone apps table (`apps.md`). The docs repo is low-activity (last upstream push 2024). |
| [OpenSubsonic docs](https://github.com/opensubsonic/opensubsonic.github.io) | [PR #319](https://github.com/opensubsonic/opensubsonic.github.io/pull/319) | Open | Adds Platterhead to the Clients table. The app uses Subsonic API 1.16.1 over JSON/XML with salted-token auth. Many client PRs are open, so review may be slow. |
| [selfh.st](https://selfh.st/submit/) | Project submission form (link: project site) | Submitted 2026-12-16; awaiting review | Free form accepted with `{"ok":true}`; AI-written code disclosed as "Some"; contact email `contact@parso.guru`. |
| [Open Source Alternative](https://opensourcealternative.to/project/platterhead) | Free waitlist submission (Plexamp alternative) | Submitted 2026-12-16; under review | Project page says "Platterhead is under review". Chose the free waitlist; skipped the $29 48-hour priority option. |
| [Indie App Catalog](https://indieappcatalog.com/app/submit) | App Store URL submission | Submitted 2026-12-16; awaiting approval | Site confirms "The app has already been submitted." |
| [AppRater](https://apprater.net/) | Free standard listing | Submitted 2026-12-16; awaiting review | Site confirmed "Submission received" / in the review queue; paid promotion skipped. Confirmation email goes to `contact@parso.guru`. |
| [AlternativeTo](https://alternativeto.net/software/platterhead/) | App listing (free, open source, GPL-3.0) with icon and three iPhone screenshots | Submitted 2026-12-16; waiting in the free queue (owner email 2026-12-17: queue holds several thousand apps and is unlikely to be reviewed for a very long time) | Submitted from the owner's `johnarleyburns` account. The listing is visible only to the owner while pending. The paid "move to front" option was not purchased; treat as paused unless the owner chooses otherwise. |
| [Plex Forum — Apps & Creations](https://forums.plex.tv/t/platterhead-one-library-for-plex-jellyfin-navidrome-webdav-and-local-files-free-open-source/947366) | Community announcement topic | Posted 2026-12-16 | Live with tags `other-third-party` and `music`, posted by the Plex forum account `platterhead` after Plex lifted the new-account hold and approved the post. |
| [Emby Community — Third Party Apps](https://emby.media/community/topic/151338-platterhead-%E2%80%94-freeopen-source-ios-apple-watch-and-carplay-music-player-with-emby-and-more/) | Community announcement topic | Posted 2026-12-16 | Live with tag `music`, posted by the validated Emby Community account `johnarleyburns`. |
| [9to5Mac Indie App Spotlight](https://9to5mac.com/guides/indie-app-spotlight/) | Email to `michaelb@9to5mac.com` | Sent 2026-12-16; awaiting reply | Sent from `johnarleyburns@gmail.com` via Gmail MCP. |
| [Subsonic App Gallery](https://www.subsonic.org/pages/apps.jsp) | Email to `mail@subsonic.org` | Sent 2026-12-16; awaiting reply | Listing request sent from `johnarleyburns@gmail.com`. |
| [Macworld](https://www.macworld.com/about/contact) | Email to `reviews@macworld.com` | Sent 2026-12-16; awaiting reply | Editorial pitch sent from `johnarleyburns@gmail.com`. |
| [Cult of Mac](https://www.cultofmac.com/contact/) | Email to `info@cultofmac.com` | Sent 2026-12-16; awaiting reply | Editorial pitch sent from `johnarleyburns@gmail.com`. |
| [appPicker](https://www.apppicker.com/about) | Email to `apppicker@gmail.com` | Sent 2026-12-16; awaiting reply | Short pitch sent from `johnarleyburns@gmail.com`. |
| [Jamendo developer Apps list](https://developer.jamendo.com/v3.0/apps) | Email to `jamendo-dev@googlegroups.com` bounced; alternate email to `talk-to-us@jamendo.com` sent | Alternate sent 2026-12-16; awaiting reply | The Google Group email bounced because the sender is not a member / lacks posting permission. Alternate request sent from `johnarleyburns@gmail.com` (message ID `1a2805ba863d8a96`). |
| [Indie Dev Monday — Look at Me](https://indiedevmonday.com/look-at-me) | Email to `lookatme@indiedevmonday.com` | Sent 2026-12-16; awaiting reply | Newsletter feature pitch sent from `johnarleyburns@gmail.com` via Gmail MCP (message ID `1a280a86f37f864e`). |

## Provider communities and app galleries

Plex, Emby, Subsonic, Jamendo and similar providers mostly do not have an
official third-party app directory with a submission form. These are the real
routes into those communities; ready-to-send posts and emails are in
[`outreach-kit.md`](outreach-kit.md).

| Provider | Route | Account needed | Status | Notes |
| --- | --- | --- | --- | --- |
| **Plex** | [Plex Forum → Dev Community → Apps & Creations](https://forums.plex.tv/c/dev-community/apps-creations/53), tags `other-third-party` / `music` | Plex forum account | Live 2026-12-16 | [Platterhead topic 947366](https://forums.plex.tv/t/platterhead-one-library-for-plex-jellyfin-navidrome-webdav-and-local-files-free-open-source/947366) is public with both tags. Plex Forum originally placed the new `platterhead` account on hold ("New user typed too fast"); after staff lifted the hold and approved the post, it went live. Follow [Plex trademark guidelines](https://forums.plex.tv/t/guidelines-for-usage-of-plex-name-logo-trademarks-and-more/76652): say "works with Plex", never use the Plex logo or imply endorsement, and never pitch Platterhead as a Plex Pass workaround. |
| **Emby** | [Emby Community → Third Party Apps](https://emby.media/community/forum/96-third-party-apps/) | Emby Community account (`.emby-credentials` is the test server, not the forum) | Live 2026-12-16 | [Platterhead topic 151338](https://emby.media/community/topic/151338-platterhead-%E2%80%94-freeopen-source-ios-apple-watch-and-carplay-music-player-with-emby-and-more/) is public in Third Party Apps with tag `music`, posted by `johnarleyburns`. Say "connects to Emby"; do not imply endorsement. |
| **Subsonic** | [Subsonic App Gallery](https://www.subsonic.org/pages/apps.jsp); request additions at `mail@subsonic.org` | Owner email (sent from `johnarleyburns@gmail.com`) | Email sent 2026-12-16; awaiting reply | The gallery is stale (old BlackBerry/Windows Phone entries; no recent iOS additions) and `subsonic.org` has no GitHub repo. Still the official gallery, so a short email request is worth sending. |
| **Jamendo** | [Jamendo developer Apps page](https://developer.jamendo.com/v3.0/apps) instructs developers to message the [Jamendo-dev Google Group](https://groups.google.com/g/jamendo-dev) to add an app; alternate contact `talk-to-us@jamendo.com` on the developer site | Owner email | Alternate email sent 2026-12-16; awaiting reply | The Google Group email bounced because the sender is not a member / lacks posting permission. The approved alternate request was sent from `johnarleyburns@gmail.com` to `talk-to-us@jamendo.com` (message ID `1a2805ba863d8a96`). |
| **Navidrome** | [Compatible Client Apps catalog](https://www.navidrome.org/docs/developers/adding-apps/) | GitHub | Blocked by directory rules | Open-source apps require **15 stars** on the repository; `parso-tonearm` has 2 as of 2026-12-16. Closed-source gate is 2 months on a store plus 10 ratings, which Platterhead is not (and it is open source). Revisit once the repo reaches 15 stars. |
| **Jellyfin** | [Official clients list](https://jellyfin.org/docs/general/clients/) | GitHub/PR | Blocked by directory rules | Requires at least 1 year of active development or significant community traction, plus a public release. [awesome-jellyfin PR #826](https://github.com/awesome-jellyfin/awesome-jellyfin/pull/826) is the current route. |

GitHub "awesome" lists checked and skipped on 2026-12-16:

- `Dachande663/PowerPlex` — last pushed 2015; effectively abandoned.
- `Kern-bit/Awesome-Emby-Clients` — Chinese video/cloud-drive client table with
  an AI-edited disclaimer; not a music-client list.
- `wolkenarchitekt/awesome-selfhosted-music` — last pushed 2021; lists servers,
  not client apps.

## App review sites and editorial

Checked 2026-12-16. Free/editorial routes are listed first; paid review
networks and dead sites are called out below so owner effort is not wasted.

| Priority | Site | Submission | Account needed | Status | Why |
| --- | --- | --- | --- | --- | --- |
| 1 | [9to5Mac Indie App Spotlight](https://9to5mac.com/guides/indie-app-spotlight/) | Email `michaelb@9to5mac.com` (confirmed on the series page) | Owner email | Sent 2026-12-16; awaiting reply | Active weekly series covering indie Apple-platform apps, free, and a direct fit for a new iPhone/iPad/Watch/CarPlay app. |
| 2 | [Indie App Catalog](https://indieappcatalog.com/app/submit) | Submit the App Store URL | None needed upfront (sign-in optional to manage a listing) | Submitted 2026-12-16; awaiting approval | Free indie app catalog; requires US App Store availability, which Platterhead has. It reads App Store metadata, so no pitch email was needed. |
| 3 | [Editorial outlets](https://www.macworld.com/about/contact) | Macworld `reviews@macworld.com`, Cult of Mac `info@cultofmac.com`, iMore [contact](https://www.imore.com/contact), AppleToolBox, MakeUseOf, How-To Geek | Owner email | Macworld & Cult of Mac sent 2026-12-16; other outlets are contact forms | Secondary editorial coverage. Lower hit rate than the Spotlight/catalog routes; send only to the verified contact pages. |
| 4 | [AppRater](https://apprater.net/) | "Submit app" at `/` | None needed upfront (claim with email to manage) | Submitted 2026-12-16; awaiting review | Free archive listing; paid promotion skipped. One person reviews the queue, so expect a wait. |
| 5 | [appPicker](https://www.apppicker.com/about) | Email `apppicker@gmail.com` | Owner email | Sent 2026-12-16; awaiting reply | Indie iOS app blog; no submission form or price found. |
| — | [148Apps](https://www.148apps.com/submit/) | `/submit/` | None | Dormant; skip unless it revives | No active submission form (the page points to a 2014 article), and its newest reviews are games dated November 2025. |

App sites not worth pursuing:

- **AppAdvice** — shut down in January 2026; the domain no longer resolves.
  Its Apps Gone Free campaigns are gone.
- **Paid review networks** — Apps 400, Appiod, AppsThunder, Apps Listo,
  Web App Rater and Apps Mamma share an editorial/marketing network
  (Apps400/AppMarketingPlus) and sell paid placements; "free" reviews route
  through lead-generation agency funnels. Paid reviews require FTC disclosure
  and are treated as link spam by Google. Apps Mamma is parenting-focused and
  not a fit. Skip all of them.
- **iPhone Life** — its contact page lists advertising contacts only
  (`marge@iphonelife.com`, `janet@iphonelife.com`); no app review submission
  route was found. Skip unless paid advertising is considered.
- **TouchArcade** — games-focused; not a fit.
- **MacUpdate, Setapp, r/macapps** — macOS-only, and Platterhead has no macOS
  app (iPhone, iPad, Apple Watch and CarPlay only).
- **MacStories** — its contact page is for site corrections, not app pitches;
  no public submission route was found.

## Additional unpaid channels (checked 2026-12-16)

Further free, unpaid routes worth using beyond the skipped paid/dead sites:

| Channel | Route | Cost / account | Status / notes |
| --- | --- | --- | --- |
| [MyFairShelf](https://myfairshelf.com/en/submit) | Free indie app directory; sign in with Apple, paste App Store link and pitch | Free; owner Apple sign-in | Ready for owner submission. Active directory for iPhone, iPad and Mac indie apps; no subscriptions, paid search positions or payment details. |
| [LibHunt](https://www.libhunt.com/r/parso-tonearm) | Paste the GitHub repo URL into "Add a project" | Free; no account needed for the form | **Submitted 2026-12-16 and approved automatically**: <https://www.libhunt.com/r/parso-tonearm>. Indexes open-source projects and alternatives. |
| [Open-Source-Music-Streaming-Apps](https://github.com/chayotic/Open-Source-Music-Streaming-Apps) | GitHub PR adding Platterhead under **iOS Applications → Offline Music Players** | Free GitHub PR | **Blocked by list rules:** `contributing.md` requires at least **50 GitHub stars**; the repo has 2 as of 2026-12-16. Revisit once it reaches 50 stars. |
| [Indie Dev Monday — Look at Me](https://indiedevmonday.com/look-at-me) | Email `lookatme@indiedevmonday.com` with app name, one-sentence description, what's new, links and who you are | Free; no account | **Sent 2026-12-16; awaiting reply** (message ID `1a280a86f37f864e`). |
| [MacRumors Forums — iOS Apps and Apple Arcade](https://forums.macrumors.com/forums/ios-apps-and-apple-arcade.133/) | New thread announcing Platterhead | Free; MacRumors account | **Live 2026-12-16:** [Platterhead thread 2496771](https://forums.macrumors.com/threads/platterhead-one-private-music-player-for-local-files-plex-jellyfin-navidrome-emby-and-cloud-drives-free-open-source.2496771/) posted by `johnarleyburns` with Universal prefix, developer disclosure and App Store/website/source links. **Reply received 2026-12-17** from `kokororyo` asking whether ReplayGain tags are read from FLAC files or analysed on import; **answered by `johnarleyburns` on 2026-12-17** (post `35009331`), including the caveat that Plex's API does not pass ReplayGain fields. |
| [Hacking With Swift Forums — App Announcements](https://www.hackingwithswift.com/forums/app-announcements) | New "App Announcements" topic with the App Store link | Free; HWS Forums account | **Blocked on login:** account `johnarleyburns` exists ([profile](https://www.hackingwithswift.com/users/johnarleyburns), created 2026-12-16) but the supplied password failed for `johnarleyburns@gmail.com`, `contact@parso.guru` and `arley@arleyxu.com`. Likely created through GitHub auth or a different email. Owner needs to confirm email/password or reset password. |
| [IndieAppCircle](https://www.indieappcircle.com/) | Platterhead submitted to the credit-based testing exchange | Free with credits: each test funds testers; optional €19 fast track | **In progress since 2026-12-19:** 2 of 5 required tests sent, 4 days left per the 2026-12-19 email; the 2026-12-21 weekly email reports 2 approved tests and 3–8 credits in the chest. **Feedback received 2026-12-21 from Gianfranco Bianchi** (Settings discoverability and Find/Jamendo confusion); fixes are in PR #593, a reply draft is in Gmail, and the owner still needs to click **Read and approve** (pays the tester 5 credits; auto-approved after 48 hours). Three more tests are needed from the owner's account to keep Platterhead in the first-week queue. Paid fast track skipped. |
| [OpenAlternative](https://openalternative.co/submit) | Submit repo/site to the free queue | Free queue (paid priority exists); sign-in required | Distinct from OpenSourceAlternative.to (already submitted). May have a minimum GitHub stars gate; revisit after the repo grows past 2 stars. |

Checked and not a fit for Platterhead:

- **SourceForge GitHub Importer** — desktop/download-mirror focus, nofollow
  links, no iOS value.
- **Lobsters** — invite-only and 70-day wait before using the `show` tag.
- **DevHunt, Console.dev, Terminal Trove** — developer tools, CLIs and TUI
  launches; not a consumer iOS music player.
- **awesome-selfhosted** — lists self-hostable servers rather than iOS clients
  and requires a first release older than 4 months.
- **Indie App Catalog** and **OpenSourceAlternative.to** — already submitted;
  see the table above.

## Launch outreach queue

Priority order for the remaining non-provider channels. Copy for every row is
drafted in [`outreach-kit.md`](outreach-kit.md); rows marked with an account or
owner action still need the owner's account, login, or email identity before
they can be submitted.

| Priority | Site | Submission | Account needed | Status | Why |
| --- | --- | --- | --- | --- | --- |
| 1 | [Apple featuring nomination](https://developer.apple.com/contact/app-store/promote/) | Nominate 1.1 with the multi-source story | No | Deferred 2026-12-16 by owner until the app has reviews | Apple editors can feature the app in the App Store. |
| 2 | [AlternativeTo](https://alternativeto.net/manage/add-app/) | Add Platterhead as an alternative to Plexamp, Evermusic, Flacbox, CloudBeats, Amperfy, Primuse and Yuzic | Yes, free | Submitted 2026-12-16; waiting in the very long free queue per the 2026-12-17 email | High-intent comparison traffic and backlinks. Listing was submitted with the owner's account; the paid queue-jump option was skipped, so do not expect a near-term review. |
| 3 | [selfh.st Submit](https://selfh.st/submit/) | Submit as a self-hosted music client | No | Submitted 2026-12-16; awaiting review | The audience already runs Navidrome, Jellyfin, Plex and NAS hardware. |
| 4 | [Open Source Alternative](https://opensourcealternative.to/submit) | Submit with the GitHub repository and GPLv3 licence | No (web form) | Submitted 2026-12-16 to free waitlist; under review | Open-source buyers looking for paid-app alternatives. Paid priority option skipped. |
| 5 | [Indie App Catalog](https://indieappcatalog.com/app/submit) | Submit the live App Store URL | No | Submitted 2026-12-16; awaiting approval | Free indie catalog; no email pitch required. |
| 6 | [9to5Mac Indie App Spotlight](https://9to5mac.com/guides/indie-app-spotlight/) | Short pitch to `michaelb@9to5mac.com` | No | Sent 2026-12-16; awaiting reply | Active indie-app series with a large Apple audience. |
| 7 | Macworld, Cult of Mac, iMore, AppleToolBox, MakeUseOf, How-To Geek | Short pitch, screenshots and the App Store link | No | Macworld & Cult of Mac sent 2026-12-16; iMore/AppleToolBox/MakeUseOf/How-To Geek remain contact forms | Secondary editorial coverage and lasting search links. |
| 8 | [Indie App Santa](https://www.indieappsanta.com/) | Paid promotion only | Paid account | Not free; skip unless budget approved | Current pricing starts at $150 per feature, with subscription plans from $199/quarter. |
| 9 | [Product Hunt](https://www.producthunt.com/) | Launch post with gallery and maker comment | Yes | Draft blurb ready; owner account | Launch spike; needs an account or a hunter. |
| 10 | Reddit and Hacker News | r/navidrome, r/jellyfin, r/selfhosted, r/DataHoarder, r/musichoarder, r/DJs, r/Beatmatch, Show HN | Yes | Draft blurb ready; owner posts after reading rules | High-intent communities, but account age/karma rules apply. The owner cannot post there today. |
| 11 | YouTube and podcasts | Techno Tim, Wolfgang's Channel, DB Tech, Christian Lempa, Self-Hosted, 2.5 Admins, Jeff Geerling | No | Contact routes researched 2026-12-21; 6 Gmail drafts ready, Self-Hosted contact form ready; owner sends | Email pitches with a 60-second demo and a clear self-hosting angle. |
| 12 | Privacy directories | [Privacy Guides forum](https://discuss.privacyguides.net/), [pluja/awesome-privacy](https://github.com/pluja/awesome-privacy), [Lissy93/awesome-privacy](https://github.com/Lissy93/awesome-privacy) | Yes or GitHub PR | Blocked until mature | Lead with Data Not Collected, GPLv3, no account, no telemetry and Keychain credentials. Both awesome-privacy lists require 6+ months of steady work and a real user base; revisit later. Privacy Guides forum needs an account. |
| 13 | [AppRater](https://apprater.net/) | Free archive listing | No upfront (email claim optional) | Submitted 2026-12-16; awaiting review | Free listing submitted; paid promotion skipped. |
| 14 | [appPicker](https://www.apppicker.com/about) | Short email pitch to `apppicker@gmail.com` | No | Sent 2026-12-16; awaiting reply | Small indie iOS blog; no price or form found. |

## Pitch rules

- Lead with **one library for every shelf**: Plex, Navidrome, Jellyfin, WebDAV,
  cloud drives, local files and Apple Music in one player.
- Say **free and open source**, not "free Plex". Plexamp is free; Plex's
  remote-streaming paywall is about video, and third-party remote playback is a
  policy risk. Do not market Platterhead as a Plex Pass bypass.
- Be precise about NAS support: **WebDAV-compatible NAS** today. Do not claim
  SMB, NFS, SFTP or S3.
- Use **Data Not Collected**, no account, no ads, no telemetry, no Platterhead
  server, GPLv3 and Keychain credentials as proof, not adjectives.
- Apple Music is optional and separate; it needs its own Apple Music
  subscription and stays out of the library, history and recommendations.
- Platforms are **iPhone, iPad, Apple Watch and CarPlay**. There is no macOS
  app; do not pitch Mac-only sites or subreddits.
- The honest comparison line: "Choose Plexamp if you only use Plex; choose
  Platterhead if your music lives in more than one place."
- Follow provider trademark rules in community posts: say "works with Plex" or
  "connects to Emby", never imply endorsement, and never use provider logos.

## Owner actions

Only these require the owner's account or identity:

1. Optionally submit the Apple featuring nomination once the app has reviews;
   the owner deferred it on 2026-12-16.
2. Sign in to **MyFairShelf** with Apple and submit the free app listing
   (App Store link + short pitch).
3. **Hacking With Swift Forums:** create or sign in to the account and post the
   unpaid app-announcement thread (or provide credentials for browser submission).
4. Finish the remaining editorial contact forms (iMore, AppleToolBox,
   MakeUseOf, How-To Geek) if desired; Macworld and Cult of Mac were emailed
   on 2026-12-16.
5. Create a Product Hunt account if a launch is wanted. Alternatively, ask a
   friend with an account to hunt it.
6. Post to Reddit and Hacker News when the account meets each community's
   age/karma rules.
7. Review and send the six YouTube/podcast drafts already in Gmail (Techno Tim,
   Wolfgang's Channel, DB Tech, Christian Lempa, 2.5 Admins, Jeff Geerling),
   and submit the Self-Hosted pitch through its contact form
   (<https://selfhosted.show/contact>) since it publishes no email address.
8. Optionally claim the submitted AppRater listing with `contact@parso.guru`
   to edit it later, and use the AlternativeTo account to suggest alternatives
   only if the free-queue submission is ever approved.
9. **IndieAppCircle:** click **Read and approve** on Gianfranco Bianchi's
   2026-12-21 feedback email (pays the tester 5 credits; auto-approved after
   48 hours), optionally send the reply draft in that thread, and complete the
   remaining three required tests from the owner's account before the
   first-week window closes (2 of 5 were sent as of 2026-12-19; 2 were approved
   per the 2026-12-21 email).
10. Revisit Navidrome once the repository reaches 15 stars, Jellyfin after a
   year of development or clear traction, and both awesome-privacy lists once
   Platterhead has 6+ months of steady history and a real user base.

No-account follow-ups: all current ones are submitted or gated — **LibHunt**
is live, the free **Indie Dev Monday "Look at Me"** email was sent 2026-12-16,
and **Open-Source-Music-Streaming-Apps** is blocked until the repo reaches 50
stars.

The GitHub directory updates, five web submissions, the live Plex Forum, Emby
Community and MacRumors Forums threads, the IndieAppCircle exchange, and six
email messages are done and awaiting review or replies:
awesome-jellyfin PR #826, open-source-ios-apps PR #2633 (merged), Airsonic docs
PR #110, OpenSubsonic docs PR #319, selfh.st, Open Source Alternative (free
waitlist), Indie App Catalog, AppRater, AlternativeTo (long free queue),
Plex Forum topic 947366, Emby Community topic 151338, MacRumors Forums thread
2496771, IndieAppCircle (2 of 5 tests sent; Gianfranco Bianchi's feedback
awaits owner approval and a reply draft is in Gmail), 9to5Mac Indie App
Spotlight, Subsonic App Gallery, Macworld, Cult of Mac, appPicker and the
Jamendo alternate request to `talk-to-us@jamendo.com` (the Google Group address
bounced). Six YouTube/podcast email drafts are prepared in Gmail pending owner
send, and the Self-Hosted contact-form pitch is ready. Gmail MCP is connected as
`johnarleyburns@gmail.com`. The metrics tracker is updated to follow
Platterhead's App Store ID, brand, head and long-tail keywords.
