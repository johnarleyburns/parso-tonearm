#!/usr/bin/env bash
# The beta command gives one external TestFlight group one build. It must preview by default, never
# touch other groups, never expire or remove a build, and never submit an App Store version.
set -Eeuo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
sed '/^api = Api.new$/,$d' scripts/app_store_listing.rb > "$tmp/listing.rb"
cat > "$tmp/test.rb" <<'RUBY'
ARGV.replace(["beta"])
require_relative "listing"

class FakeApi
  attr_reader :writes
  # CI labels each build with a version of its own: 1.2.1199.
  def initialize(reviews: {}, in_group: ["b1197"], state: "VALID", labels: nil)
    @labels = labels || { "b1197" => "1.2.1197", "b1199" => "1.2.1199" }
    @reviews, @in_group, @state, @writes = reviews, in_group, state, []
  end

  BUILDS = { "b1197" => "1197", "b1199" => "1199" }.freeze

  def build(id)
    { "id" => id, "attributes" => { "version" => BUILDS[id], "processingState" => @state, "expired" => false } }
  end

  def get(path, params = {})
    case path
    when "/apps" then { "data" => [{ "id" => "app", "attributes" => {} }] }
    when "/betaGroups"
      { "data" => [
        { "id" => "in", "attributes" => { "name" => "Internal QA", "isInternalGroup" => true } },
        { "id" => "ext", "attributes" => { "name" => "Beta Testers", "isInternalGroup" => false } }
      ] }
    when "/betaGroups/ext/builds" then { "data" => @in_group.map { |id| build(id) } }
    when "/builds"
      id = BUILDS.key(params["filter[version]"])
      { "data" => id ? [build(id)] : [] }
    when %r{\A/builds/(\w+)/preReleaseVersion\z} then { "data" => { "attributes" => { "version" => @labels[$1] } } }
    when %r{\A/builds/(\w+)/buildBetaDetail\z} then { "data" => { "attributes" => { "externalBuildState" => "X" } } }
    else raise "unexpected GET #{path}"
    end
  end

  def safe_get(path, _params = {})
    id = path[%r{\A/builds/(\w+)/betaAppReviewSubmission\z}, 1] or raise "unexpected GET #{path}"
    state = @reviews[id]
    state && { "data" => { "id" => id, "attributes" => { "betaReviewState" => state } } }
  end

  def post(path, body) = @writes << [path, body]
  def patch(path, _) = raise("must not PATCH #{path}")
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
require "stringio"

api = FakeApi.new
text = quietly { beta_build(api, "1.2", "1199", "Beta Testers", nil) }
check "previews without UPDATE", api.writes.empty? && text.include?("1197") && text.include?("Preview")

api = FakeApi.new(reviews: { "b1197" => "APPROVED" })
quietly { beta_build(api, "1.2", "1199", "Beta Testers", "UPDATE") }
check "adds the build to the group, then asks for beta review",
      api.writes.map(&:first) == ["/betaGroups/ext/relationships/builds", "/betaAppReviewSubmissions"]
check "names only this build", api.writes[0][1] == { data: [{ type: "builds", id: "b1199" }] } &&
                               api.writes[1][1].dig(:data, :relationships, :build, :data, :id) == "b1199"

api = FakeApi.new(reviews: { "b1197" => "WAITING_FOR_REVIEW" })
quietly { beta_build(api, "1.2", "1199", "Beta Testers", "UPDATE") }
check "a build labelled as another version can be reviewed at the same time", api.writes.length == 2

api = FakeApi.new
check "refuses a build of another release",
      quietly { beta_build(api, "1.3", "1199", "Beta Testers", "UPDATE") } == :aborted && api.writes.empty?

api = FakeApi.new(reviews: { "b1197" => "WAITING_FOR_REVIEW" }, labels: { "b1197" => "1.2", "b1199" => "1.2" })
check "stops before any write when another build is with Apple",
      quietly { beta_build(api, "1.2", "1199", "Beta Testers", "UPDATE") } == :aborted && api.writes.empty?

api = FakeApi.new(reviews: { "b1199" => "WAITING_FOR_REVIEW" }, in_group: %w[b1197 b1199])
quietly { beta_build(api, "1.2", "1199", "Beta Testers", "UPDATE") }
check "running it again changes nothing", api.writes.empty?

%w[Internal\ QA Nobody].each do |group|
  api = FakeApi.new
  check "refuses #{group}", quietly { beta_build(api, "1.2", "1199", group, "UPDATE") } == :aborted && api.writes.empty?
end
api = FakeApi.new(state: "PROCESSING")
check "refuses an unprocessed build",
      quietly { beta_build(api, "1.2", "1199", "Beta Testers", "UPDATE") } == :aborted && api.writes.empty?
RUBY
ruby "$tmp/test.rb"
grep -q 'app_store_listing.rb beta --version "$VERSION" --build "$BUILD" --group "$GROUP" --confirm "$CONFIRM"' .github/workflows/app-store-listing.yml
echo "ok - workflow passes every input"
