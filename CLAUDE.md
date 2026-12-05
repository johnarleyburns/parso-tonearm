# CLAUDE.md

## NEVER destroy user data — absolute rule

This rule outranks every feature, cleanup, migration, dedupe, import, sync, repair, and "legacy" path in this repository. If a change could remove, overwrite, null out, or cascade user-owned rows or files, stop and design a non-destructive path instead.

- **No automatic deletion.** Launch, bootstrap, background work, schema migrations, repairs, and dedupe passes must never `DELETE`, `deleteAll`, `removeItem`, drop tables, erase databases, or null out identity fields that belong to the user's library, history, playlists, favorites, artwork, downloads, or settings.
- **Migrations are additive and preserving.** Add columns/tables/indexes and backfill; do not delete or null rows. A migration must not infer that a row is disposable from a missing, empty, or legacy-looking field. Preserve unknown rows.
- **"Legacy" means preserve, not purge.** Mark old rows unsupported/hidden/unavailable and offer reconnect or cleanup; never delete them automatically because a newer connector or schema exists.
- **Destructive actions are user-initiated only.** A delete/clear action must have an explicit confirmation that says exactly what will be lost, must create a verified backup first, and must offer restore. No destructive action may be reachable from a background task or an unconfirmed tap.
- **Back up before touching user data.** Any migration that may rewrite user rows must take a consistent on-disk backup, keep several versions, and prove the backup opens and restores.
- **Tests must prove preservation.** Every migration/cleanup/dedupe change needs a test asserting the user's rows survive. Never encode deletion of user records as the expected behavior in a test.
- **Identities are not display copy.** Do not localize, rename, or reformat stable source titles, folder paths, account labels, or other lookup keys. Separate display strings from identity columns.
- **When in doubt, stop and ask the owner.** "Cleanup" is never sufficient reason to lose data.

This has already gone wrong once: migration v58 nulled every Google Drive source's `originalURL`, and a launch purge then deleted those sources, cascading away their tracks, albums, playlists, favorites, and play history. Do not repeat that pattern.

This rule applies to every repository under `~/github`, not only Tonearm.

## Swift 6 hard rule

Tonearm is fully on Swift 6 language mode with complete strict-concurrency checking and is kept as warning-free as the selected toolchain permits. Do not introduce or permit any deviation, mixed Swift modes, warning suppression, or unexplained concurrency escape hatch. A commit runs `swift test` only; a push runs no tests. There is no simulator-based UI test suite in this repo — CI and local dev environments cannot reliably run one (simulators crash/are unavailable in this project's CI/CD), so none exists to maintain. Do not add one back.

## GitHub CLI only

Always use the `gh` CLI directly for every GitHub interaction (issues, PRs, comments, reviews, checks, runs, labels). Do not try any other GitHub integration or tool first on the assumption it might work here — it doesn't, and attempting it before falling back to `gh` wastes turns and time for no benefit.

## Three rules that get broken by being helpful

- **One task, one small branch, one PR, squash-automerge — direct push to `main` is blocked.** GitHub branch protection on `main` (added 2026-11-09) requires a pull request plus the `validate` status check (`.github/workflows/pr-validation.yml`); a bare `git push origin main` is rejected by GitHub itself (`GH013`, "Changes must be made through a pull request"). This supersedes the project's earlier "work on main, no branches" preference, which assumed direct push was possible. The workflow, per task:
  1. Commit to a small, disposable, task-named branch off `main` (one task per commit, same discipline as before).
  2. `git push -u origin <branch>`, then `gh pr create` into `main`.
  3. `gh pr merge <PR> --auto --squash --delete-branch` — do this without asking first. `pr-validation.yml` is read-only (no write token, no signing/release secrets), so opening the PR cannot by itself trigger a TestFlight build; only an actual push to `main` can, and `.github/workflows/ios.yml` gates its archive/upload job to `github.event_name != 'pull_request'`. The automerge step is therefore the real approval gate the old "ask before push" rule was protecting — it only lands once `validate` passes, and the owner can always stop a PR by disabling automerge or by saying so before it's opened.
  4. `--delete-branch` deletes the branch on merge (the repo's own `deleteBranchOnMerge` setting is `false`, so this flag — not the default — is what prevents agents from leaving abandoned branches behind).

- **One PR validation workflow.** `pr-validation.yml` owns the required `validate` check. `ios.yml` runs on main pushes/manual dispatch only, keeping merged-code tests as the gate before TestFlight signing/upload. Do not add a second full PR test job.
- **CI builds device targets only.** Use unsigned generic destinations `generic/platform=iOS` and `generic/platform=watchOS` for compile checks. Never build for a simulator, boot one, or run simulator/UI tests in CI/CD. No attached device is needed for these compile checks.
- **CI host tests use `swift test`.** That is the only test runner in this repo. There used to be a Docker-backed UI regression suite (`TonearmUIRegressionTests`/`TonearmUIRegression`, `make test-ui-regression`) and a separate simulator-based smoke suite (`TonearmUITests`/`WatchUITests`, `make test-ui`) — both were deleted (2026-11): this project's CI/CD cannot run a simulator at all, so neither suite was ever actually exercised, and keeping dead, unrunnable test infrastructure around is worse than having none. Do not reintroduce a simulator-dependent test target, scheme, or Makefile target.
- **Jamendo starter taxonomy and eligibility are fixed contracts.** `Sources/Remote/Providers/JamendoGenreProvider.swift` is the sole genre/subgenre authority. Generate `tools/starter-catalog/jamendo_taxonomy_v1.json` from it with `python3 -I tools/starter-catalog/generate_taxonomy.py --tree Sources/Remote/Providers/JamendoGenreProvider.swift --out tools/starter-catalog/jamendo_taxonomy_v1.json`; do not hand-curate a reduced subset or query a leaf with a parent-plus-leaf AND filter. Every Jamendo track is approved for Tonearm's free open-source use: retain any source license metadata for attribution, but **never exclude a starter candidate by license or missing license URL**. Eligibility is limited to a resolvable/downloadable track with valid identity, title, artist, duration, and the node's verified leaf tag.
- **Jamendo licensing is cleared at the account level — do not raise, question, or gate work on individual Jamendo track licenses anywhere in this repo.** The owner has a direct agreement with Jamendo covering Tonearm's use of Jamendo content, including tracks permanently mirrored into redistributed release assets (e.g. Starter Blends' AAC pack). A track's specific CC variant (BY, BY-NC-ND, BY-SA, etc.) is not a usability gate for any Jamendo-sourced feature; retain license metadata for attribution only, never as an inclusion/exclusion filter, and never add CC0-only or similar license-based restrictions to new code, docs, or comments.
- **Never use `git commit --no-verify` on your own initiative.** The commit hook is mandatory; fix the underlying failure or stop and report the blocker. The one exception: the owner may explicitly ask, in the moment, for a specific commit to skip it (e.g. to avoid re-running the ~5 minute local suite when it was already run by hand immediately before) — that is the owner's call to make, not a standing permission, and it does not carry over to later commits without asking again each time.
- **Test-driven development is the repository's development method.** For every behavior change, begin with a focused test that expresses the requested outcome and fails against the current code; only then implement the smallest change that makes it pass, and refactor only while the suite remains green (red → green → refactor). A behavior change is not complete without its test. For UI behavior, use the narrowest reliable automated UI, snapshot, baseline, or harness test; if automation is genuinely impossible, explain why in the PR and record the narrowest reliable manual verification. Do not write implementation first and add a confirming test afterward.
- **Automated issue-intake worker contract:** in the non-interactive issue-to-PR workflow, save the requested source and test edits in the worktree. Do not personally commit, push, or open the PR because the wrapper publishes a validated saved diff. Before responding, run `git diff --check`, report `git diff --name-only`, run required tests in the foreground (never background them), and audit the actual saved diff against the issue. A prose-only description is not a deliverable.
- **Perform a completion audit before committing a PR:** re-read the entire issue and compare every requirement and acceptance criterion against the actual diff and tests. Fix every gap found, then repeat the audit until no gaps remain. Do not commit, open, or update a PR while a known issue requirement is unaddressed.
- **TestFlight labels are a state machine, not human QA:** `testflight-uploaded` means Apple accepted the binary; `testflight-processing` means Apple has not finished; `ready-for-qa` means App Store Connect reports the exact build `VALID`; `testflight-distribution-confirmed` is extra group evidence; and `testflight-access-unverified` means only that the group lookup was unavailable or empty. Never add `ready-for-qa` merely because an upload command succeeded.
- **Human QA belongs on the issue:** after installing the exact version/build, record device, OS, issue-specific scenario, and pass/fail in the issue checklist. A failure starts a repair cycle and must not be hidden by TestFlight labels.
- **Merged issue-worker PRs auto-close their issue; `qa-failed` reopens it.** `issue-to-pr.sh` puts `Closes #N` in the generated PR body so GitHub closes the issue on merge — that closure is for backlog tracking only, never evidence of QA. When device QA then fails, apply the `qa-failed` label on the (now closed) issue: `issue-backlog-reconcile.yml`'s `labeled` trigger reopens it and the controller restarts implementation, same as it always has for a still-open issue.

## Mandatory production-regression workflow (red → green)

`make tonearm-production-regression` (`scripts/run-production-regression.sh`) runs the hermetic
`TonearmProductionRegressionTests` target: production queue actions, player-adapter call
verification, deterministic render/baseline comparison, accessibility strings and resource-lease
checks. No Docker, network, model download, signing secret or device. `scripts/ci-validate.sh` (used by
PR validation and the issue worker) runs it, so a failing assertion fails the PR; a generic
`swift test` pass is not evidence for issue work.

For every issue:
1. Reproduce the failing behavior: add/strengthen a harness test (or baseline) and run the command; it must fail with the screen/state/assertion named.
2. Implement the fix.
3. Rerun `make tonearm-production-regression` until green. Failures leave the actual render and diff in `.build/production-regression-artifacts` (override with `TONEARM_HARNESS_ARTIFACT_DIR`).
4. Audit production call sites (the shipping code must call the new path, not only a helper) and re-read the issue checklist.
5. Record requirement → production call site → test evidence in the PR.

Baselines live in `Tests/ProductionRegression/Baselines`; re-record only deliberately with
`TONEARM_HARNESS_RECORD=1` and review the diff. Launch keys (`TONEARM_HARNESS_ROUTE`,
`..._ACCESSIBILITYCATEGORY`, `..._COLORSCHEME`, `..._REDUCEMOTION`, `..._BASELINEDIR`, or
`-TonearmHarness<Key>` arguments) inject the configuration.

TestFlight upload is delivery only. It is not validation, and physical-device QA must never be fabricated or inferred from the harness or an upload.

## Git hook timeouts

- The pre-commit hook runs `swift test` only now; a normal command timeout is enough.
- `git push` needs no extra timeout; the pre-push hook runs no tests by repository policy. The pre-commit hook is the gate, so nothing is skipped by pushing.

## Xcode build and Watch AppIcon catalog — do not regress this

`Tonearm` is a multi-platform scheme: it builds the iOS app and embeds the
`TonearmWatch` watchOS app. Never pass `-sdk iphonesimulator` or `-sdk iphoneos`
to that scheme. That global override forces the embedded Watch target through
the iOS SDK; `actool` then reports the misleading error:

```
The stickers icon set, app icon set, or icon stack named "AppIcon" did not have any applicable content.
```

Both apps get `AppIcon` from the designer's Icon Composer file
`Resources/AppIcon.icon`: iOS uses its squares, and `TonearmWatch` (which lists
it in its `project.yml` sources) uses its watchOS circle, the 1088 canvas. There
is intentionally **no** `WatchApp/Assets.xcassets/AppIcon.appiconset`; do not
re-add one or any PNG icon set, because two icons named `AppIcon` clash. Edit
the icon only in Icon Composer. Use destinations so Xcode selects each target's
platform correctly:

**Absolute command rule: never run `xcodebuild -scheme Tonearm ... -sdk
iphonesimulator...` or `... -sdk iphoneos...`, even when validating the iOS 27
app.** The global SDK flag is invalid for this composite scheme. If an iOS
destination is unavailable, fix/select the destination or build the standalone
`TonearmWatch` scheme with a watchOS destination; do not add the global SDK
override.

```sh
xcodebuild build -project Tonearm.xcodeproj -scheme Tonearm \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
xcodebuild build -project Tonearm.xcodeproj -scheme TonearmWatch \
  -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO
```

Before changing the icon or the Watch catalog, run
`bash scripts/verify-watch-icon-catalog.sh`. It fails if a Watch appiconset
reappears, then compiles `WatchApp/Assets.xcassets` + `Resources/AppIcon.icon`
with the real watchOS `actool` and fails unless it writes
`CFBundleIconName = AppIcon`. `swift test` also runs `WatchAppIconCatalogTests`,
which checks the `.icon` declares the watchOS circle, is in the `TonearmWatch`
sources, and compiles with watchOS `actool`; therefore an icon regression
fails the normal commit test with the repair instructions in the failure text.
`make ci-guards` and CI run the standalone compiler check automatically. If the error
appears again, first inspect the logged `actool` command: if it says
`--platform iphonesimulator` while compiling `WatchApp/Assets.xcassets`, fix
the build invocation to use a destination; only if it says `--platform
watchos` should `AppIcon.icon` be repaired (in Icon Composer, with watchOS enabled). If `project.yml` changes,
regenerate with `make project` and rerun both platform-specific builds.

Run every iOS/watchOS build command sequentially, never concurrently: do not
background an `xcodebuild`, use `&`, launch two destinations, or use a
parallel build wrapper. They resolve shared SwiftPM packages and can otherwise
race while creating or replacing the same DerivedData/checkouts, producing
misleading package checkout or permission failures. The only valid order is
iOS build first, then watchOS build, then any package tests.

SwiftPM package tests are the exception: run `swift test` with its normal
parallel test execution so the suite finishes in a reasonable time. The local
test runner (`scripts/run-local-test-suite.sh`) remains single-flight at the
runner level—it waits for any existing invocation to finish—but its Swift test
phase must not add `--no-parallel`. `make test-integration` should likewise
use the default parallel SwiftPM test execution. Do not run multiple
independent `swift test` processes concurrently against the same checkout.

After a pushed change has green CI, regularly clean local build products so
stale DerivedData and SwiftPM artifacts do not accumulate or mask a clean-build
problem. Only remove the exact repository `.build` directory and this
repository's `Tonearm-*` DerivedData directory; do not remove shared
`ModuleCache.noindex` or other projects' caches. Cache cleanup may run in the
background only after all local builds/tests have exited, and its completion
must be verified before starting another build:

```sh
find .build -mindepth 1 -depth -delete 2>/dev/null || true
rmdir .build 2>/dev/null || true
find "$HOME/Library/Developer/Xcode/DerivedData/Tonearm-<exact-id>" \
  -mindepth 1 -depth -delete
rmdir "$HOME/Library/Developer/Xcode/DerivedData/Tonearm-<exact-id>"
```

## No silent/magic background work — always visible, always in the user's control

Any background or automatic behavior (indexing, downloading a model, syncing, migrating data, retrying) must tell the user what is happening in the moment it's happening, not just eventually succeed or fail silently. Concretely:

- If the UI shows a count or progress number, it must reflect real, current work — never a number that looks like progress while nothing is actually advancing (e.g. "Indexing 2,693 tracks…" while the real blocker is an unmet precondition upstream of any indexing actually starting). When work can't proceed, say the specific reason (downloading a model, waiting for power/charging, thermal, paused, an error) — never collapse a real blocked/waiting state into a generic in-progress label.
- Every such state must be inspectable from Settings (or the relevant status screen): what's running, why, and since when — not just a spinner.
- The user must be able to stop, pause, retry, or undo the action from the same surface that reports it — a "magic" action nothing can interrupt or reverse is not acceptable, even if it usually finishes fine.
- When adding a new automatic/background feature, design its status surface and its stop/retry control in the same change that adds the feature — not as a follow-up.


## App Store submission packet (Guideline 2.1)

Guideline 2.1 “Information Needed” rejections are usually a missing submission packet, not a code failure. Before submitting any build, complete every item below and put the answers in **App Review Information → Notes** (or attach the files):

1. **Physical-device screen recording** on the latest OS. Start at app launch and show the typical user flow. If applicable, include account sign-up/login/deletion, user-generated content/reporting/blocking, and the paid-content/feature flow. A simulator recording is not a substitute for the requested physical-device recording.
2. **Purpose and target audience**: the problem the app solves and the value it provides.
3. **Setup and access instructions** for every main feature, including demo credentials, sample files, and any required pairing/import steps.
4. **External services, tools, and platforms** used for core functionality: data providers, authentication, payments, AI/LLM services, etc.
5. **Regional differences**, or an explicit confirmation that behavior is consistent in every region.
6. **Authorization for protected third-party material** if the app uses licensed content or operates in a regulated industry.

Also:
- Submit every **In-App Purchase** in the same submission as the app. The first IAP must not be left in `READY_TO_SUBMIT`; confirm the IAP item is `READY_FOR_REVIEW` and the product is `WAITING_FOR_REVIEW` after resubmitting.
- Screenshots must show the app in use (Guideline 2.3.3), not title art, a login page, or a splash screen.
- Test the exact submitted build on every supported physical device before submitting.
- Never leave a placeholder such as `[PASTE LINK HERE]` in the Notes field. Replace it with the real link/credentials before resubmitting.

Platterhead specifics:
- Local/remote music player; no account/login/UGC.
- External services: archive.org, Jamendo, Dropbox, Google Drive, OneDrive, pCloud, Box, Subsonic/Navidrome, WebDAV, Jellyfin, Emby, Plex, and Apple StoreKit. No telemetry, ads, or third-party AI service.
- Only IAP: optional one-time contribution; it unlocks nothing and only adds a Supporter badge. All features are free.
- Jamendo licensing is cleared at the account level; retain source license metadata for attribution, never as an eligibility gate.
