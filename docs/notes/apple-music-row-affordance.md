# Row affordance: chevron, not ellipsis

Status: implemented on `fix/apple-music-queue-autoplay` (the single 1.1 PR).
Every row that opens the shared detail sheet now ends with `chevron.right`;
`ellipsis` is reserved for real `Menu` controls.

## The interaction being described

Apple Music rows in `Find` (and now in My Music's Apple Music scope) are not
navigation links. A row is one `Button` whose entire hit target opens the
shared `TrackDetail` sheet (`trackDetailSheet(for: $detail)` in
`Sources/Features/Find/AppleMusicFindView.swift`). Play Now / Play Next / Add
to Queue live inside that sheet, not in a row menu. Tapping never pushes a new
screen and never starts playback on the first tap.

Today those rows end with `Image(systemName: "chevron.right")`, marked
`.accessibilityHidden(true)`, while the row's accessibility hint says
"Opens track details":

```swift
Image(systemName: "chevron.right")
    .font(Typography.caption)
    .foregroundStyle(Palette.inkTertiary)
    .accessibilityHidden(true)
```

The same pattern is used by Find's Radio Talk, Podcasts (episode rows),
Curated Collections, Creative Commons, and Archive Collections browsers, and
by every ordinary track row in My Music, Playlists, Libraries and Listen.

## What the two glyphs mean on Apple platforms

- **Chevron (`chevron.right` / `chevron.forward`)** is a disclosure/forward
  indicator. It promises "this row leads somewhere" — usually a pushed detail
  screen. It is decorative: VoiceOver reads the row label, and the row's hint
  says what happens. It is *not* an action menu.
- **Ellipsis (`ellipsis`, `ellipsis.circle`)** means "more actions are
  available here". Conventionally it opens a `Menu` or contextual actions for
  the item. It is a control, not a destination marker.

Using the ellipsis for "opens a detail sheet" was a false affordance: a
sighted user expects a popover of actions, and a VoiceOver user who explores
the row may expect an adjustable "Actions" element that does not exist. The
glyph was hidden from accessibility, so nothing was *broken* for VoiceOver,
but the visual promise was still wrong for everyone else.

## Tap → detail-sheet model is the reason this is ambiguous

A sheet is neither a pure push nor a pure menu:

- It *navigates* (the user leaves the list to see one item), which argues for
  a chevron.
- It also *contains actions* (Play Now, Play Next, Add to Queue), which can
  tempt a designer toward an ellipsis.

For row-level affordance, what matters is what the **row tap** does, not what
the destination contains. The row tap navigates; the actions are one level
deeper. That is a disclosure, so a chevron is the honest glyph.

If the product wanted quick actions without opening the sheet, the right shape
is an ellipsis that is itself a `Menu` *next to* a row tap that opens details —
two distinct targets. That is more code, more accessibility surface, and a
second way to do the same thing the sheet already offers. It is not worth it
for a library browser.

## App-wide consistency

The app already splits cleanly by interaction type:

| Row behavior | Indicator used today | Examples |
| --- | --- | --- |
| Pushes another screen | `chevron.right` | `SourcesView`, `PlaylistsView` playlist rows, `PodcastsFindView` show rows, Watch/Settings links, Archive show rows |
| Opens a detail/actions sheet | `chevron.right` | Find Apple Music, Radio Talk, Curated, Creative Commons, Archive track rows, and every ordinary My Music/Listen/Playlist/Library track row |
| Opens an overflow `Menu` | `ellipsis` | `LibraryView` album actions, `PlaylistsView` playlist overflow, `NowPlayingView` actions |

The middle row used to be the outlier. Aligning it to `chevron.right` makes
the whole app read as: chevron = go look at this, ellipsis = do something to
this.

## Accessibility

- Keep the row as one combined element with a label that names the content and
  a hint that names the result ("Opens track details"). Do not expose the
  chevron or ellipsis as a separate element — it adds noise and implies a
  control that is not independently tappable.
- A chevron + "Opens track details" is consistent: VoiceOver users already
  learn chevron-rhymes-with-push from the rest of the app.
- If an ellipsis stays, it should imply a real menu; for a sheet-opening row it
  would need a hint like "Opens details and actions", which is longer and no
  more accurate than the current hint.

## Recommendation

1. In the Apple Music browser (Find and My Music's new scope) and every other
   row that opens `TrackDetail` on tap, the trailing affordance is now
   `chevron.right`, kept `.accessibilityHidden(true)`, with the row's existing
   "Opens track details" hint.
2. `ellipsis` / `ellipsis.circle` stays reserved for real `Menu` controls, as
   `LibraryView`, `PlaylistsView`, and `NowPlayingView` already do.
3. This shipped as one sweep so the new My Music pill cannot drift from the
   rest of the app. It is a visual-only change; no model, policy, or queue
   behavior moved with it.
