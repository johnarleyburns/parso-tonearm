#!/usr/bin/env bash
# The submit command sends one App Store version to App Review. It must preview by default, need its own
# confirmation word, check the attached build is the one named, and never carry anything else along.
set -Eeuo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
sed '/^api = Api.new$/,$d' scripts/app_store_listing.rb > "$tmp/listing.rb"
cat > "$tmp/test.rb" <<'RUBY'
ARGV.replace(["submit"])
require_relative "listing"
require "stringio"

class FakeApi
  attr_reader :writes
  def initialize(state: "PREPARE_FOR_SUBMISSION", build: "1202", processing: "VALID", open: [], items: [])
    @state, @build, @processing, @open, @items, @writes = state, build, processing, open, items, []
  end

  def get(path, _params = {})
    case path
    when "/apps" then { "data" => [{ "id" => "app", "attributes" => {} }] }
    when "/apps/app/appStoreVersions"
      { "data" => [{ "id" => "v12", "attributes" => { "versionString" => "1.2", "appStoreState" => @state,
                                                      "releaseType" => "AFTER_APPROVAL", "createdDate" => "2" } }] }
    when "/appStoreVersions/v12/build"
      { "data" => @build && { "id" => "b", "attributes" => { "version" => @build, "processingState" => @processing } } }
    when "/reviewSubmissions" then { "data" => @open.map { |id, s| { "id" => id, "attributes" => { "state" => s } } } }
    when "/reviewSubmissions/draft/items"
      { "data" => @items.map { |v| { "id" => "i", "relationships" => { "appStoreVersion" => { "data" => v && { "id" => v } } } } } }
    else raise "unexpected GET #{path}"
    end
  end

  def post(path, body)
    @writes << [:post, path, body]
    { "data" => { "id" => "new" } }
  end

  def patch(path, body)
    @writes << [:patch, path, body]
    { "data" => { "id" => "x", "attributes" => { "state" => "WAITING_FOR_REVIEW" } } }
  end

  def delete(path) = raise("must not DELETE #{path}")
end

def check(name, ok) = ok ? puts("ok - #{name}") : abort("not ok - #{name}")
def quietly
  out, err = $stdout, $stderr
  $stdout = $stderr = StringIO.new
  yield
  $stdout.string
rescue SystemExit
  :aborted
ensure
  $stdout, $stderr = out, err
end
def run(api, version: "1.2", build: "1202", confirm: "SUBMIT") = quietly { submit_version(api, version, build, confirm) }

[nil, "", "UPDATE"].each do |word|
  api = FakeApi.new
  text = run(api, confirm: word)
  check "#{word.inspect} only previews", api.writes.empty? && text.include?("1202") && text.include?("Preview")
end

api = FakeApi.new
run(api)
check "creates a submission, adds this version, then submits it",
      api.writes.map { |w| w[0, 2] } == [[:post, "/reviewSubmissions"], [:post, "/reviewSubmissionItems"], [:patch, "/reviewSubmissions/new"]]
check "carries only this version",
      api.writes[1][2].dig(:data, :relationships).keys.sort == %i[appStoreVersion reviewSubmission] &&
      api.writes[1][2].dig(:data, :relationships, :appStoreVersion, :data, :id) == "v12" &&
      api.writes[2][2].dig(:data, :attributes) == { submitted: true }

api = FakeApi.new(open: [%w[draft READY_FOR_REVIEW]], items: ["v12"])
run(api)
check "finishes a draft that already holds this version", api.writes.map { |w| w[0, 2] } == [[:patch, "/reviewSubmissions/draft"]]

{
  "a draft holding something else" => [{ open: [%w[draft READY_FOR_REVIEW]], items: ["v12", nil] }, {}],
  "a submission already with Apple" => [{ open: [%w[sent WAITING_FOR_REVIEW]] }, {}],
  "a different attached build" => [{ build: "1199" }, {}],
  "no attached build" => [{ build: nil }, {}],
  "an unprocessed build" => [{ processing: "PROCESSING" }, {}],
  "a version that is not editable" => [{ state: "WAITING_FOR_REVIEW" }, {}],
  "a version that does not exist" => [{}, { version: "1.3" }],
  "a missing build number" => [{}, { build: "" }]
}.each do |name, (setup, call)|
  api = FakeApi.new(**setup)
  check "refuses #{name}", run(api, **call) == :aborted && api.writes.empty?
end
RUBY
ruby "$tmp/test.rb"
grep -q 'app_store_listing.rb submit --version "$VERSION" --build "$BUILD" --confirm "$CONFIRM"' .github/workflows/app-store-listing.yml
echo "ok - workflow passes every input"
