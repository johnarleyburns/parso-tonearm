#!/usr/bin/env bash
# Static contract test for the light/dark pair screenshot modes.
#
# The real capture needs macOS simulators, so the Linux validation runner can
# only assert the wiring: every pair mode dispatches its two appearances, and
# the workflow's `all` mode fans out those pairs instead of separate jobs.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
script="$root/scripts/generate-app-store-screenshots.sh"
workflow="$root/.github/workflows/app-store-screenshots.yml"
listing="$root/scripts/app_store_listing.rb"

fail() {
  echo "App Store screenshot pair modes: $*" >&2
  exit 1
}

bash -n "$script"

grep -Fq 'iphone-pair) pair_modes=(iphone-light iphone-dark)' "$script" \
  || fail "iphone-pair must capture light then dark"
grep -Fq 'ipad-pair) pair_modes=(ipad-light ipad-dark)' "$script" \
  || fail "ipad-pair must capture light then dark"
grep -Fq 'watch-pair) pair_modes=(watch-light watch-dark)' "$script" \
  || fail "watch-pair must capture light then dark"
grep -Fq 'carplay-pair) pair_modes=(carplay-light carplay-dark)' "$script" \
  || fail "carplay-pair must capture light then dark"
grep -Fq 'all-pairs) pair_modes=(iphone-pair ipad-pair watch-pair carplay-pair)' "$script" \
  || fail "all-pairs must run every device pair"

grep -Fq 'find-apple-music' "$script" \
  || fail "the iPhone/iPad capture must include the Apple Music Find demo"
grep -Fq 'PlatterheadScreenshotAppleMusic 1' "$script" \
  || fail "the Apple Music capture must use the DEBUG screenshot mode"
grep -Fq 'iphone-light-find-apple-music.png' "$listing" \
  || fail "the App Store iPhone set must include the Apple Music Find capture"
if grep -Fq 'iphone-light-settings.png' "$listing"; then
  fail "the App Store iPhone set must stay within 5 light + 5 dark screenshots"
fi

# The listing shows dark first; an upload must not flip that order.
for family in iphone ipad watch; do
  first="$(grep -oE "${family}-(light|dark)-[a-z-]+\.png" "$listing" | head -1)"
  [[ "$first" == "$family-dark-"* ]] || fail "$family uploads must start with the dark captures (got $first)"
done

grep -Fq 'all) echo '\''modes=["iphone-pair","ipad-pair","watch-pair","carplay-pair"]'\''' "$workflow" \
  || fail "workflow all must fan out light/dark pair jobs"
grep -Fq 'iphone-pair|ipad-pair|watch-pair|carplay-pair|' "$workflow" \
  || fail "workflow must offer the pair modes"

# The pair modes must stay documented in --help.
"$script" --help | grep -Fq 'iphone-pair' \
  || fail "--help must document the pair modes"

echo "App Store screenshot pair modes: passed"
