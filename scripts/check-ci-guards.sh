#!/bin/bash
# The repository's structural guards — `make ci-guards`, and the step CI runs.
#
# WHY THIS IS A SCRIPT AND NOT INLINE YAML. These three checks lived as inline
# `run:` blocks in .github/workflows/ios.yml, which means they could only ever
# run on a push. The first push of the DJ work (2026-08-17) died on one of them
# — the StoreKit grep, on a false positive it had been carrying for months —
# after a full test job, when the same check takes under a second on a laptop.
# A guard nobody can run before pushing is a guard that fails at the most
# expensive possible moment.
#
# Each check exits non-zero with the offending files named. Run it any time;
# it reads the tree and writes nothing.

set -uo pipefail

cd "$(git rev-parse --show-toplevel)"

# Several guards search with ripgrep. Without it each search came back empty and
# the guard passed, which is how a fixed font size reached main unflagged.
if ! command -v rg >/dev/null; then
  echo "ripgrep (rg) is required for the structural guards: brew install ripgrep" >&2
  exit 1
fi

status=0

# ── Design ratchet ─────────────────────────────────────────────────────────
echo "==> Design ratchet"
ratchet_file=scripts/design-ratchet.txt
ratchet_ok=1
count_matches() {
  local pattern="$1"
  rg -n --glob '*.swift' "$pattern" Sources 2>/dev/null | wc -l | tr -d ' '
}
check_ratchet() {
  local key="$1" pattern="$2" label="$3"
  local baseline current
  baseline=$(grep -E "^${key}=" "$ratchet_file" | cut -d= -f2)
  current=$(count_matches "$pattern")
  if [ -z "$baseline" ] || [ "$current" -gt "$baseline" ]; then
    echo "    ${label}: ${current} (baseline ${baseline:-missing})"
    status=1; ratchet_ok=0
  else
    echo "    ${label}: ${current}/${baseline}"
  fi
}
check_ratchet system_size 'system\(size:' 'fixed fonts'
check_ratchet color_literals 'Color\.(white|black)|Color\(hex:' 'color literals'
check_ratchet preferred_dark 'preferredColorScheme\(\.dark\)' 'forced dark mode'
check_ratchet print_calls '\bprint\(' 'print calls'
check_ratchet animation_calls 'withAnimation|\.animation\(' 'animation calls'
check_ratchet text_shrink 'minimumScaleFactor' 'text shrinking'
check_ratchet raw_text_styles '\.font\(\.(caption2|caption|footnote|callout|subheadline|headline|title3|title2|title|largeTitle|body)' 'raw text styles'
while IFS='|' read -r kind file token reason; do
  [ "$kind" = "allowlist" ] || continue
  if [ -z "$file" ] || [ -z "$token" ] || [ -z "$reason" ]; then
    echo "    allowlisted design line is missing a reason: $file"
    status=1; ratchet_ok=0
  fi
done < "$ratchet_file"
[ "$ratchet_ok" = "1" ] && echo "    OK"

# ── Watch UI consistency ───────────────────────────────────────────────────
# The Watch target cannot link the phone design module, but it must obey the
# same rules: no text shrinking and no raw system text styles outside its
# WatchTypography tokens.
echo "==> Watch UI consistency"
WATCH_SHRINK=$(rg -n --glob '*.swift' 'minimumScaleFactor' WatchApp/Views 2>/dev/null || true)
WATCH_RAW_TEXT=$(rg -n --glob '*.swift' '\.font\(\.(caption2|caption|footnote|callout|subheadline|headline|title3|title2|title|largeTitle|body)' WatchApp/Views 2>/dev/null || true)
if [ -n "$WATCH_SHRINK$WATCH_RAW_TEXT" ]; then
  echo "$WATCH_SHRINK"
  echo "$WATCH_RAW_TEXT"
  echo "    Watch UI must use WatchTypography and minimum-height controls"
  status=1
else
  echo "    OK"
fi

# ── Dynamic palette asset names ─────────────────────────────────────────────
# Palette colors live inside the `Palette` asset-catalog group, but the group
# is not part of the runtime asset name. Keep this exact regression out: a
# `Color("Palette/ink")` lookup misses and can make all foregrounds clear.
echo "==> Dynamic palette asset names"
PALETTE_GROUP_LOOKUPS=$(rg -n 'Color\("Palette/' Sources/DesignSystem/Palette.swift || true)
if [ -n "$PALETTE_GROUP_LOOKUPS" ]; then
  echo "    Palette asset lookups must omit the catalog group prefix:"
  echo "$PALETTE_GROUP_LOOKUPS" | sed 's/^/      /'
  status=1
else
  echo "    OK"
fi

# ── Palette appearance coverage ────────────────────────────────────────────
# A missing asset or an invalid runtime name can make every semantic foreground
# clear. Require every semantic token to have a universal value and an explicit
# dark appearance, so both sides of the System/Light/Dark setting stay visible.
echo "==> Palette appearance coverage"
palette_ok=1
for token in background surface surfaceRaised ink inkSecondary inkTertiary hairline accent accentOnFill success danger; do
  asset="Resources/Assets.xcassets/Palette/${token}.colorset/Contents.json"
  if [ ! -f "$asset" ]; then
    echo "    missing palette asset: $asset"
    status=1; palette_ok=0
    continue
  fi
  if ! grep -q '"idiom":"universal"' "$asset" ||
     ! grep -q '"appearance":"luminosity"' "$asset" ||
     ! grep -q '"value":"dark"' "$asset"; then
    echo "    palette asset lacks universal + dark appearances: $asset"
    status=1; palette_ok=0
  fi
done
[ "$palette_ok" = "1" ] && echo "    OK"

# ── Watch app icon catalog ─────────────────────────────────────────────────
#
# The iOS app embeds a watchOS app. Its icon catalog must be validated with
# watchOS actool; compiling it with `-sdk iphonesimulator` is the wrong test and
# produces the misleading "no applicable content" error for a valid watch icon.
echo "==> Watch app icon catalog"
if bash scripts/verify-watch-icon-catalog.sh; then
  :
else
  status=1
fi

# ── Swift 6 contract ────────────────────────────────────────────────────────
echo "==> Swift 6 contract"
if bash scripts/check-swift6.sh; then
  echo "    OK"
else
  status=1
fi

# ── StoreKit import boundary (Ground rule #2) ───────────────────────────────
#
# `import StoreKit` is permitted ONLY under Sources/Support/ — the sole
# remaining purchase (the optional "Contribute to Development" consumable)
# lives there. Any other occurrence leaks the StoreKit dependency past that
# boundary. (There is no Pro entitlement/paywall left to carve an exception
# for — see docs/plans/unified-my-music-transition-lab-status.md §11.)
#
# **Match the import statement, not the phrase**, not a bare substring — a
# doc comment that merely mentions "import StoreKit" in prose must not trip
# this guard.
echo "==> StoreKit import boundary"
LEAKS=$(grep -rlnE "^[[:space:]]*import StoreKit([[:space:]]|$)" Sources WatchApp \
  | grep -v "^Sources/Support/" \
  || true)
if [ -n "$LEAKS" ]; then
  echo "    StoreKit import leaked outside Sources/Support/:"
  echo "$LEAKS" | sed 's/^/      /'
  status=1
else
  echo "    OK"
fi

# ── No FullAnalysis in Tonearm (indexing must stay on the lean, minimal-sampling path) ──
echo "==> No FullAnalysis in Tonearm"
LEAKS=$(grep -rnE "FullAnalysis\.(run|analyze)\(|TrackAnalyzer\(" Sources Tests || true)
if [ -n "$LEAKS" ]; then
  echo "    FullAnalysis/TrackAnalyzer called directly — Tonearm must use LeanAnalysis:"
  echo "$LEAKS" | sed 's/^/      /'
  status=1
else
  echo "    OK"
fi

# ── Codename leak (Platterhead is the product name; Tonearm is internal) ────
echo "==> Codename leak"
codename_ok=1

# (a) project.yml CFBundleDisplayName must be Platterhead (suffixed variants allowed)
DISPLAY_NAMES=$(grep 'CFBundleDisplayName:' project.yml | sed 's/.*CFBundleDisplayName: *//' || true)
while IFS= read -r name; do
  if [ -n "$name" ] && [[ "$name" != *Platterhead* ]]; then
    echo "    CFBundleDisplayName does not contain Platterhead: '$name'"
    status=1; codename_ok=0
  fi
done <<< "$DISPLAY_NAMES"

# (b) No user-visible "Tonearm" in Swift string literals or Info.plist string
# values. Grep only for "Tonearm" inside double-quoted strings (catches
# user-facing copy), then exclude the internal quoted-string uses:
#   "tonearm" (URL scheme), "TonearmShareExtension" (NSError domain),
#   "TonearmOAuthClientIDs"/"TonearmOAuthClientSecrets" (plist keys),
#   "Tonearm/StreamCache" etc. (on-disk dirs), PROVISIONING_PROFILE_SPECIFIER.
UI_DIRS=(Sources/Features Sources/App Sources/Widgets Sources/Intents
         Sources/DesignSystem WidgetsExtension ShareExtension WatchApp)

for dir in "${UI_DIRS[@]}"; do
  [ -d "$dir" ] || continue
  LEAK=$(grep -rIE '"[^"]*Tonearm[^"]*"' "$dir" \
    | grep -v '"tonearm"' \
    | grep -v '"TonearmDropboxClientID' \
    | grep -v '"TonearmGoogleDriveClientID' \
    | grep -v '"TonearmOneDriveClientID' \
    | grep -v '"TonearmPCloudClientID' \
    | grep -v '"TonearmPCloudClientSecret' \
    | grep -v '"TonearmShareExtension"' \
    | grep -v 'appendingPathComponent("Tonearm' \
    | grep -v 'PROVISIONING_PROFILE_SPECIFIER' \
    || true)
  if [ -n "$LEAK" ]; then
    echo "    Codename leak found in $dir:"
    echo "$LEAK" | sed 's/^/      /'
    status=1; codename_ok=0
  fi
done
[ "$codename_ok" = "1" ] && echo "    OK"

# ── Watch architecture boundary ────────────────────────────────────────────
echo "==> Watch architecture boundary"
watch_ok=1
WATCH_TARGET=$(sed -n '/^  TonearmWatch:/,/^schemes:/p' project.yml)
for product in TonearmWatchProtocol TonearmWatchCore; do
  if ! printf '%s\n' "$WATCH_TARGET" | grep -q "product: $product"; then
    echo "    TonearmWatch is missing scoped product $product"
    status=1; watch_ok=0
  fi
done
# Phase 6 deleted TonearmWatchLegacyCore. The watch must never link it again.
if printf '%s\n' "$WATCH_TARGET" | grep -q 'product: TonearmWatchLegacyCore'; then
  echo "    TonearmWatch links the deleted TonearmWatchLegacyCore"
  status=1; watch_ok=0
fi
if printf '%s\n' "$WATCH_TARGET" | awk '
  /- package: TonearmCore/ { pending = 1; next }
  pending && /product: TonearmWatch(Protocol|Core)/ { pending = 0; next }
  pending && /product:/ { exit 1 }
  END { exit pending ? 1 : 0 }
'; then :; else
  echo "    TonearmWatch links broad TonearmCore"
  status=1; watch_ok=0
fi

WATCH_CLOUD_LEAKS=$(grep -rlnE '^[[:space:]]*import[[:space:]]+CloudKit([[:space:]]|$)|CKContainer|iCloud\.com|OAuthToken|CredentialStore' WatchApp Sources/WatchProtocol Sources/WatchCore 2>/dev/null || true)
if [ -n "$WATCH_CLOUD_LEAKS" ]; then
  echo "    CloudKit/credential code leaked into the watch closure:"
  echo "$WATCH_CLOUD_LEAKS" | sed 's/^/      /'
  status=1; watch_ok=0
fi

# Phase 6: GRDB is gone from the watch closure entirely. Any watch-linked GRDB fails.
WATCH_GRDB=$(grep -rlnE '^[[:space:]]*import[[:space:]]+GRDB([[:space:]]|$)' WatchApp Sources/WatchProtocol Sources/WatchCore 2>/dev/null || true)
if [ -n "$WATCH_GRDB" ]; then
  echo "    GRDB is not permitted anywhere in the watch closure:"
  echo "$WATCH_GRDB" | sed 's/^/      /'
  status=1; watch_ok=0
fi
if ls Sources/WatchLegacy >/dev/null 2>&1; then
  echo "    Sources/WatchLegacy must not exist after the Phase 6 cutover"
  status=1; watch_ok=0
fi

# The watch may sign with an App Group (watch redesign A2: Now Playing state shared with its
# Smart Stack widget) and nothing else — no iCloud, keychain or push entitlements in the closure.
WATCH_ENTITLEMENTS=$(printf '%s\n' "$WATCH_TARGET" | sed -n 's/.*CODE_SIGN_ENTITLEMENTS:[[:space:]]*//p' | head -1)
# Xcode project settings commonly retain this placeholder; PlistBuddy needs a
# filesystem path in CI rather than the unexpanded build-setting spelling.
WATCH_ENTITLEMENTS=${WATCH_ENTITLEMENTS/'$(SRCROOT)'/$PWD}
WATCH_ENTITLEMENTS=${WATCH_ENTITLEMENTS%;}
[[ "$WATCH_ENTITLEMENTS" = /* ]] || WATCH_ENTITLEMENTS="$PWD/$WATCH_ENTITLEMENTS"
if [ -n "$WATCH_ENTITLEMENTS" ]; then
  WATCH_ENTITLEMENT_KEYS=$(/usr/libexec/PlistBuddy -c Print "$WATCH_ENTITLEMENTS" 2>/dev/null \
    | sed -n 's/^    \([A-Za-z0-9._-]*\) = .*/\1/p' | sort -u)
  if [ "$WATCH_ENTITLEMENT_KEYS" != "com.apple.security.application-groups" ]; then
    echo "    TonearmWatch entitlements may only declare App Groups (found: ${WATCH_ENTITLEMENT_KEYS:-unreadable})"
    status=1; watch_ok=0
  fi
fi
if ! grep -q 'cloudKitDatabase: \.none' Sources/WatchCore/Bootstrap/WatchStoreBootstrap.swift; then
  echo "    SwiftData watch store lacks explicit CloudKit opt-out"
  status=1; watch_ok=0
fi
for model in WatchTrackModel WatchPlaylistModel WatchPlaylistEntryModel WatchAssetModel WatchDownloadJobModel WatchDownloadRootModel WatchPlaybackStateModel WatchSyncStateModel; do
  if ! grep -q "class $model" Sources/WatchCore/Library/WatchLibraryModels.swift; then
    echo "    versioned Watch schema is missing $model"
    status=1; watch_ok=0
  fi
done
for stable_id in trackID playlistID entryID requestID rootID stateID; do
  if ! grep -q "@Attribute(\.unique) public var $stable_id" Sources/WatchCore/Library/WatchLibraryModels.swift; then
    echo "    Watch schema lacks unique stable ID: $stable_id"
    status=1; watch_ok=0
  fi
done
if ! grep -q 'enum WatchSchemaV1: VersionedSchema' Sources/WatchCore/Bootstrap/WatchStoreBootstrap.swift ||
   ! grep -q 'migrationPlan: WatchSchemaMigrationPlan.self' Sources/WatchCore/Bootstrap/WatchStoreBootstrap.swift; then
  echo "    Watch store must open through a versioned schema and migration plan"
  status=1; watch_ok=0
fi
if grep -q 'fatalError(' Sources/WatchCore/Bootstrap/WatchStoreBootstrap.swift; then
  echo "    Watch store bootstrap must never fatalError on an unreadable store"
  status=1; watch_ok=0
fi
# The launch scan must not invent checksums; only reconciliation hashes files.
if grep -rq 'pending-validation' Sources/WatchCore; then
  echo "    Watch recovery must not fabricate a checksum"
  status=1; watch_ok=0
fi
# Phase 6 flipped the cutover: SwiftData is the only watch persistence path and
# the opt-in flag is gone. The flag file must not come back.
if [ -f WatchApp/App/WatchFeatureFlags.swift ]; then
  echo "    WatchFeatureFlags.swift is gone after the Phase 6 cutover — SwiftData is unconditional"
  status=1; watch_ok=0
fi
if grep -rq 'swiftDataWatchArchitecture' WatchApp 2>/dev/null; then
  echo "    the swiftDataWatchArchitecture flag must not be referenced after the Phase 6 cutover"
  status=1; watch_ok=0
fi
# Phase 10 (§10, §12): the pre-cutover watch transfer pipeline is deleted. None of
# these files may come back — the shipped path is the Phase 6 SwiftData / download-root
# stack, and a resurrected legacy file would compile alongside it undetected.
for legacy in \
  Sources/WatchSync/WatchCatalog.swift \
  Sources/WatchSync/WatchLibraryFilter.swift \
  Sources/WatchSync/WatchTransferController.swift \
  Sources/WatchSync/WatchTransferQueue.swift \
  Sources/WatchProtocol/WatchSyncMessage.swift \
  Sources/WatchCore/Library/WatchLegacyUpgrade.swift; do
  if [ -f "$legacy" ]; then
    echo "    $legacy was deleted in Phase 10 and must not return"
    status=1; watch_ok=0
  fi
done
# 10d deleted the superseded GRDB→SwiftData catalog import (there is no legacy product to
# read from since the Phase 6 cutover; metadata is rebuilt from the phone by reconciliation).
# The one-time *audio* bridge (WatchAppAssembly.migrateLegacyAudioIfNeeded) is deliberately
# kept — it is the only thing that preserves downloaded tracks across the TestFlight upgrade.
if grep -rqE 'WatchCatalog|WatchSyncEnvelope|WatchTransferRecord|WatchManifestRecord|WatchLegacyUpgrade|WatchLegacyLibrarySnapshot|migrateLegacy\(' Sources Tests WatchApp 2>/dev/null; then
  echo "    a Phase-10-deleted legacy watch symbol is still referenced"
  grep -rnE 'WatchCatalog|WatchSyncEnvelope|WatchTransferRecord|WatchManifestRecord|WatchLegacyUpgrade|WatchLegacyLibrarySnapshot|migrateLegacy\(' Sources Tests WatchApp | sed 's/^/      /'
  status=1; watch_ok=0
fi
[ "$watch_ok" = "1" ] && echo "    OK"

# ── Watch protocol boundary (Phase 3) ──────────────────────────────────────
#
# The Phase 3 definition of done: "no dynamic dictionary parsing exists outside
# adapters". That is only enforceable if a grep can find the exceptions, so the
# allowed list is here rather than in a comment somewhere.
echo "==> Watch protocol boundary"
protocol_ok=1

# (a) `[String: Any]` is confined to the envelope's dictionary bridge and the two
# WCSession adapters. Comment lines are stripped first: WatchTransport.swift's
# doc comment *states this rule*, and a guard that fails on the file explaining
# the guard is the StoreKit mistake above, repeated.
DICT_ALLOWED="Sources/WatchProtocol/Envelope.swift
Sources/WatchProtocol/Connectivity/WatchSessionTransport.swift
WatchApp/Connectivity/WatchProtocolSessionAdapter.swift
Sources/App/Watch/PhoneWatchProtocolAdapter.swift"
while IFS= read -r file; do
  [ -n "$file" ] || continue
  printf '%s\n' "$DICT_ALLOWED" | grep -qxF "$file" && continue
  if sed 's|//.*||' "$file" | grep -q '\[String: Any\]'; then
    echo "    dynamic dictionary parsing outside an adapter: $file"
    status=1; protocol_ok=0
  fi
done <<< "$(find Sources/WatchProtocol Sources/WatchCore WatchApp/Connectivity Sources/App/Watch -name '*.swift' 2>/dev/null)"

# (b) A-06: a fault carries a code, never free text. A `String` *stored* property
# on WatchProtocolFault is one refactor away from a title or a path on the wire.
# Computed ones are fine and are how the copy is derived — `safeDisplayMessage`
# reads a fixed table keyed by the code — so only declarations that end the line
# (or carry a literal default) count.
if sed -n '/public struct WatchProtocolFault/,/^}/p' Sources/WatchProtocol/Errors.swift \
   | grep -qE '^[[:space:]]*public var [a-zA-Z]+: String\??([[:space:]]*=[^{]*)?[[:space:]]*$'; then
  echo "    WatchProtocolFault gained a free-text field (A-06 forbids it)"
  status=1; protocol_ok=0
fi

# (c) The adapters move bytes. A message kind named in one means protocol logic
# has started leaking below the transport seam.
for adapter in WatchApp/Connectivity/WatchProtocolSessionAdapter.swift Sources/App/Watch/PhoneWatchProtocolAdapter.swift; do
  [ -f "$adapter" ] || continue
  if sed 's|//.*||' "$adapter" | grep -q 'WatchMessageKind'; then
    echo "    transport adapter interprets message kinds: $adapter"
    status=1; protocol_ok=0
  fi
done

# (d) Both apps must speak the same version constant, not two copies of a number.
if ! grep -q 'public static let currentProtocolVersion' Sources/WatchProtocol/Envelope.swift; then
  echo "    WatchProtocolEnvelope has no single version constant"
  status=1; protocol_ok=0
fi
[ "$protocol_ok" = "1" ] && echo "    OK"

# ── CarPlay Search template gate ────────────────────────────────────────────
#
# CPSearchTemplate is allowed for the Audio app category only on iOS 27+
# (Apple CarPlay Developer Guide, June 2026, Templates table). Earlier iOS
# aborts inside pushTemplate (CPAssertAllowedClasses) — the feda4bf/e3ae1a5
# TestFlight crash, and an ObjC exception Swift can't catch. Exactly one
# construction site, behind CarPlaySearchAvailability, which gates on 27.0.
echo "==> CarPlay Search template gate"
search_file=Sources/App/CarPlay/CarPlaySearchController.swift
availability_file=Sources/App/CarPlay/CarPlaySearchAvailability.swift
stray=$(grep -rl --include='*.swift' 'CPSearchTemplate(' Sources | grep -v "^${search_file}\$" || true)
if [ -n "$stray" ]; then
  echo "    CPSearchTemplate constructed outside ${search_file}:"
  echo "$stray"
  status=1
elif [ -f "$search_file" ]; then
  gate=$(grep -n 'guard CarPlaySearchAvailability.templateSupported' "$search_file" | head -1 | cut -d: -f1)
  ctor=$(grep -n 'CPSearchTemplate(' "$search_file" | head -1 | cut -d: -f1)
  if [ -z "$gate" ] || [ -z "$ctor" ] || [ "$gate" -gt "$ctor" ]; then
    echo "    ${search_file}: the availability guard must precede CPSearchTemplate("
    status=1
  elif ! grep -q '#available(iOS 27.0, \*)' "$availability_file" 2>/dev/null; then
    echo "    ${availability_file} must gate on #available(iOS 27.0, *)"
    status=1
  else
    echo "    OK"
  fi
else
  echo "    OK (no search controller)"
fi

# ── CarPlay assistant cell gate ─────────────────────────────────────────────
#
# CPAssistantCellConfiguration(.playMedia) without an INPlayMediaIntent
# Intents extension stopped CarPlay from opening at all (3e34979). It may only
# appear alongside that extension, and only behind Siri authorization.
echo "==> CarPlay assistant cell gate"
cell_files=$(grep -rl --include='*.swift' 'CPAssistantCellConfiguration(' Sources || true)
if [ -z "$cell_files" ]; then
  echo "    OK (no assistant cell)"
elif ! grep -q 'INPlayMediaIntentHandling' SiriIntentsExtension/IntentHandler.swift 2>/dev/null \
     || ! grep -q 'INPlayMediaIntent' SiriIntentsExtension/Info.plist 2>/dev/null; then
  echo "    CPAssistantCellConfiguration used without the SiriIntentsExtension INPlayMediaIntent handler:"
  echo "$cell_files"
  status=1
else
  cell_ok=1
  for f in $cell_files; do
    if ! grep -q 'siriAuthorizationStatus() == .authorized' "$f"; then
      echo "    $f: assistant cell must be gated on INPreferences.siriAuthorizationStatus() == .authorized"
      status=1; cell_ok=0
    fi
  done
  [ "$cell_ok" = "1" ] && echo "    OK"
fi

# ── Localization catalog contract ─────────────────────────────────────────
echo "==> Localization catalogs"
if bash scripts/check-localization-catalogs.sh; then
  :
else
  status=1
fi

if [ "$status" != "0" ]; then
  echo
  echo "one or more guards failed — this is what CI would have told you, sooner"
fi
exit $status
