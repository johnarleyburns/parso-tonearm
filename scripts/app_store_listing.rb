#!/usr/bin/env ruby
# frozen_string_literal: true

# Inspect or update the Platterhead App Store listing through the App Store
# Connect API. Intended to run from the App Store Listing workflow, which
# supplies the API key through secrets.
#
# Usage:
#   scripts/app_store_listing.rb inspect
#   scripts/app_store_listing.rb apply --screenshots DIR --locale en-US \
#     [--version 1.1] [--build 1112] [--create-version 1.1] [--metadata FILE]
#
# Apply replaces the iPhone, iPad and Apple Watch screenshot sets and, when a
# metadata file is supplied, updates the localized listing. Non-English
# screenshots are read from a subdirectory named for the app locale's language
# (`de/`, `es/`, `fr/`, `ja/`, `pt-BR/`, `zh-Hans/`).

require "base64"
require "digest"
require "json"
require "net/http"
require "openssl"
require "optparse"
require "uri"

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = ENV.fetch("APP_BUNDLE_ID", "guru.parso.tonearm")

SCREENSHOT_FILES = {
  "APP_IPHONE_67" => %w[
    iphone-light-listen.png
    iphone-light-now-playing.png
    iphone-light-my-music.png
    iphone-light-find.png
    iphone-light-settings.png
    iphone-dark-listen.png
    iphone-dark-now-playing.png
    iphone-dark-my-music.png
    iphone-dark-find.png
    iphone-dark-settings.png
  ],
  "APP_IPAD_PRO_3GEN_129" => %w[
    ipad-light-listen.png
    ipad-light-now-playing.png
    ipad-light-my-music.png
    ipad-light-find.png
    ipad-light-settings.png
    ipad-dark-listen.png
    ipad-dark-now-playing.png
    ipad-dark-my-music.png
    ipad-dark-find.png
    ipad-dark-settings.png
  ],
  "APP_WATCH_SERIES_10" => %w[
    watch-light-home.png
    watch-light-player.png
    watch-dark-home.png
    watch-dark-player.png
  ]
}.freeze

class Api
  def initialize
    key = OpenSSL::PKey.read(File.read(ENV.fetch("ASC_KEY_PATH")))
    header = encode({ alg: "ES256", kid: ENV.fetch("ASC_KEY_ID"), typ: "JWT" })
    payload = encode({
      iss: ENV.fetch("ASC_ISSUER_ID"),
      aud: "appstoreconnect-v1",
      exp: Time.now.to_i + 900
    })
    der = key.sign("SHA256", "#{header}.#{payload}")
    values = OpenSSL::ASN1.decode(der).value.map(&:value)
    raw = values.map { |n| [n.to_s(16).rjust(64, "0")].pack("H*") }.join
    @token = "#{header}.#{payload}.#{encode(raw)}"
  end

  def get(path, params = {})
    uri = URI("#{API}#{path}")
    uri.query = URI.encode_www_form(params) unless params.empty?
    request(Net::HTTP::Get.new(uri))
  end

  def post(path, body)
    uri = URI("#{API}#{path}")
    req = Net::HTTP::Post.new(uri)
    req.body = JSON.generate(body)
    request(req)
  end

  def patch(path, body)
    uri = URI("#{API}#{path}")
    req = Net::HTTP::Patch.new(uri)
    req.body = JSON.generate(body)
    request(req)
  end

  def delete(path)
    uri = URI("#{API}#{path}")
    request(Net::HTTP::Delete.new(uri))
  end

  private

  def encode(value)
    Base64.urlsafe_encode64(value.is_a?(String) ? value : JSON.generate(value), padding: false)
  end

  def request(req)
    req["Authorization"] = "Bearer #{@token}"
    req["Content-Type"] = "application/json"
    uri = req.uri
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
    body = response.body.to_s.empty? ? {} : JSON.parse(response.body)
    return body if response.is_a?(Net::HTTPSuccess)

    warn "App Store Connect API #{req.method} #{uri.path} failed: #{response.code} #{response.body}"
    exit 1
  end
end

def app_record(api)
  response = api.get("/apps", { "filter[bundleId]" => BUNDLE_ID, "limit" => 1 })
  app = response.fetch("data", []).first
  abort "No App Store Connect app found for #{BUNDLE_ID}" unless app
  app
end

def versions(api, app)
  api.get("/apps/#{app.fetch('id')}/appStoreVersions", {
    "filter[platform]" => "IOS",
    "limit" => 50
  }).fetch("data", []).sort_by { |item| item.dig("attributes", "createdDate").to_s }.reverse
end

def localization(api, version, locale)
  response = api.get("/appStoreVersions/#{version.fetch('id')}/appStoreVersionLocalizations", {
    "limit" => 50
  })
  response.fetch("data", []).find { |item| item.dig("attributes", "locale") == locale }
end

def screenshot_sets(api, localization)
  api.get("/appStoreVersionLocalizations/#{localization.fetch('id')}/appScreenshotSets", {
    "limit" => 50,
    "include" => "appScreenshots"
  })
end

def inspect_listing(api)
  app = app_record(api)
  puts "App: #{app.dig('attributes', 'name')} (#{app.fetch('id')}) bundle=#{BUNDLE_ID}"
  versions(api, app).each do |version|
    attrs = version.fetch("attributes")
    puts "  version #{attrs['versionString']} state=#{attrs['appStoreState']} id=#{version['id']} created=#{attrs['createdDate']}"
    localizations = api.get("/appStoreVersions/#{version.fetch('id')}/appStoreVersionLocalizations", { "limit" => 50 })
    localizations.fetch("data", []).each do |localization|
      locale = localization.dig("attributes", "locale")
      description = localization.dig("attributes", "description").to_s
      puts "    #{locale}: light-mode-note=#{description.include?('light mode support')}"
      sets = screenshot_sets(api, localization)
      included = sets.fetch("included", []).to_h { |item| [item.fetch("id"), item.dig("attributes", "fileName")] }
      sets.fetch("data", []).each do |set|
        screenshots = set.dig("relationships", "appScreenshots", "data") || []
        names = screenshots.map { |screenshot| included[screenshot.fetch("id")] || screenshot.fetch("id") }
        puts "      #{set.dig('attributes', 'screenshotDisplayType')} (#{names.length}): #{names.join(' | ')}"
      end
    end
  end
end

EDITABLE_STATES = %w[
  PREPARE_FOR_SUBMISSION
  INVALID_BINARY
  REJECTED
  METADATA_REJECTED
  DEVELOPER_REJECTED
].freeze

def editable_version(api, app, requested_version)
  candidates = versions(api, app).select do |version|
    EDITABLE_STATES.include?(version.dig("attributes", "appStoreState"))
  end
  candidates = candidates.select { |v| v.dig("attributes", "versionString") == requested_version } if requested_version
  candidates.first
end

def create_version(api, app, version_string)
  source = versions(api, app).find { |version| version.dig("attributes", "appStoreState") == "READY_FOR_SALE" }
  attributes = {
    platform: "IOS",
    versionString: version_string,
    releaseType: source&.dig("attributes", "releaseType") || "MANUAL"
  }
  copyright = source&.dig("attributes", "copyright")
  attributes[:copyright] = copyright if copyright
  version = api.post("/appStoreVersions", {
    data: {
      type: "appStoreVersions",
      attributes: attributes,
      relationships: {
        app: { data: { type: "apps", id: app.fetch("id") } }
      }
    }
  }).fetch("data")
  puts "Created App Store version #{version_string} (#{version['id']})"
  sleep 3
  version
end

def rename_version(api, version, version_string)
  api.patch("/appStoreVersions/#{version.fetch('id')}", {
    data: {
      type: "appStoreVersions",
      id: version.fetch("id"),
      attributes: { versionString: version_string }
    }
  })
  puts "Renamed App Store version #{version.dig('attributes', 'versionString')} to #{version_string}"
  version["attributes"]["versionString"] = version_string
  version
end

def ensure_localization(api, version, source_version, locale)
  existing = localization(api, version, locale)
  return existing if existing

  source = source_version ? localization(api, source_version, locale) : nil
  attributes = (source&.dig("attributes") || {}).slice(
    "description", "keywords", "promotionalText", "supportUrl", "marketingUrl", "whatsNew"
  )
  attributes[:locale] = locale
  api.post("/appStoreVersionLocalizations", {
    data: {
      type: "appStoreVersionLocalizations",
      attributes: attributes,
      relationships: {
        appStoreVersion: { data: { type: "appStoreVersions", id: version.fetch("id") } }
      }
    }
  }).fetch("data")
end

def ensure_app_info_localization(api, app, locale, metadata)
  infos = api.get("/apps/#{app.fetch('id')}/appInfos", { "limit" => 50 }).fetch("data", [])
  abort "No App Info record found for #{BUNDLE_ID}" if infos.empty?
  info = infos.find { |item| item.dig("attributes", "state") == "PREPARE_FOR_SUBMISSION" } || infos.first
  localizations = api.get("/appInfos/#{info.fetch('id')}/appInfoLocalizations", {
    "limit" => 50
  }).fetch("data", [])
  existing = localizations.find { |item| item.dig("attributes", "locale") == locale }
  attributes = {
    name: metadata["name"] || "Platterhead"
  }
  attributes[:subtitle] = metadata["subtitle"] if metadata["subtitle"]
  attributes[:privacyPolicyUrl] = metadata["privacyPolicyUrl"] if metadata["privacyPolicyUrl"]

  if existing
    api.patch("/appInfoLocalizations/#{existing.fetch('id')}", {
      data: {
        type: "appInfoLocalizations",
        id: existing.fetch("id"),
        attributes: attributes
      }
    })
    return existing
  end

  attributes[:locale] = locale
  api.post("/appInfoLocalizations", {
    data: {
      type: "appInfoLocalizations",
      attributes: attributes,
      relationships: {
        appInfo: { data: { type: "appInfos", id: info.fetch("id") } }
      }
    }
  }).fetch("data")
end

def ensure_set(api, localization, display_type)
  response = api.get("/appStoreVersionLocalizations/#{localization.fetch('id')}/appScreenshotSets", {
    "filter[screenshotDisplayType]" => display_type,
    "limit" => 50
  })
  set = response.fetch("data", []).first
  return set if set

  api.post("/appScreenshotSets", {
    data: {
      type: "appScreenshotSets",
      attributes: { screenshotDisplayType: display_type },
      relationships: {
        appStoreVersionLocalization: {
          data: { type: "appStoreVersionLocalizations", id: localization.fetch("id") }
        }
      }
    }
  }).fetch("data")
end

def delete_set_screenshots(api, set_id)
  response = api.get("/appScreenshotSets/#{set_id}/appScreenshots", { "limit" => 50 })
  response.fetch("data", []).each do |screenshot|
    api.delete("/appScreenshots/#{screenshot.fetch('id')}")
  end
end

def upload_screenshot(api, set_id, path)
  bytes = File.binread(path)
  reservation = api.post("/appScreenshots", {
    data: {
      type: "appScreenshots",
      attributes: {
        fileName: File.basename(path),
        fileSize: bytes.bytesize
      },
      relationships: {
        appScreenshotSet: {
          data: { type: "appScreenshotSets", id: set_id }
        }
      }
    }
  }).fetch("data")
  screenshot_id = reservation.fetch("id")
  operations = reservation.dig("attributes", "uploadOperations") || []

  operations.each do |operation|
    offset = operation.fetch("offset")
    length = operation.fetch("length")
    uri = URI(operation.fetch("url"))
    req = Net::HTTPGenericRequest.new(operation.fetch("method"), true, true, uri.request_uri)
    operation.fetch("requestHeaders", []).each { |header| req[header.fetch("name")] = header.fetch("value") }
    req.body = bytes.byteslice(offset, length)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") { |http| http.request(req) }
    unless response.is_a?(Net::HTTPSuccess)
      abort "Upload of #{File.basename(path)} failed: #{response.code} #{response.body}"
    end
  end

  api.patch("/appScreenshots/#{screenshot_id}", {
    data: {
      type: "appScreenshots",
      id: screenshot_id,
      attributes: {
        uploaded: true,
        sourceFileChecksum: Digest::MD5.hexdigest(bytes)
      }
    }
  })

  deadline = Time.now + 120
  loop do
    state = api.get("/appScreenshots/#{screenshot_id}").dig("data", "attributes", "assetDeliveryState", "state")
    return if state == "COMPLETE"
    abort "Screenshot #{File.basename(path)} processing failed: #{state}" if %w[FAILED INVALID].include?(state)
    abort "Timed out waiting for #{File.basename(path)} to finish processing" if Time.now > deadline
    sleep 2
  end
end

def attach_build(api, app, version, build_version)
  return if build_version.to_s.empty?
  response = api.get("/builds", {
    "filter[app]" => app.fetch("id"),
    "filter[version]" => build_version.to_s,
    "limit" => 10
  })
  build = response.fetch("data", []).find { |item| item.dig("attributes", "version") == build_version.to_s }
  abort "No App Store Connect build #{build_version} found for #{BUNDLE_ID}" unless build
  api.patch("/appStoreVersions/#{version.fetch('id')}/relationships/build", {
    data: { type: "builds", id: build.fetch("id") }
  })
  puts "Attached build #{build_version} (#{build.fetch('id')})"
end

def screenshot_prefix(locale)
  dir = {
    "de-DE" => "de",
    "es-ES" => "es",
    "fr-FR" => "fr",
    "ja" => "ja",
    "pt-BR" => "pt-BR",
    "zh-Hans" => "zh-Hans"
  }[locale]
  dir ? "#{dir}/" : ""
end

def apply_listing(
  api,
  screenshots_dir,
  locale,
  requested_version,
  create_version_string,
  metadata,
  build_number,
  allow_partial_sets: false
)
  prefix = screenshot_prefix(locale)
  file_list = SCREENSHOT_FILES.transform_values { |files| files.map { |name| "#{prefix}#{name}" } }
  if allow_partial_sets
    # Accept a directory that contains only some device families (for example
    # an iPhone/iPad-only refresh). Update every set that is complete and leave
    # the others untouched; never replace a set with a half-populated one.
    incomplete = file_list.select do |_type, files|
      present = files.count { |name| File.file?(File.join(screenshots_dir, name)) }
      present.positive? && present < files.length
    end
    unless incomplete.empty?
      abort "Incomplete screenshot sets: #{incomplete.keys.join(', ')}"
    end
    file_list = file_list.select do |_type, files|
      files.all? { |name| File.file?(File.join(screenshots_dir, name)) }
    end
    abort "No complete screenshot sets found in #{screenshots_dir}" if file_list.empty?
    puts "Updating only the complete sets present: #{file_list.keys.join(', ')}"
  else
    missing = file_list.values.flatten.reject do |name|
      File.file?(File.join(screenshots_dir, name))
    end
    abort "Missing screenshots: #{missing.join(', ')}" unless missing.empty?
  end

  app = app_record(api)
  source_version = versions(api, app).find { |version| version.dig("attributes", "appStoreState") == "READY_FOR_SALE" }
  version = editable_version(api, app, requested_version)
  if version.nil? && requested_version
    # A first release can only have one PREPARE_FOR_SUBMISSION version. Rename
    # it instead of creating a second one (App Store Connect rejects that with
    # a 409 "cannot create a new version in the current state").
    if (existing = editable_version(api, app, nil))
      version = rename_version(api, existing, requested_version)
    end
  end
  if version.nil?
    abort "No editable App Store version found for #{BUNDLE_ID}; pass --create-version VERSION" unless create_version_string
    version = create_version(api, app, create_version_string)
  end
  puts "Updating version #{version.dig('attributes', 'versionString')} (#{version['id']})"
  # App Information owns the localized app name. Create it before adding the
  # version localization: otherwise App Store Connect auto-creates the
  # version localization with the primary name and rejects the request with a
  # duplicate-name conflict.
  if metadata && (metadata["name"] || metadata["subtitle"] || metadata["privacyPolicyUrl"])
    ensure_app_info_localization(api, app, locale, metadata)
    puts "Updated #{locale} App Information"
  end
  localization = ensure_localization(api, version, source_version, locale)
  abort "No #{locale} localization found" unless localization

  if metadata
    attributes = metadata.slice(
      "description", "keywords", "promotionalText", "supportUrl", "marketingUrl", "whatsNew"
    ).compact
    unless attributes.empty?
      api.patch("/appStoreVersionLocalizations/#{localization.fetch('id')}", {
        data: {
          type: "appStoreVersionLocalizations",
          id: localization.fetch("id"),
          attributes: attributes
        }
      })
      puts "Updated #{locale} version metadata"
    end
  end

  file_list.each do |display_type, files|
    set = ensure_set(api, localization, display_type)
    delete_set_screenshots(api, set.fetch("id"))
    files.each do |name|
      puts "Uploading #{display_type} #{name}"
      upload_screenshot(api, set.fetch("id"), File.join(screenshots_dir, name))
    end
  end
  puts "App Store screenshots updated"
  attach_build(api, app, version, build_number)
end

def remove_listing(api, locale, confirmation)
  abort "Type UPDATE in confirm to remove a localization" unless confirmation == "UPDATE"
  app = app_record(api)
  version = editable_version(api, app, nil)
  abort "No editable App Store version found for #{BUNDLE_ID}" unless version

  localization = localization(api, version, locale)
  if localization
    api.delete("/appStoreVersionLocalizations/#{localization.fetch('id')}")
    puts "Deleted #{locale} version localization"
  else
    puts "No #{locale} version localization"
  end

  infos = api.get("/apps/#{app.fetch('id')}/appInfos", { "limit" => 50 }).fetch("data", [])
  infos.each do |info|
    localizations = api.get("/appInfos/#{info.fetch('id')}/appInfoLocalizations", {
      "limit" => 50
    }).fetch("data", [])
    app_info = localizations.find { |item| item.dig("attributes", "locale") == locale }
    next unless app_info
    api.delete("/appInfoLocalizations/#{app_info.fetch('id')}")
    puts "Deleted #{locale} App Information localization"
  end
end

options = {
  locale: "en-US",
  version: nil,
  screenshots: nil,
  create_version: nil,
  metadata: nil,
  build: nil,
  confirm: nil,
  allow_partial_sets: false
}
command = ARGV.shift
OptionParser.new do |parser|
  parser.on("--screenshots DIR") { |value| options[:screenshots] = value }
  parser.on("--locale LOCALE") { |value| options[:locale] = value }
  parser.on("--version VERSION") { |value| options[:version] = value }
  parser.on("--create-version VERSION") { |value| options[:create_version] = value }
  parser.on("--metadata FILE") { |value| options[:metadata] = value }
  parser.on("--build VERSION") { |value| options[:build] = value }
  parser.on("--confirm WORD") { |value| options[:confirm] = value }
  parser.on("--allow-partial-sets") { options[:allow_partial_sets] = true }
end.parse!

api = Api.new

case command
when "inspect"
  inspect_listing(api)
when "apply"
  abort "--screenshots is required for apply" unless options[:screenshots]
  metadata = options[:metadata] ? JSON.parse(File.read(options[:metadata])) : nil
  apply_listing(
    api,
    options[:screenshots],
    options[:locale],
    options[:version],
    options[:create_version],
    metadata,
    options[:build],
    allow_partial_sets: options[:allow_partial_sets]
  )
when "remove"
  remove_listing(api, options[:locale], options[:confirm])
else
  abort "Usage: #{$PROGRAM_NAME} inspect|apply|remove ..."
end
