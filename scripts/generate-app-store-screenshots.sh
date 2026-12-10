#!/usr/bin/env bash
#
# Generate reproducible App Store screenshots from a Debug build.
#
# The app accepts DEBUG-only launch arguments used here:
#   -PlatterheadScreenshotSeed 1
#   -PlatterheadScreenshotInitialTab listen|myMusic|find
#   -PlatterheadScreenshotSearch "a"
#   -PlatterheadScreenshotNowPlaying 1
#   -PlatterheadScreenshotSettings 1
#   -PlatterheadScreenshotCreativeCommons 1
#   -PlatterheadScreenshotAppleMusic 1
#   -PlatterheadScreenshotSupportPurchase 1
#   -PlatterheadScreenshotSupporter 1
#   -PlatterheadScreenshotResetSupporter 1
#   -PlatterheadScreenshotMyMusicSongs 1
#   -PlatterheadScreenshotStartPlayback 1
#   -PlatterheadCarPlayScreenshot 1
#
# Each invocation runs ONE simulator only. iPhone, iPad, Watch and CarPlay must
# run on separate macOS runners; loading multiple simulator families on one
# standard runner can crash the simulator service.
#
# Screenshots are written outside this repository by default, in the sister
# directory `../tonearm-screenshots`; pass --output to override.
#
# Usage:
#   scripts/generate-app-store-screenshots.sh \
#       --mode iphone-light|iphone-dark|ipad-light|ipad-dark|watch-light|watch-dark|carplay-light|carplay-dark|iphone-pair|ipad-pair|watch-pair|carplay-pair|all-pairs \
#       [--output DIR] [--search QUERY] [--language en|de|es|fr|ja|pt-BR|zh-Hans]
#
# A non-English `--language` captures that UI into a matching subdirectory
# (for example `fr/`) and sets the simulator's language/locale. The default is
# English.
#
# A *-pair mode captures both appearances in one job: the same runner, derived
# data, and simulator process are reused, matching parso-voxglass. `all-pairs`
# runs every pair in one process. The CI workflow maps `all` to four pair jobs,
# one simulator family per runner.
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

mode="iphone-light"
output_dir="$(cd "$ROOT/.." && pwd)/tonearm-screenshots"
search_query="a"
language="en"
derived_data="${TONEARM_SCREENSHOT_DERIVED_DATA:-$ROOT/.build/app-store-screenshot-build}"
LAUNCH_LANGUAGE_ARGS=()

usage() {
  sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode) mode="$2"; shift 2 ;;
    --output) output_dir="$2"; shift 2 ;;
    --search) search_query="$2"; shift 2 ;;
    --language) language="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

# Pair modes run the base captures back to back in this process tree. Each
# child reuses the same output directory and derived data, so light and dark
# stay together in one CI job without paying for a second build from scratch.
run_screenshot_mode() {
  local next_mode="$1"
  "$0" --mode "$next_mode" --output "$output_dir" --search "$search_query" --language "$language"
}

pair_modes=()
case "$mode" in
  all-pairs) pair_modes=(iphone-pair ipad-pair watch-pair carplay-pair) ;;
  iphone-pair) pair_modes=(iphone-light iphone-dark) ;;
  ipad-pair) pair_modes=(ipad-light ipad-dark) ;;
  watch-pair) pair_modes=(watch-light watch-dark) ;;
  carplay-pair) pair_modes=(carplay-light carplay-dark) ;;
esac
if [ "${#pair_modes[@]}" -gt 0 ]; then
  for pair_mode in "${pair_modes[@]}"; do
    run_screenshot_mode "$pair_mode"
  done
  exit 0
fi

case "$mode" in
  iphone-light) base_mode="iphone"; appearance="light"; prefix="iphone-light" ;;
  iphone-dark) base_mode="iphone"; appearance="dark"; prefix="iphone-dark" ;;
  ipad-light) base_mode="ipad"; appearance="light"; prefix="ipad-light" ;;
  ipad-dark) base_mode="ipad"; appearance="dark"; prefix="ipad-dark" ;;
  watch-light) base_mode="watch"; appearance="light"; prefix="watch-light" ;;
  watch-dark) base_mode="watch"; appearance="dark"; prefix="watch-dark" ;;
  carplay-light) base_mode="carplay"; appearance="light"; prefix="carplay-light" ;;
  carplay-dark) base_mode="carplay"; appearance="dark"; prefix="carplay-dark" ;;
  *) echo "--mode must be iphone-light, iphone-dark, ipad-light, ipad-dark, watch-light, watch-dark, carplay-light, carplay-dark, iphone-pair, ipad-pair, watch-pair, carplay-pair or all-pairs" >&2; exit 2 ;;
esac

case "$language" in
  en) apple_locale="en_US" ;;
  de) apple_locale="de_DE" ;;
  es) apple_locale="es_ES" ;;
  fr) apple_locale="fr_FR" ;;
  ja) apple_locale="ja_JP" ;;
  pt-BR) apple_locale="pt_BR" ;;
  zh-Hans) apple_locale="zh_CN" ;;
  *) echo "--language must be en, de, es, fr, ja, pt-BR or zh-Hans" >&2; exit 2 ;;
esac
LAUNCH_LANGUAGE_ARGS=(-PlatterheadScreenshotLanguage "$language")
if [ "$language" != "en" ]; then
  LAUNCH_LANGUAGE_ARGS+=(
    -AppleLanguages "($language)"
    -AppleLocale "$apple_locale"
  )
fi
capture_prefix="$prefix"
if [ "$language" != "en" ]; then
  capture_prefix="$language/$prefix"
fi

mkdir -p "$output_dir/$(dirname "$capture_prefix")"
find "$output_dir/$(dirname "$capture_prefix")" -maxdepth 1 -name "$prefix-*.png" -delete

set_status_bar() {
  xcrun simctl status_bar "$1" override \
    --time "9:41" \
    --batteryState charged \
    --batteryLevel 100 \
    --wifiBars 3 \
    --cellularBars 4 2>/dev/null || true
}

boot() {
  xcrun simctl boot "$1" 2>/dev/null || true
  xcrun simctl bootstatus "$1" -b >/dev/null 2>&1 || true
}

set_simulator_language() {
  local udid="$1"
  if [ "$language" = "en" ]; then return; fi
  xcrun simctl spawn "$udid" defaults write .GlobalPreferences AppleLanguages \
    -array "$language" >/dev/null 2>&1 || true
  xcrun simctl spawn "$udid" defaults write .GlobalPreferences AppleLocale \
    "$apple_locale" >/dev/null 2>&1 || true
  # Do not restart SpringBoard: some simulator runtimes shut down instead of
  # respringing. The launch arguments also force the app process's language.
  sleep 2
}

install_app() {
  local udid="$1" app="$2" bundle="$3"
  test -d "$app"
  xcrun simctl uninstall "$udid" "$bundle" >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$app"
}

seed_ios() {
  local udid="$1"
  xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" guru.parso.tonearm \
    ${LAUNCH_LANGUAGE_ARGS[@]+"${LAUNCH_LANGUAGE_ARGS[@]}"} \
    -resetLibrary -PlatterheadScreenshotSeed 1 -PlatterheadScreenshotInitialTab listen \
    -PlatterheadScreenshotSkipQueueRestore 1 >/dev/null
  local container marker
  container="$(xcrun simctl get_app_container "$udid" guru.parso.tonearm data)"
  marker="$container/Documents/PlatterheadScreenshotsSeeded"
  for _ in $(seq 1 240); do
    [ -f "$marker" ] && return 0
    sleep 1
  done
  echo "Screenshot seed did not finish on $udid" >&2
  exit 1
}

capture_ios() {
  local udid="$1" prefix="$2" name="$3" delay="$4"; shift 4
  xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" guru.parso.tonearm \
    ${LAUNCH_LANGUAGE_ARGS[@]+"${LAUNCH_LANGUAGE_ARGS[@]}"} \
    "$@" -PlatterheadScreenshotSkipQueueRestore 1 >/dev/null
  sleep "$delay"
  xcrun simctl io "$udid" screenshot "$output_dir/$prefix-$name.png" >/dev/null
  echo "Captured $output_dir/$prefix-$name.png"
}

# Wait for the app to write the debug-only readiness marker after a real
# remote track is actually playing. A fixed delay can capture a spinner or an
# old bundled-ambient row, which is no longer acceptable for App Store Now
# Playing.
capture_ios_when_ready() {
  local udid="$1" prefix="$2" name="$3" marker="$4" timeout="$5"; shift 5
  local container marker_path waited=0
  container="$(xcrun simctl get_app_container "$udid" guru.parso.tonearm data)"
  marker_path="$container/Documents/$marker"
  rm -f "$marker_path"
  mkdir -p "$(dirname "$output_dir/$prefix-$name.png")"
  xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" guru.parso.tonearm \
    ${LAUNCH_LANGUAGE_ARGS[@]+"${LAUNCH_LANGUAGE_ARGS[@]}"} \
    "$@" -PlatterheadScreenshotSkipQueueRestore 1 >/dev/null
  while [ ! -f "$marker_path" ]; do
    if [ "$waited" -ge "$timeout" ]; then
      echo "Timed out after ${timeout}s waiting for $name marker: $marker_path" >&2
      exit 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
  sleep 2
  xcrun simctl io "$udid" screenshot "$output_dir/$prefix-$name.png" >/dev/null
  echo "Captured $output_dir/$prefix-$name.png"
}

# Copy the bundled language fixtures into the built app. They are not app
# target resources; the DEBUG seeder reads them by name. See
# Tests/Fixtures/SCREENSHOT-MUSIC.md for the licenses and sources.
prepare_ios_music() {
  local app="$1"
  local fixture
  for fixture in "$ROOT"/Tests/Fixtures/screenshot-music-"$language"-*.m4a; do
    if [ -f "$fixture" ]; then cp "$fixture" "$app/"; fi
  done
  for fixture in "$ROOT"/Tests/Fixtures/screenshot-art-"$language"-*.jpg; do
    if [ -f "$fixture" ]; then cp "$fixture" "$app/"; fi
  done
  # Non-English runs fall back to the English St. Louis Blues fixture when
  # Jamendo has no language-matched track. Stage its real 1914 cover for every
  # language so that fallback never captures the keyword-art placeholder.
  if [ -f "$ROOT/Tests/Fixtures/screenshot-art-en-st-louis-blues.jpg" ]; then
    cp "$ROOT/Tests/Fixtures/screenshot-art-en-st-louis-blues.jpg" "$app/"
  fi
}

# The watch has no network. For a German watch screenshot, use the bundled
# public-domain recording; for other languages, fetch one Jamendo track in that
# language, transcode it to AAC, and inject it into the built watch app with
# metadata arguments read by WatchFixtureSeeder.
prepare_watch_music() {
  local app="$1"
  local fallback="$ROOT/Tests/Fixtures/real-music-watch-fixture.m4a"
  local destination="$app/screenshot-music.m4a"
  WATCH_TRACK_TITLE="St. Louis Blues"
  WATCH_TRACK_ARTIST="Handy's Memphis Blues Band"
  WATCH_TRACK_ALBUM="Public Domain Jazz"
  local german="$ROOT/Tests/Fixtures/screenshot-music-de-still-wie-die-nacht.m4a"
  if [ "$language" = "de" ] && [ -f "$german" ]; then
    cp "$german" "$destination"
    WATCH_TRACK_TITLE="Still wie die Nacht"
    WATCH_TRACK_ARTIST="Ernestine Schumann-Heink"
    WATCH_TRACK_ALBUM="Victor 78 rpm · 1921"
    return 0
  fi
  cp "$fallback" "$destination"
  if [ "$language" = "en" ]; then return 0; fi
  if ! command -v afconvert >/dev/null 2>&1; then
    echo "::warning::afconvert is unavailable; using the English watch fixture."
    return 0
  fi
  local code="$language"
  if [ "$code" = "pt-BR" ]; then code="pt"; fi
  local client_id
  # `sed` fails when Config/Secrets.xcconfig is absent; never let an optional
  # helper abort the whole capture under `set -e`.
  client_id="$(sed -n 's/^TONEARM_JAMENDO_CLIENT_ID *= *//p' "$ROOT/Config/Secrets.xcconfig" 2>/dev/null | tail -1)" || true
  if [ -z "$client_id" ]; then
    echo "::warning::No Jamendo client ID; using the English watch fixture."
    return 0
  fi
  local json line audio title artist album attempt
  for attempt in 1 2 3; do
    json="$(curl -fsSL --max-time 45 "https://api.jamendo.com/v3.0/tracks/?client_id=${client_id}&format=json&lang=${code}&limit=20&audioformat=mp32&audiodlformat=mp32" 2>/dev/null)" || {
      sleep 2
      continue
    }
    line="$(printf '%s' "$json" | python3 -c 'import sys,json; d=json.load(sys.stdin); t=next((x for x in d.get("results",[]) if x.get("audio")), None); print("\t".join([t.get("audio",""),t.get("name",""),t.get("artist_name",""),t.get("album_name","")])) if t else sys.exit(1)' 2>/dev/null)" || {
      sleep 2
      continue
    }
    audio=""; title=""; artist=""; album=""
    IFS=$'\t' read -r audio title artist album <<< "$line" || true
    [ -n "${audio:-}" ] && break
    sleep 2
  done
  if [ -z "${audio:-}" ]; then
    echo "::warning::No Jamendo track for language '$code'; using the English watch fixture."
    return 0
  fi
  local tmp
  tmp="$(mktemp -d)"
  for attempt in 1 2 3; do
    if curl -fsSL --max-time 90 "$audio" -o "$tmp/input.mp3" 2>/dev/null &&
       afconvert -f m4af -d aac -b 128000 "$tmp/input.mp3" "$tmp/output.m4a" >/dev/null 2>&1; then
      cp "$tmp/output.m4a" "$destination"
      WATCH_TRACK_TITLE="$title"
      WATCH_TRACK_ARTIST="$artist"
      WATCH_TRACK_ALBUM="$album"
      rm -rf "$tmp"
      return 0
    fi
    sleep 2
  done
  rm -rf "$tmp"
  echo "::warning::Could not prepare language-matched watch music; using the English watch fixture."
  return 0
}

if [ "$base_mode" = "watch" ]; then
  # Select from what xcodebuild itself can target. `simctl list` can show
  # watch devices from a runtime this Xcode has no destination for (the real
  # watch-light failure), which then fails the build with "Unable to find a
  # device matching the provided destination specifier".
  watch_destinations="$(mktemp)"
  xcodebuild -project Tonearm.xcodeproj -scheme TonearmWatch -showdestinations \
    > "$watch_destinations" 2> "$watch_destinations.err" || {
      cat "$watch_destinations.err" >&2
      exit 1
    }
  pick_watch_destination() {
    local needle="$1" matches id
    matches="$(grep "platform:watchOS Simulator" "$watch_destinations" \
      | grep "name:$needle" \
      | grep 'arch:arm64' || true)"
    if [ -z "$matches" ]; then
      matches="$(grep "platform:watchOS Simulator" "$watch_destinations" \
        | grep "name:$needle" || true)"
    fi
    id="$(printf '%s\n' "$matches" \
      | sort -t: -k5,5V \
      | tail -1 \
      | sed -E 's/.*id:([0-9A-F-]+).*/\1/' || true)"
    printf '%s' "$id"
  }
  watch_udid=""
  while IFS= read -r name; do
    [ -z "$name" ] && continue
    watch_udid="$(pick_watch_destination "$name")"
    [ -n "$watch_udid" ] && break
  done <<< $'Apple Watch Series 12 (46mm)\nApple Watch Series 11 (46mm)\nApple Watch Series 10 (46mm)'
  if [ -z "$watch_udid" ]; then
    watch_udid="$(pick_watch_destination "Apple Watch")"
  fi
  if [ -z "$watch_udid" ]; then
    echo "No Apple Watch simulator available. Available destinations:" >&2
    cat "$watch_destinations" >&2
    exit 1
  fi
  echo "Using watch simulator $watch_udid ($appearance appearance)"
  boot "$watch_udid"
  set_simulator_language "$watch_udid"
  xcrun simctl ui "$watch_udid" appearance "$appearance" 2>/dev/null || true
  echo "Building Platterhead watch app"
  xcodebuild build \
    -project Tonearm.xcodeproj \
    -scheme TonearmWatch \
    -destination "platform=watchOS Simulator,id=$watch_udid" \
    -derivedDataPath "$derived_data" \
    CODE_SIGNING_ALLOWED=NO
  watch_app="$(find "$derived_data/Build/Products" -type d -name 'TonearmWatch.app' -path '*watchsimulator*' | head -1)"
  test -n "$watch_app"
  # Language-matched real music for the watch screenshots; English falls back
  # to the checked-in public-domain St. Louis Blues fixture.
  prepare_watch_music "$watch_app" || true
  install_app "$watch_udid" "$watch_app" guru.parso.tonearm.watchkitapp
  watch_track_args=(
    SCREENSHOT_TRACK_TITLE "$WATCH_TRACK_TITLE"
    SCREENSHOT_TRACK_ARTIST "$WATCH_TRACK_ARTIST"
    SCREENSHOT_TRACK_ALBUM "$WATCH_TRACK_ALBUM"
  )

  xcrun simctl terminate "$watch_udid" guru.parso.tonearm.watchkitapp >/dev/null 2>&1 || true
  xcrun simctl launch "$watch_udid" guru.parso.tonearm.watchkitapp \
    ${LAUNCH_LANGUAGE_ARGS[@]+"${LAUNCH_LANGUAGE_ARGS[@]}"} \
    "${watch_track_args[@]}" SEED_WATCH_FIXTURES >/dev/null
  sleep 8
  xcrun simctl io "$watch_udid" screenshot "$output_dir/$capture_prefix-home.png" >/dev/null
  echo "Captured $output_dir/$capture_prefix-home.png"

  xcrun simctl terminate "$watch_udid" guru.parso.tonearm.watchkitapp >/dev/null 2>&1 || true
  xcrun simctl launch "$watch_udid" guru.parso.tonearm.watchkitapp \
    ${LAUNCH_LANGUAGE_ARGS[@]+"${LAUNCH_LANGUAGE_ARGS[@]}"} \
    "${watch_track_args[@]}" SEED_WATCH_FIXTURES WATCH_SCREENSHOT_NOW_PLAYING >/dev/null
  sleep 8
  xcrun simctl io "$watch_udid" screenshot "$output_dir/$capture_prefix-player.png" >/dev/null
  echo "Captured $output_dir/$capture_prefix-player.png"
  xcrun simctl terminate "$watch_udid" guru.parso.tonearm.watchkitapp >/dev/null 2>&1 || true
  exit 0
fi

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

if [ "$base_mode" = "iphone" ]; then
  preferred=$'iPhone 18 Pro Max\niPhone 17 Pro Max\niPhone 16 Pro Max\niPhone 17'
  fallback="iPhone"
else
  preferred=$'iPad Pro 13-inch (M5)\niPad Pro 13-inch (M4)\niPad Pro 13-inch'
  fallback="iPad Pro 13-inch"
fi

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
echo "Using simulator $udid ($appearance appearance)"

boot "$udid"
set_simulator_language "$udid"
xcrun simctl ui "$udid" appearance "$appearance" 2>/dev/null || true
set_status_bar "$udid"

echo "Building Platterhead for $mode"
xcodebuild build \
  -project Tonearm.xcodeproj \
  -scheme Tonearm \
  -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath "$derived_data" \
  CODE_SIGNING_ALLOWED=NO
app="$derived_data/Build/Products/Debug-iphonesimulator/Tonearm.app"
# The DEBUG screenshot seeder reads these real public-domain recordings from
# the app bundle. They are copied in only for the screenshot build; they are
# not app target resources.
real_fixture="$ROOT/Tests/Fixtures/real-music-watch-fixture.m4a"
test -f "$real_fixture"
cp "$real_fixture" "$app/"
prepare_ios_music "$app"
install_app "$udid" "$app" guru.parso.tonearm

echo "Seeding deterministic library and listening history"
seed_ios "$udid"
sleep 3

launch() {
  capture_ios "$udid" "$capture_prefix" "$1" "${2:-8}" "${@:3}"
}

if [ "$base_mode" = "carplay" ]; then
  xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" guru.parso.tonearm \
    ${LAUNCH_LANGUAGE_ARGS[@]+"${LAUNCH_LANGUAGE_ARGS[@]}"} \
    -PlatterheadCarPlayScreenshot 1 -PlatterheadScreenshotSkipQueueRestore 1 >/dev/null
  sleep 6
  xcrun simctl io "$udid" screenshot "$output_dir/$capture_prefix-carplay-full.png" >/dev/null
  sips -c 1080 1920 "$output_dir/$capture_prefix-carplay-full.png" \
    --out "$output_dir/$capture_prefix.png" >/dev/null
  rm -f "$output_dir/$capture_prefix-carplay-full.png"
  echo "Captured $output_dir/$capture_prefix.png (1920x1080)"
else
  launch "listen" 12 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotStartPlayback 1 -PlatterheadScreenshotSupporter 1
  launch "my-music" 12 -PlatterheadScreenshotInitialTab myMusic -PlatterheadScreenshotSupporter 1 -PlatterheadScreenshotMyMusicSongs 1
  launch "find" 12 -PlatterheadScreenshotInitialTab find -PlatterheadScreenshotSearch "$search_query" -PlatterheadScreenshotSupporter 1
  launch "find-creative-commons" 10 -PlatterheadScreenshotInitialTab find -PlatterheadScreenshotCreativeCommons 1 -PlatterheadScreenshotSupporter 1
  # Apple Music is a deterministic DEBUG demo because MusicKit does not run in
  # the simulator. It still captures the real Find chrome and localized copy.
  # The first light capture after seeding can land while the app is still
  # finishing its launch work. Give the deterministic Apple Music demo enough
  # time to render; a blank App Store slide is worse than a longer run.
  launch "find-apple-music" 20 -PlatterheadScreenshotInitialTab find -PlatterheadScreenshotAppleMusic 1 -PlatterheadScreenshotSupporter 1
  # Wait for a real remote track to confirm playback; never capture one of the
  # bundled ambient loops for App Store Now Playing.
  capture_ios_when_ready "$udid" "$capture_prefix" "now-playing" \
    PlatterheadScreenshotNowPlayingReady 90 \
    -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotStartPlayback 1 \
    -PlatterheadScreenshotNowPlaying 1 -PlatterheadScreenshotSupporter 1
  launch "settings" 10 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotSettings 1 -PlatterheadScreenshotResetSupporter 1
  # Like parso-voxglass, both device families show the app-owned confirmation.
  launch "support-purchase" 10 -PlatterheadScreenshotInitialTab listen -PlatterheadScreenshotSettings 1 -PlatterheadScreenshotSupportPurchase 1 -PlatterheadScreenshotResetSupporter 1
fi

xcrun simctl terminate "$udid" guru.parso.tonearm >/dev/null 2>&1 || true

cat > "$output_dir/$capture_prefix-manifest.txt" <<EOF
mode=$mode
appearance=$appearance
language=$language
search=$search_query
generatedAt=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF

echo
sips -g pixelWidth -g pixelHeight "$output_dir"/$capture_prefix-*.png
echo "Screenshots written to $output_dir"
