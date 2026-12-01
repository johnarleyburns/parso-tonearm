#!/usr/bin/env bash
#
# Generate reproducible iPhone/iPad App Store screenshots from a Debug build.
#
# The app accepts DEBUG-only launch arguments used here:
#   -PlatterheadScreenshotSeed 1
#   -PlatterheadScreenshotInitialTab listen|myMusic|find
#   -PlatterheadScreenshotSearch "a"
#   -PlatterheadScreenshotNowPlaying 1
#   -PlatterheadScreenshotSettings 1
#   -PlatterheadScreenshotCreativeCommons 1
#   -PlatterheadScreenshotSupportPurchase 1
#   -PlatterheadScreenshotSupporter 1
#   -PlatterheadScreenshotResetSupporter 1
#
# Each invocation runs ONE simulator only. Run iPhone and iPad as separate CI
# jobs; running multiple simulators on one standard runner can crash the
# simulator service.
#
# Screenshots are written outside this repository by default, in the sister
# directory `../tonearm-screenshots`; pass --output to override.
#
# Usage:
#   scripts/generate-app-store-screenshots.sh --mode iphone|ipad [--output DIR]
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

mode="iphone"
output_dir="$(cd "$ROOT/.." && pwd)/tonearm-screenshots"
search_query="a"
derived_data="${TONEARM_SCREENSHOT_DERIVED_DATA:-$ROOT/.build/app-store-screenshot-build}"

usage() {
  sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode) mode="$2"; shift 2 ;;
    --output) output_dir="$2"; shift 2 ;;
    --search) search_query="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$mode" in
  iphone) preferred=$'iPhone 18 Pro Max\niPhone 17 Pro Max\niPhone 16 Pro Max\niPhone 17'; fallback="iPhone" ;;
  ipad) preferred=$'iPad Pro 13-inch (M5)\niPad Pro 13-inch (M4)\niPad Pro 13-inch'; fallback="iPad Pro 13-inch" ;;
  *) echo "--mode must be iphone or ipad" >&2; exit 2 ;;
esac

mkdir -p "$output_dir"
# Only clear this mode's previous captures; iPhone and iPad share the sister
# output directory by default.
find "$output_dir" -maxdepth 1 -name "$mode-*.png" -delete

destinations="$(mktemp)"
xcodebuild -project Tonearm.xcodeproj -scheme Tonearm -showdestinations \
  > "$destinations" 2> "$destinations.err" || {
    cat "$destinations.err" >&2
    exit 1
  }

pick_destination() {
  local needle="$1" matches id
  matches="$(grep "platform:iOS Simulator" "$destinations" \
    | grep "name:$needle" \
    | grep 'arch:arm64' || true)"
  if [ -z "$matches" ]; then
    matches="$(grep "platform:iOS Simulator" "$destinations" | grep "name:$needle" || true)"
  fi
  id="$(printf '%s\n' "$matches" \
    | sort -t: -k5,5V \
    | tail -1 \
    | sed -E 's/.*id:([0-9A-F-]+).*/\1/' || true)"
  printf '%s' "$id"
}

udid=""
while IFS= read -r name; do
  [ -z "$name" ] && continue
  udid="$(pick_destination "$name")"
  [ -n "$udid" ] && break
done <<< "$preferred"
if [ -z "$udid" ]; then
  udid="$(pick_destination "$fallback")"
fi
if [ -z "$udid" ]; then
  echo "No matching iPhone/iPad simulator. Available destinations:" >&2
  cat "$destinations" >&2
  exit 1
fi
echo "Using simulator $udid"

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
xcrun simctl ui "$udid" appearance light 2>/dev/null || true
xcrun simctl status_bar "$udid" override \
  --time "9:41" \
  --batteryState charged \
  --batteryLevel 100 \
  --wifiBars 3 \
  --cellularBars 4 2>/dev/null || true

echo "Building Platterhead for $mode"
xcodebuild build \
  -project Tonearm.xcodeproj \
  -scheme Tonearm \
  -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath "$derived_data" \
  CODE_SIGNING_ALLOWED=NO

app="$derived_data/Build/Products/Debug-iphonesimulator/Tonearm.app"
test -d "$app"
xcrun simctl uninstall "$udid" guru.parso.tonearm >/dev/null 2>&1 || true
xcrun simctl install "$udid" "$app"

launch() {
  local delay="$1"; shift
  xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" guru.parso.tonearm "$@" -PlatterheadScreenshotSkipQueueRestore 1 >/dev/null
  sleep "$delay"
}

capture() {
  local name="$1"
  xcrun simctl io "$udid" screenshot "$output_dir/$mode-$name.png" >/dev/null
  echo "Captured $output_dir/$mode-$name.png"
}

echo "Seeding deterministic library and listening history"
launch 3 -resetLibrary -PlatterheadScreenshotSeed 1 -PlatterheadScreenshotInitialTab listen
container="$(xcrun simctl get_app_container "$udid" guru.parso.tonearm data)"
marker="$container/Documents/PlatterheadScreenshotsSeeded"
for _ in $(seq 1 180); do
  [ -f "$marker" ] && break
  sleep 1
done
if [ ! -f "$marker" ]; then
  echo "Screenshot seed did not finish" >&2
  exit 1
fi
sleep 3

launch 12 -PlatterheadScreenshotSeed 1 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotSupporter 1
capture "listen"

launch 12 -PlatterheadScreenshotInitialTab myMusic -PlatterheadScreenshotSupporter 1
capture "my-music"

launch 12 -PlatterheadScreenshotInitialTab find -PlatterheadScreenshotSearch "$search_query" -PlatterheadScreenshotSupporter 1
capture "find"

launch 10 -PlatterheadScreenshotInitialTab find -PlatterheadScreenshotCreativeCommons 1 -PlatterheadScreenshotSupporter 1
capture "find-creative-commons"

launch 7 -PlatterheadScreenshotSeed 1 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotNowPlaying 1 -PlatterheadScreenshotSupporter 1
capture "now-playing"

launch 10 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotSettings 1 -PlatterheadScreenshotResetSupporter 1
capture "settings"

if [ "$mode" = "iphone" ]; then
  # StoreKit test configuration is wired into the Debug scheme, so this opens
  # the real purchase sheet for the one optional contribution.
  launch 10 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotSettings 1 -PlatterheadScreenshotSupportPurchase 1 -PlatterheadScreenshotResetSupporter 1
  capture "support-purchase"
fi

xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true

cat > "$output_dir/$mode-manifest.txt" <<EOF
mode=$mode
search=$search_query
generatedAt=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF

echo
sips -g pixelWidth -g pixelHeight "$output_dir"/*.png
echo "Screenshots written to $output_dir"
