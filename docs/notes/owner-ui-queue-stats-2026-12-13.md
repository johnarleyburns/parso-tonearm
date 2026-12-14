# Owner UI + Keep Playing pass — 2026-12-13

Status: **implemented on `fix/owner-ui-queue-fixes`**. Each item below is a
release acceptance criterion for the next TestFlight build. Tests are named in
the PR; none of this is satisfied by prose alone.

## 1. Listen — Most Played period picker typography

- The `This Month` / period control must share the **same first text baseline**
  as the `Most Played` title.
- The period control must render at the page's **smaller (caption/footnote)**
  size, not at the title's headline/body size.
- The same smaller size and baseline rule applies to Listening Stats'
  `Show more…` control.

## 2. Listening Stats — tappable top lists

- Every row in Top Songs, Top Albums, and Top Artists has a trailing chevron
  and is tappable.
- Top song → opens that song in My Music.
- Top album → opens that album in My Music.
- Top artist → opens that artist in My Music.
- Ambient loops and podcast episodes must not appear in these top lists.

## 3. Listening Stats — chart range picker

- The seven-bar chart has a range picker with **Last 7 Days**, **Last 7 Weeks**,
  and **Last 7 Months**.
- The chart title changes to match the selected range.
- Axis labels change to the matching unit:
  - days → weekday abbreviations
  - weeks → week numbers
  - months → month abbreviations
- The chart remains deterministic and does not introduce a formatter per row
  or per body evaluation.

## 4. Listening Stats — top-list period picker

- Top Songs, Top Albums, and Top Artists each have a trailing period menu with
  **This Week**, **This Month**, **This Year**, and **All Time**.
- The default is **This Week**.
- Changing the menu changes that list's rows and play counts; it must use the
  same period-scoped rankings as Listen's Most Played list.

## 5. My Music — search field spacing

- The `Search all your music…` field must not touch the bottom of the My Music
  navigation title.
- It uses the same separated header treatment as Find.

## 6. My Music + Find — one whole-page scroll

- The search field, mode controls, scope/discovery pills, and the results/list
  content all scroll together as one page on My Music and Find.
- The header must not remain pinned while only the section below it scrolls.
- Large song/album/artist/search lists must stay lazy: the header is inserted
  into the existing `LazyVStack`/`List`, not wrapped around an eager `VStack`.
- The same behavior covers My Music scopes (library lists, playlists, favorites,
  Jump Back In, watch, podcasts, ambient, Apple Music) and Find surfaces
  (local/remote search, Jamendo, radio/talk, classical, collections, podcasts,
  Apple Music).
- Typing the first search character must not dismiss the keyboard when the
  browse list is replaced by the results list; the field keeps focus across
  that header hand-off.

## 7. Keep Playing turns on immediately

- Enabling Keep Playing while the current queue is near its end appends the
  continuation **without a track change, app restart, or another tap**.
- Turning it on must clear the per-position attempt guard so one toggle is
  enough.
- The mix provider is wired before/without waiting for the discovery launch
  sequence, so a just-launched app can still fill the queue.

## 8. Mini player opens Now Playing on the first tap

- The artwork, title, subtitle, and the empty space between them are one tap
  target that opens Now Playing immediately.
- The trailing play/pause button remains a separate control.
- A tap anywhere in the mini player body may never be ignored because it landed
  between the old artwork and title buttons.

## 9. Keep Playing must be a real Camelot/BPM mix

- A `2A` track may only be followed by `1A`, `3A`, or `2B` (plus the same key
  where appropriate), and BPM must be within **±8%** of the previous track.
- BPM must never override harmonic compatibility: an exact-BPM track with an
  incompatible Camelot key is not a valid mix pick.
- Analysis attached to a track's selected asset must be recognized even when
  that asset is not the track's lowest/first asset row. Sound Index analysis
  and Keep Playing must agree about the same track.
- If the anchor has no strict successor, Keep Playing must not silently label
  an incompatible "nearest" pick as a match. The existing honest shuffle
  fallback may only run when no analysed musical continuation exists, and its
  rows stay labelled `Shuffled · no match`.
- The queue rows' provenance must reflect the actual reason.

## Test map

- `Tests/OwnerUIDecember13ContractTests.swift` — picker baseline/caption,
  chart ranges, tappable top lists and period menus, one-tap mini player,
  whole-page scroll hosts, immediate-enable wiring.
- `Tests/ListeningStatsTests.swift` — period-scoped artist/album rankings.
- `Tests/DJTrackPrepStoreTests.swift` — analysis on a non-first asset.
- `Tests/DiscoveryTests/KeepPlayingMixContinuationTests.swift` — strict
  Camelot gate, exact-BPM rejection, no incompatible nearest fallback.
- `Tests/KeepPlayingTests.swift` — enabling Keep Playing fills the queue
  immediately.
