# Directory and launch submissions

Status date: **2026-12-12**. This is the working list for Platterhead's
multi-source launch. It tracks what has already been submitted, what the
directory requires before it can be submitted, and which channels need the
owner's account.

## Submitted

| Directory | Submission | Status | Notes |
| --- | --- | --- | --- |
| [awesome-jellyfin](https://github.com/awesome-jellyfin/awesome-jellyfin) | [PR #826](https://github.com/awesome-jellyfin/awesome-jellyfin/pull/826) | Open; checks passed | Marked `beta: true` and linked to source until the App Store listing is live. Update to the App Store download link at release. |
| [open-source-ios-apps](https://github.com/dkhamsing/open-source-ios-apps) | [PR #2619](https://github.com/dkhamsing/open-source-ios-apps/pull/2619) | Open | Entry uses the public source and website; add the App Store link after release. |

## Blocked by directory rules

| Directory | Rule | What to do |
| --- | --- | --- |
| [Navidrome apps](https://www.navidrome.org/docs/developers/adding-apps/) | New entries need at least **15 GitHub stars**; the validator also checks the App Store link. The repository currently has 1 star. | Submit after launch, once the repository reaches 15 stars. The entry is already prepared in the template format. |
| [Jellyfin clients](https://jellyfin.org/docs/general/clients/) | Requires at least **1 year of active development** or significant community traction, a public release, and a novel feature not already covered. | Revisit after launch and user traction. awesome-jellyfin is the appropriate list for now. |

## After the App Store link is live

Priority order. The first four are the highest-intent, lowest-friction
directories.

| Priority | Site | Submission | Account needed | Why |
| --- | --- | --- | --- | --- |
| 1 | [Apple featuring nomination](https://developer.apple.com/contact/app-store/promote/) | Nominate 1.1 with the multi-source story | No | Apple editors can feature the app in the App Store. |
| 2 | [AlternativeTo](https://alternativeto.net/manage/add-app/) | Add Platterhead as an alternative to Plexamp, Evermusic, Flacbox, CloudBeats, Amperfy, Primuse and Yuzic | Yes, free | High-intent comparison traffic and backlinks. |
| 3 | [selfh.st Submit](https://selfh.st/submit/) | Submit as a self-hosted music client | Maybe | The audience already runs Navidrome, Jellyfin, Plex and NAS hardware. |
| 4 | [Open Source Alternative](https://opensourcealternative.to/submit) | Submit with the GitHub repository and GPLv3 licence | GitHub login | Open-source buyers looking for paid-app alternatives. |
| 5 | [148Apps](https://www.148apps.com/submit/) | App review submission | No | Long-running iOS app review site. |
| 6 | [MacStories](https://www.macstories.net/), [9to5Mac](https://9to5mac.com/contact/), [iMore](https://www.imore.com/contact), [Cult of Mac](https://www.cultofmac.com/), [AppleToolBox](https://appletoolbox.com/contact/), [MakeUseOf](https://www.makeuseof.com/contact/), [How-To Geek](https://www.howtogeek.com/contact/) | Short pitch, screenshots and a TestFlight/App Store link | No | Editorial coverage and lasting search links. |
| 7 | [Indie App Santa](https://www.indieappsanta.com/) | Seasonal indie app promotion | No | December discovery event; submit when the calendar opens. |
| 8 | [Product Hunt](https://www.producthunt.com/) | Launch post with gallery and maker comment | Yes | Large launch spike; needs an account or a hunter. |
| 9 | Reddit and Hacker News | r/navidrome, r/jellyfin, r/selfhosted, r/DataHoarder, r/musichoarder, r/DJs, r/Beatmatch, Show HN | Yes | High-intent communities, but account age/karma rules apply. The owner cannot post there today. |
| 10 | YouTube and podcasts | Techno Tim, Wolfgang's Channel, DB Tech, Christian Lempa, Self-Hosted, 2.5 Admins, Jeff Geerling | No | Email pitches with a 60-second demo and a clear self-hosting angle. |
| 11 | Privacy directories | [Privacy Guides forum](https://discuss.privacyguides.net/), awesome-privacy lists | Yes or GitHub PR | Lead with Data Not Collected, GPLv3, no account, no telemetry and Keychain credentials. |

## Pitch rules

- Lead with **one library for every shelf**: Plex, Navidrome, Jellyfin,
  WebDAV, cloud drives, local files and Apple Music in one player.
- Say **free and open source**, not "free Plex". Plexamp is free; Plex's
  remote-streaming paywall is about video, and third-party remote playback is a
  policy risk. Do not market Platterhead as a Plex Pass bypass.
- Be precise about NAS support: **WebDAV-compatible NAS** today. Do not claim
  SMB, NFS, SFTP or S3.
- Use **Data Not Collected**, no account, no ads, no telemetry, no Platterhead
  server, GPLv3 and Keychain credentials as proof, not adjectives.
- The honest comparison line: "Choose Plexamp if you only use Plex; choose
  Platterhead if your music lives in more than one place."

## Owner actions

Only these require the owner's account or identity:

1. Create an AlternativeTo account (free) and add the app after release.
2. Create a Product Hunt account if a launch is wanted. Alternatively, ask a
   friend with an account to hunt it.
3. Post to Reddit and Hacker News when the account meets each community's
   age/karma rules.
4. Send the editorial and YouTube pitches from the owner's email address.
