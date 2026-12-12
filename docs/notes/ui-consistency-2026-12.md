# UI consistency pass — December 2026

Status of the owner's UI-consistency checklist after the
`feat/ui-consistency` change.

| Goal | Where it lives | Evidence |
|---|---|---|
| Consolidate typography into three sizes | `Sources/DesignSystem/Typography.swift`, `WatchApp/Views/WatchDesign.swift` | `title`/`body`/`footnote`; every legacy alias maps onto one of the three; UI dirs contain no raw `.font(.caption…)`-style sizes |
| Unify Find and My Music filter pills | `Sources/DesignSystem/FilterPill.swift` | shared `FilterPillLabel` used by Find, My Music search, My Music scopes, Settings presets, and the remote-library picker |
| Unify library, queue and search-result rows | `MediaRowText` + `TrackRowThumbnail` in `Sources/Features/Components.swift` | adopted by `TrackRowView`, `QueueRow`, `LibraryBrowseEntryRow`, unified search results, and the Find/Jamendo remote result rows |
| Use standard list spacing in Listen's Most Listened shelves | `Sources/Features/Listen/ListenShelf.swift` | rows use `Metrics.rowVerticalPadding`, the 44 pt minimum hit target, `Metrics.spacingS`, and the shared `Divider().overlay(Palette.hairline)` separator from My Music/Find |
| Put Podcasts and Apple Music at the end of the Find pill rail | `Sources/Features/Find/FindView.swift`, `Tests/CreativeCommonsFindTests.swift` | Find order is Jamendo, Radio & Talk, Classical, archive collections, Podcasts, Apple Music, matching My Music's scope order |
| Fix queue reorder touch targets | `Sources/Features/NowPlaying/UpNextView.swift` | both chevrons are `Metrics.minimumHitTarget` × `Metrics.minimumHitTarget` (44 × 44) |
| Centralize spacing, artwork and radii | `Sources/DesignSystem/Metrics.swift` | spacing scale, artwork sizes, corner radii, row padding, chip/button heights; row and corner literals replaced in the UI |
| Standardize primary/secondary buttons | `Sources/DesignSystem/ActionButtons.swift` | `PrimaryActionButtonStyle` / `SecondaryActionButtonStyle`; applied to onboarding, add-source/folder/remote sheets, genre picker, playlists, EQ, and Support |
| Remove text shrinking and fixed text heights | UI directories | no `minimumScaleFactor`; fixed text/button/field heights changed to `minHeight`; Your Listening keeps a scaled minimum, not a fixed height |
| Standardize sheet headers and navigation chrome | `SheetGrabber` / `SheetHeader` in `Sources/Features/Components.swift` | add-source/folder/remote, playlist create/add, and remote-folder sheets share the header; dismiss chrome installed on the remaining presentation sites |
| Audit light/dark contrast and VoiceOver | `Palette` assets, `Tests/UIConsistencyContractTests.swift` | every semantic foreground pair is asserted at ≥ 4.5:1 in both appearances; selected pills, sheet headers, and decorative glyphs carry the right traits/labels |
| Equivalent Watch design principles | `WatchApp/Views/WatchDesign.swift`, `WatchApp/Views/Kit/*` | same three-size scale, 44 pt minimum targets, no text shrinking, shared pill styles |
| UI consistency linting and regression tests | `scripts/design-ratchet.txt`, `scripts/check-ci-guards.sh`, `Tests/UIConsistencyContractTests.swift` | ratchet forbids text shrinking/raw system text styles; source contracts run under `swift test` |
| Regenerate website and App Store screenshots | `.github/workflows/app-store-screenshots.yml` | runs automatically after the merged `main` TestFlight workflow; screenshots require an Xcode simulator and cannot be produced on the Linux work host |

Screenshot regeneration note: the existing workflow captures iPhone, iPad, Watch,
and CarPlay light/dark pairs and uploads the combined artifact. The localized
site gallery lives on this repository's `gh-pages` branch
(`johnarleyburns.github.io/parso-tonearm`); the 2026-12-12 build-1153 refresh
updated the Listen and Find images and pill-order copy there. The studio site
(`~/github/parsoguru`) has no Platterhead screenshot gallery; its icon and copy
are unaffected by this pass.
