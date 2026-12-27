#!/usr/bin/env bash
# Runs `app_store_listing.rb attach` against a recording fake API: attaching a
# build must change the version's build relationship and nothing else.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
workflow="$root/.github/workflows/app-store-listing.yml"

fail() { echo "App Store attach: $*" >&2; exit 1; }

# attach STATE PROCESSING args... -> prints the recorded writes, then the output
attach() {
  local state="$1" processing="$2"; shift 2
  STATE="$state" PROCESSING="$processing" ruby - "$root/scripts/app_store_listing.rb" "$@" <<'RUBY'
source = File.read(ARGV.shift)
class FakeApi
  def get(path, _params = {})
    case path
    when "/apps"
      { "data" => [{ "id" => "app", "attributes" => { "bundleId" => "guru.parso.tonearm" } }] }
    when "/apps/app/appStoreVersions"
      { "data" => [{ "id" => "v12", "attributes" => {
        "versionString" => "1.2", "appStoreState" => ENV["STATE"], "createdDate" => "2026-12-21" } }] }
    when "/builds"
      { "data" => [{ "id" => "b1", "attributes" => {
        "version" => "1190", "processingState" => ENV["PROCESSING"], "expired" => false } }] }
    else raise "unexpected GET #{path}"
    end
  end
  def patch(path, body)
    puts("WRITE PATCH #{path} #{body.dig(:data, :id)}")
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

out="$(attach PREPARE_FOR_SUBMISSION VALID attach --version 1.2 --build 1190 --confirm UPDATE)" \
  || fail "a valid build should attach"
[ "$(grep -c '^WRITE' <<<"$out")" = 1 ] || fail "attach must make exactly one write: $out"
grep -Fxq 'WRITE PATCH /appStoreVersions/v12/relationships/build b1' <<<"$out" \
  || fail "attach must set the version's build: $out"

refuses() {
  local why="$1"; shift
  if out="$(attach "$@" 2>&1)"; then fail "should refuse $why"; fi
  if grep -q '^WRITE' <<<"$out"; then fail "wrote something while refusing $why: $out"; fi
}
refuses "a version that is not editable" WAITING_FOR_REVIEW VALID attach --version 1.2 --build 1190 --confirm UPDATE
refuses "a build still processing" PREPARE_FOR_SUBMISSION PROCESSING attach --version 1.2 --build 1190 --confirm UPDATE
refuses "another version" PREPARE_FOR_SUBMISSION VALID attach --version 1.3 --build 1190 --confirm UPDATE
refuses "a missing confirmation" PREPARE_FOR_SUBMISSION VALID attach --version 1.2 --build 1190
refuses "a missing build" PREPARE_FOR_SUBMISSION VALID attach --version 1.2 --confirm UPDATE

grep -Eq '^ +- attach$' "$workflow" || fail "the workflow must offer the attach command"
grep -Fq "inputs.command == 'attach'" "$workflow" || fail "the workflow must run the attach command"

echo "App Store attach build: OK"
