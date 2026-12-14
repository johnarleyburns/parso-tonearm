# Owner UI + Keep Playing chain pass — 2026-12-14

Status: **TDD test-first contract** for the next TestFlight build. The two
small UI fixes and the Keep Playing chain algorithm below are release
acceptance criteria; each item has a failing test before the implementation
commit.

## 1. Find > Jamendo — "All genres" filter pill

- The `All genres` genre selector in Find's inline Jamendo surface (not just the
  separate My Music > Jamendo library browser) uses the same shared
  `FilterPillLabel` treatment as the Find discovery pills (`Jamendo`,
  `Radio & Talk`, `Classical`, etc.).
- It must render at the same visible chip height (`Metrics.chipHeight`) and
  text size (`Typography.captionStrong`) as those pills, not with
  `Typography.callout`, 44pt glass capsule chrome, or an oversized height.
- The control keeps its leading filter icon, trailing chevron, 44pt outer
  accessibility/tap target, accessibility label/value, and
  `find.jamendo.genre` identifier.
- Selecting a genre keeps the same pill geometry and shows the selected genre
  name; "All genres" remains the default label.

## 2. Listen > Most Played — period menu typography

- The `This Week` / period control on Listen's Most Played heading uses the
  same smaller text size as Listening Stats' `Show more…` control
  (`Typography.caption`, i.e. footnote size).
- A `.pickerStyle(.menu)` `Picker`'s selected label does not reliably inherit
  `.font(Typography.caption)` on iOS. The period control must use an explicit
  `Menu` label `Text` styled with `Typography.caption`, so the visible text is
  caption-sized rather than default body size.
- It keeps the same first-text-baseline alignment in the heading row, its
  menu options (`This Week`, `This Month`, `This Year`, `All Time`), binding,
  and accessibility identifiers (`listen.topSongs.period`, etc.).
- Listening Stats' three top-list period menus use the same component and get
  the same correction automatically.

## 3. Keep Playing — exact one-by-one Sound Index chain

### Algorithm

Given the queue's current tail item **N** and the desired continuation length
**L** (up to ten rows ahead):

1. **Sound Index membership.** An item is in the Sound Index when its current
   musical analysis has a usable positive BPM and a Camelot key. BPM/key are
   normalized (trimmed, key uppercased) before matching.
2. **Indexed N → match set S.** If N is in the Sound Index, compute every
   analysed candidate track not already excluded (live queue, session history,
   durable "never recommend" exclusions, and already chosen rows in this
   extension) whose:
   - BPM is within **±8%** of N's BPM (`MixCompatibility.bpmCompatible`), and
   - Camelot key is compatible with N's key: the same key, the same letter with
     the number ±1 modulo 12 (12 folds back to 1), or the same number with the
     other letter. For `2A`, the only valid keys are `1A`, `3A`, `2B`, and
     `2A`. Exact BPM never overrides an incompatible key.
   The set S contains *all* such valid candidates. There is no energy/score
   preference and no genre restriction: when |S| > 1, choose one candidate
   uniformly at random.
3. **N + 1 becomes the next N.** The chosen candidate is appended as the next
   queue item and becomes the anchor for the next step. Repeat one by one until
   the desired length L is reached or S is empty.
4. **Unindexed N.** If N is not in the Sound Index (for example an unindexed
   import, a remote track, or Apple Music), there is no transition to verify
   for N. The first appended row is a random unused Sound Index track that can
   start a strict chain (i.e. it has at least one valid successor); the next
   row is a random strict match of that seed, and every subsequent row matches
   the one before it. This ensures that even when the now-playing track has no
   Sound Index row, the first generated item that does have one still anchors
   the second generated item as a real match instead of labelling the whole
   tail "Shuffled · no match".
5. **Dead end / honest fallback.** If no indexed candidate exists (or the
   Sound Index has no strict pair at all for an unindexed predecessor), do not
   invent a nearest/incompatible pick: stop the chain; when there is no
   analysed continuation at all, the player's existing visible shuffle fallback
   runs and stays labelled `Shuffled · no match`. Exact-BPM incompatibility,
   mixed keys, and long-duration anchors must never collapse a valid indexed
   chain into that fallback.
6. **Order preservation.** The player appends the chain in the exact order the
   provider returned it. The fallback artist/album diversity reordering must
   not permute an analysed mix chain, because adjacency is what makes each
   step a valid BPM/Camelot match.
7. **Large libraries.** `djLoadTrackInfo` must chunk its id lookups (like
   `discoveryEnergies`) so a Sound Index with more than 999 tracks still yields
   the candidate pool instead of failing the query and falling back to shuffle.
8. **Documentation.** The algorithm above is documented in `README.md` under
   `## Keep Playing`.

### Test map (written before the implementation)

- `Tests/OwnerUIDecember14ContractTests.swift` — Jamendo pill parity, period
  menu caption label, README algorithm contract.
- `Tests/DiscoveryTests/KeepPlayingMixContinuationTests.swift`:
  - long-duration indexed anchor still fills a strict chain;
  - lowercase Camelot keys are normalized and matched;
  - multiple valid matches are chosen randomly (not always the lowest-energy
    score);
  - unindexed anchor chooses a chainable seed and the next row strictly matches
    the seed;
  - all existing strict-rule/harmonic tests continue to pass.
- `Tests/KeepPlayingTests.swift` — queue append preserves provider chain order
  even when the artist/album diversity lookback would reorder it.
- `Tests/DJTrackPrepStoreTests.swift` — `djLoadTrackInfo` returns metadata for
  a 1,200-track mock Sound Index.
- Updated `Tests/ListenTopSongsAndRecommendationsContractTests.swift` and
  `Tests/OwnerUIFixesContractTests.swift` to expect the explicit `Menu` label
  design, and the old Keep Playing genre test to assert the new strict chain
  rules without a genre restriction.
