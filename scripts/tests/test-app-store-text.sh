#!/usr/bin/env bash
# Runs `app_store_listing.rb text` against a recording fake API: a text update
# must touch only description, promotional text and What's New, and only where
# they differ. Screenshots, keywords, URLs and the build stay as they are.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
workflow="$root/.github/workflows/app-store-listing.yml"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "App Store text: $*" >&2; exit 1; }

# text STATE args... -> prints the recorded writes and the output
text() {
  local state="$1"; shift
  STATE="$state" ruby - "$root/scripts/app_store_listing.rb" "$@" <<'RUBY'
source = File.read(ARGV.shift)
class FakeApi
  def get(path, _params = {})
    case path
    when "/apps"
      { "data" => [{ "id" => "app", "attributes" => { "bundleId" => "guru.parso.tonearm" } }] }
    when "/apps/app/appStoreVersions"
      { "data" => [{ "id" => "v12", "attributes" => {
        "versionString" => "1.2", "appStoreState" => ENV["STATE"], "createdDate" => "2026-12-21" } }] }
    when "/appStoreVersions/v12/appStoreVersionLocalizations"
      { "data" => %w[en-US de-DE].map { |locale|
        { "id" => "loc-#{locale}", "attributes" => {
          "locale" => locale, "description" => "Same", "promotionalText" => "Same",
          "whatsNew" => "Old", "keywords" => "live,keywords" } }
      } }
    else raise "unexpected GET #{path}"
    end
  end
  def patch(path, body)
    puts("WRITE PATCH #{path} #{JSON.generate(body[:data][:attributes])}")
  end
  def post(path, _body)
    puts("WRITE POST #{path}")
  end
  def delete(path)
    puts("WRITE DELETE #{path}")
  end
end
eval(source.sub("api = Api.new", "api = FakeApi.new"), TOPLEVEL_BINDING, "app_store_listing.rb")
RUBY
}

listing() { # locale whatsNew
  printf '{"locale":"%s","name":"X","description":"Same","keywords":"repo,keywords","promotionalText":"Same","whatsNew":"%s","supportUrl":"https://example.com"}' \
    "$1" "$2" > "$tmp/$1.json"
}
listing en-US New
listing de-DE Neu

out="$(text PREPARE_FOR_SUBMISSION text --metadata "$tmp" --version 1.2 --confirm UPDATE)" \
  || fail "a valid update should succeed"
expected='WRITE PATCH /appStoreVersionLocalizations/loc-de-DE {"whatsNew":"Neu"}
WRITE PATCH /appStoreVersionLocalizations/loc-en-US {"whatsNew":"New"}'
[ "$(grep '^WRITE' <<<"$out")" = "$expected" ] || fail "must write only the changed text: $out"

out="$(text PREPARE_FOR_SUBMISSION text --metadata "$tmp" --version 1.2)" \
  || fail "a preview should succeed"
if grep -q '^WRITE' <<<"$out"; then fail "a preview without UPDATE must not write: $out"; fi
grep -Fq 'Old' <<<"$out" || fail "a preview must show the live text it would replace: $out"

refuses() {
  local why="$1"; shift
  if out="$(text "$@" 2>&1)"; then fail "should refuse $why"; fi
  if grep -q '^WRITE' <<<"$out"; then fail "wrote something while refusing $why: $out"; fi
}
refuses "a version that is not editable" WAITING_FOR_REVIEW text --metadata "$tmp" --version 1.2 --confirm UPDATE
refuses "a missing version" PREPARE_FOR_SUBMISSION text --metadata "$tmp" --confirm UPDATE
listing ja New
refuses "a locale the version does not have" PREPARE_FOR_SUBMISSION text --metadata "$tmp" --version 1.2 --confirm UPDATE
rm "$tmp/ja.json"
listing en-US "$(printf 'x%.0s' $(seq 1 4001))"
refuses "text over the limit" PREPARE_FOR_SUBMISSION text --metadata "$tmp" --version 1.2 --confirm UPDATE

grep -Eq '^ +- text$' "$workflow" || fail "the workflow must offer the text command"
grep -Fq "inputs.command == 'text'" "$workflow" || fail "the workflow must run the text command"

# The release notes and listing must call the Find tab what the app calls it.
ruby -rjson - "$root" <<'RUBY' || fail "a translated listing uses the wrong name for the Find tab"
root = ARGV[0]
bad = Dir["#{root}/marketing/*.json"].reject { |f| f.end_with?("en-US.json") }.select do |file|
  data = JSON.parse(File.read(file))
  data.values_at("description", "promotionalText", "whatsNew").any? { |t| t.match?(/(?<![A-Za-z])Find(en)?(?![A-Za-z])/) }
end
bad.each { |file| warn "#{File.basename(file)} still says Find/Finden" }
exit(bad.empty? ? 0 : 1)
RUBY

echo "App Store text: OK"
