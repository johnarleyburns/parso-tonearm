# Archive.org long-form audio research

Research date: 2026-12-07. Counts come from archive.org search/scrape metadata and will drift.

## Goal

Find long-form, legally reusable archive.org audio (roughly 10+ minutes per
item) that is useful for browsing and search without importing archive.org's
"pure noise": duplicate uploads, low-bitrate samples, mislabeled items, and
collections with no clear rights.

## Highest-signal pools

| Shelf | Seed collection / identifier | Typical length | Rights | Why it is high-signal |
|---|---|---:|---|---|
| Audiobooks | `librivoxaudio` | 30 min–12 h | Public domain in the USA (collection statement) | 22k proof-listened volunteer recordings; about 98% over 10 minutes. |
| Arts interviews | `artwaves` | ~1 h | 396/406 items PD/CC0/CC BY 3.0 | Consistent producer-uploaded series with episode numbers. |
| Community radio | `radio4all_net` curated series | 30 min–3 h | Per-item CC; 8,960 permissive items | Long-running series. Start with The Sonic Cafe (284, all CC BY), All Things Cage (144/145 CC BY), and licensed Radio Ecoshock episodes. |
| Classical | `musopen` | 45 min–38 h per album item | CC0/PD per item | 34 clean album collections; filter out metadata-only items. |
| Netlabels | `treetrunk`, `deep-lake-records`, `ammd-label`, `seam-netlabel` | Album-length | Per-item CC BY/BY-SA/CC0 | Stable label catalogs with cover art and catalog numbers. |
| Live concerts | `etree` (Live Music Archive) | 60–180 min | Artist tape-permission, **strictly non-commercial** | 308k artist-opt-in concerts with lineage/source metadata. Item-level CC tags are not reliable clearance. |
| DJ mixes | `netwaves`, `netwaves-bpm` | ~1 h | CC BY-NC-SA 3.0 | 1,017 weekly mixes, but non-commercial only. |

## Noise filters

- Use a collection allowlist; never search broad `audio_music`, `radio`, or `radioprograms`.
- Require `mediatype:audio` (or `mediatype:etree` for LMA) and a real audio file.
- Compute duration from file metadata, not the string `runtime` field.
- Prefer FLAC/VBR MP3; reject samples, sub-96 kbps uploads, and zero-byte files.
- Require a real title plus creator/date; reject "Track 1", "Untitled", "Test".
- Reject rights text containing "RESTRICTED", "research", "private study", or "stream only".
- Dedupe LMA by `creator|date|venue`; prefer soundboard/matrix and lossless.
- Exclude known bad pools: `georgeblood`, `unlockedrecordings`, `oldtimeradio`,
  `pacifica_radio_archives`, `freemusicarchive` as a blanket source, and
  `gutenberg-audiobooks` (robotic TTS).

## Licensing caveats

- Archive.org is a host, not a license. A `licenseurl` is evidence, not clearance.
- **Live Music Archive**: artists retain copyright; access and distribution are
  strictly non-commercial. Honor artist collection restrictions and `stream_only`.
  Do not treat item-level CC tags as permission.
- **78 RPM / Great 78 / Unlocked Recordings**: rights are mixed or contested.
  `georgeblood` is research/private-study only; `unlockedrecordings` was part of
  the 2025 label litigation settlement. US published sound recordings through
  1925 are public domain as of 2026; later years remain protected. Do not ship
  the broad `78rpm` collection as cleared content without legal review.
- CC BY-NC / NC-SA / NC-ND material is not suitable for a commercial build.
- Public domain status is jurisdictional; LibriVox's statement is US-specific.

## Recommended product sequencing

1. **Listen for Hours** — LibriVox audiobooks, drama, poetry.
2. **Radio & Talks** — Art Waves plus curated Radio4all series.
3. **Classical** — Musopen album collections.
4. Add netlabel/electronic shelves only with a label allowlist and duration filter.
5. Add Live and DJ shelves only if the distribution is genuinely non-commercial;
   otherwise obtain direct licensing first.
6. Keep 78s, old-time radio, Pacifica, and the Great 78 pools out until legal review.

## What this PR ships

The Find pill rail starts with Jamendo, **Radio & Talk**, **Classical**, and the
curated archive collections (including 78 RPM), then ends with Podcasts and
Apple Music. Live Music Archive (`etree`) is removed.

- **Radio & Talk** groups Radio Ecoshock, Michael Slate, All Things Cage, and
  Art Waves. A member is listed only when its item-level license is public
  domain, CC0, or plain CC BY; NC/ND/SA and license-less episodes are dropped
  (`ArchiveRightsPolicy.publicDomainOrAttribution`).
- **Classical** is one umbrella over the Bach, Chopin, Beethoven, and Goldberg
  curated items. Bach/Chopin/etc. are groupings; individual tracks remain
  searchable within that shelf.
- **78 RPM** is filtered to US recordings published through 1925 or an explicit
  public-domain/CC0 tag, and excludes `georgeblood` and `unlockedrecordings`
  server-side and again in code (`ArchiveRightsPolicy.publicDomainOrPre1926`).
- Tapping a Find track opens the shared detail sheet. Play Now, Play Next, or
  Add to Queue then saves it to My Music and files it in an automatic playlist
  named after the source library or show.
