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
#   scripts/app_store_listing.rb attach --version 1.2 --build 1190 \
#     --confirm UPDATE
#   scripts/app_store_listing.rb beta --version 1.2 --build 1199 \
#     --group "Beta Testers" [--confirm UPDATE]
#   scripts/app_store_listing.rb submit --version 1.2 --build 1202 \
#     [--confirm SUBMIT]
#   scripts/app_store_listing.rb text --metadata DIR --version 1.2 \
#     [--confirm UPDATE]
#   scripts/app_store_listing.rb notes --notes FILE [--version 1.1] \
#     --confirm UPDATE
#   scripts/app_store_listing.rb accessibility --confirm PUBLISH
#
# Apply replaces the iPhone, iPad and Apple Watch screenshot sets and, when a
# metadata file is supplied, updates the localized listing. Non-English
# screenshots are read from a subdirectory named for the app locale's language
# (`de/`, `es/`, `fr/`, `ja/`, `pt-BR/`, `zh-Hans/`). The attach command
# sets a version's build and nothing else. The beta command gives an external
# TestFlight group a build and sends it to Beta App Review, or previews it
# without UPDATE. The text command updates listing
# text in every locale, or previews it without UPDATE. The notes command replaces
# the App Review notes and is guarded by `--confirm UPDATE`. The accessibility
# command publishes every draft accessibility declaration and is guarded by
# `--confirm PUBLISH`.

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
    iphone-dark-listen.png
    iphone-dark-now-playing.png
    iphone-dark-my-music.png
    iphone-dark-find.png
    iphone-dark-find-apple-music.png
    iphone-light-listen.png
    iphone-light-now-playing.png
    iphone-light-my-music.png
    iphone-light-find.png
    iphone-light-find-apple-music.png
  ],
  "APP_IPAD_PRO_3GEN_129" => %w[
    ipad-dark-listen.png
    ipad-dark-now-playing.png
    ipad-dark-my-music.png
    ipad-dark-find.png
    ipad-dark-find-apple-music.png
    ipad-light-listen.png
    ipad-light-now-playing.png
    ipad-light-my-music.png
    ipad-light-find.png
    ipad-light-find-apple-music.png
  ],
  "APP_WATCH_SERIES_10" => %w[
    watch-dark-home.png
    watch-dark-player.png
    watch-light-home.png
    watch-light-player.png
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

  # Best-effort GET for optional audit fields. App Store Connect exposes some
  # submission checks only to newer API versions, so a missing endpoint must not
  # turn a read-only audit into a failed job.
  def safe_get(path, params = {})
    body, _status = safe_get_with_status(path, params)
    body
  end

  def safe_get_with_status(path, params = {})
    uri = URI("#{API}#{path}")
    uri.query = URI.encode_www_form(params) unless params.empty?
    req = Net::HTTP::Get.new(uri)
    req["Authorization"] = "Bearer #{@token}"
    req["Content-Type"] = "application/json"
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
    return [nil, response.code.to_i] unless response.is_a?(Net::HTTPSuccess)

    body = response.body.to_s.empty? ? {} : JSON.parse(response.body)
    [body, response.code.to_i]
  rescue StandardError => e
    [nil, e.message]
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
  audit_listing(api, app)
end

def included_by_id(response)
  (response&.fetch("included", []) || []).to_h { |item| [item.fetch("id"), item] }
end

# Read-only submission audit. Every optional endpoint is best-effort: the
# human-facing App Store Connect UI remains authoritative for anything the
# public API does not expose.
def audit_listing(api, app)
  puts "\n=== Submission audit ==="
  app_attrs = app.fetch("attributes", {})
  puts "App SKU: #{app_attrs['sku'].inspect} primary locale: #{app_attrs['primaryLocale'].inspect}"
  puts "Content rights: #{app_attrs['contentRightsDeclaration'].inspect}"

  infos = api.safe_get("/apps/#{app.fetch('id')}/appInfos", {
    "limit" => 50,
    "include" => "appInfoLocalizations,ageRatingDeclaration,primaryCategory,secondaryCategory"
  }) || api.safe_get("/apps/#{app.fetch('id')}/appInfos", { "limit" => 50 })
  if infos
    included = included_by_id(infos)
    infos.fetch("data", []).each do |info|
      ia = info.fetch("attributes", {})
      puts "App info: state=#{ia['state'].inspect} ageRating=#{ia['appStoreAgeRating'].inspect} brazil=#{ia['brazilAgeRating'].inspect}"
      %w[primaryCategory secondaryCategory].each do |relationship|
        category_id = info.dig("relationships", relationship, "data", "id")
        category = included[category_id]
        status = "included"
        if category.nil?
          body, status = api.safe_get_with_status("/appInfos/#{info.fetch('id')}/#{relationship}")
          category = body&.dig("data")
        end
        if category.nil?
          app_categories, status = api.safe_get_with_status("/apps/#{app.fetch('id')}", { "include" => relationship })
          category = included_by_id(app_categories)[app_categories&.dig("data", "relationships", relationship, "data", "id")]
        end
        label = category&.dig("attributes", "name") || category&.fetch("id", nil) || "unknown"
        puts "  #{relationship}: #{label} (HTTP #{status})"
      end
      declaration = included[info.dig("relationships", "ageRatingDeclaration", "data", "id")]
      if declaration.nil?
        response = api.safe_get("/appInfos/#{info.fetch('id')}/ageRatingDeclaration")
        declaration = response&.dig("data")
      end
      if declaration
        answered = declaration.fetch("attributes", {}).select { |key, value| !value.nil? && key != "kidsAgeBand" }
        puts "  age declaration: #{answered.map { |key, value| "#{key}=#{value}" }.join(', ')}"
      else
        puts "  age declaration: unavailable through API"
      end
      localizations = info.dig("relationships", "appInfoLocalizations", "data")
      if localizations.nil? || localizations.empty?
        response = api.safe_get("/appInfos/#{info.fetch('id')}/appInfoLocalizations", { "limit" => 50 })
        localizations = response&.fetch("data", [])&.map { |item| { "id" => item.fetch("id") } } || []
        included = included.merge(included_by_id(response))
      end
      localizations.each do |reference|
        localization = included[reference["id"]]
        next unless localization

        la = localization.fetch("attributes", {})
        puts "  #{la['locale']}: name=#{la['name'].inspect} subtitle=#{la['subtitle'].inspect} privacy=#{la['privacyPolicyUrl'].inspect}"
      end
    end
  else
    puts "App info: unavailable through API"
  end

  version = editable_version(api, app, "1.1") || versions(api, app).first
  if version.nil?
    puts "No App Store version found"
    return
  end
  va = version.fetch("attributes", {})
  puts "Version #{va['versionString']} state=#{va['appStoreState'].inspect} releaseType=#{va['releaseType'].inspect} copyright=#{va['copyright'].inspect}"

  build = api.safe_get("/appStoreVersions/#{version.fetch('id')}/build")
  if build && (attributes = build.dig("data", "attributes"))
    puts "Build attached: #{attributes['version']} processing=#{attributes['processingState'].inspect} expired=#{attributes['expired'].inspect} encryption=#{attributes['usesNonExemptEncryption'].inspect} uploaded=#{attributes['uploadedDate']}"
  else
    puts "Build attached: NONE or unavailable"
  end

  review = api.safe_get("/appStoreVersions/#{version.fetch('id')}/appStoreReviewDetail")
  if review && (attributes = review.dig("data", "attributes"))
    attachment = attributes["attachment"]
    puts "Review detail: demoRequired=#{attributes['demoAccountRequired'].inspect} contact=#{attributes['contactFirstName']} #{attributes['contactLastName']} <#{attributes['contactEmail']}> #{attributes['contactPhone']} notes=#{attributes['notes'].to_s.length} chars attachment=#{attachment.is_a?(Hash) ? attachment['fileName'] : 'none'}"
    notes = attributes["notes"].to_s
    checks = {
      "no-sign-in" => notes.include?("Skip for now"),
      "demo-servers" => notes.include?("demo.navidrome.org") && notes.include?("demo.jellyfin.org"),
      "iap" => notes.include?("Contribute to Development"),
      "privacy" => notes.include?("Data Not Collected"),
      "content-rights" => notes.include?("Content rights"),
      "oauth" => notes.include?("OAuth"),
      "stale-providers" => !notes.match?(/Yandex\.Disk|\bSMB\b/),
      "repo-copy-match" => File.file?("docs/app-store-review-notes.txt") &&
        File.read("docs/app-store-review-notes.txt").strip == notes,
      "recording-attachment" => notes.downcase.include?("recording")
    }
    puts "Review notes checks: #{checks.map { |key, value| "#{key}=#{value}" }.join(', ')}"
  else
    puts "Review detail: unavailable through API"
  end

  localizations = api.get("/appStoreVersions/#{version.fetch('id')}/appStoreVersionLocalizations", { "limit" => 50 })
  localizations.fetch("data", []).each do |localization|
    attributes = localization.fetch("attributes", {})
    description = attributes["description"].to_s
    keywords = attributes["keywords"].to_s
    promotional = attributes["promotionalText"].to_s
    whats_new = attributes["whatsNew"].to_s
    missing = %w[description keywords supportUrl].select { |key| attributes[key].to_s.strip.empty? }
    puts "  #{attributes['locale']}: description=#{description.length}/4000 keywords=#{keywords.length}/100 promo=#{promotional.length}/170 whatsNew=#{whats_new.length} support=#{attributes['supportUrl'].inspect} marketing=#{attributes['marketingUrl'].inspect} missing=#{missing.join(',')}"
  end

  if (price = api.safe_get("/apps/#{app.fetch('id')}/appPriceSchedule", {
                            "limit" => 50,
                            "include" => "baseTerritory,manualPrices"
                          }))
    base = included_by_id(price)[price.dig("data", "relationships", "baseTerritory", "data", "id")]
    prices = price.dig("data", "relationships", "manualPrices", "data") || []
    puts "Price schedule: baseTerritory=#{base&.dig('attributes', 'countryCode') || 'unknown'} manualPrices=#{prices.length}"
  else
    details = api.safe_get("/apps/#{app.fetch('id')}", { "include" => "appPriceSchedule" })
    schedule = included_by_id(details)[details&.dig("data", "relationships", "appPriceSchedule", "data", "id")]
    if schedule
      puts "Price schedule: baseTerritory=#{schedule.dig('attributes', 'baseTerritory').inspect} included=present"
    else
      puts "Price schedule: unavailable through API (verify the free price in App Store Connect)"
    end
  end

  if (availability = api.safe_get("/apps/#{app.fetch('id')}/appAvailability", {
                                   "limit" => 50,
                                   "include" => "territoryAvailabilities"
                                 }))
    attrs = availability.dig("data", "attributes") || {}
    territories = availability.dig("data", "relationships", "territoryAvailabilities", "data") || []
    puts "Availability: newTerritories=#{attrs['availableInNewTerritories'].inspect} territoryAvailabilities=#{territories.length}"
  else
    details = api.safe_get("/apps/#{app.fetch('id')}", { "include" => "appAvailability" })
    availability = included_by_id(details)[details&.dig("data", "relationships", "appAvailability", "data", "id")]
    if availability
      puts "Availability: newTerritories=#{availability.dig('attributes', 'availableInNewTerritories').inspect} included=present"
    else
      puts "Availability: unavailable through API (verify in App Store Connect)"
    end
  end

  iaps = api.safe_get("/apps/#{app.fetch('id')}/inAppPurchasesV2", {
                        "limit" => 50,
                        "include" => "appStoreReviewScreenshot,inAppPurchasePriceSchedule"
                      }) || api.safe_get("/apps/#{app.fetch('id')}/inAppPurchasesV2", { "limit" => 50 })
  if iaps && iaps.fetch("data", []).any?
    iap_included = included_by_id(iaps)
    iaps.fetch("data", []).each do |iap|
      attributes = iap.fetch("attributes", {})
      puts "IAP: #{attributes['productId']} type=#{attributes['inAppPurchaseType'].inspect} state=#{attributes['state'].inspect} name=#{attributes['name'].inspect} note=#{attributes['reviewNote'].to_s.length} chars"
      localizations = api.safe_get("/inAppPurchasesV2/#{iap.fetch('id')}/inAppPurchaseLocalizations", { "limit" => 50 }) ||
                      api.safe_get("/inAppPurchases/#{iap.fetch('id')}/inAppPurchaseLocalizations", { "limit" => 50 })
      localizations&.fetch("data", [])&.each do |localization|
        la = localization.fetch("attributes", {})
        puts "  IAP #{la['locale']}: name=#{la['name'].inspect} description=#{la['description'].to_s.length} chars"
      end
      screenshot_id = iap.dig("relationships", "appStoreReviewScreenshot", "data", "id")
      screenshot = iap_included[screenshot_id]
      unless screenshot
        direct = api.safe_get("/inAppPurchasesV2/#{iap.fetch('id')}/appStoreReviewScreenshot") ||
                 api.safe_get("/inAppPurchases/#{iap.fetch('id')}/appStoreReviewScreenshot")
        screenshot = direct&.dig("data")
      end
      puts "  IAP review screenshot: #{screenshot ? "present (#{screenshot.dig('attributes', 'fileName') || 'uploaded'})" : 'not returned by API (verify in App Store Connect)'}"
      price_schedule_id = iap.dig("relationships", "inAppPurchasePriceSchedule", "data", "id")
      iap_price = iap_included[price_schedule_id]
      unless iap_price
        iap_price = api.safe_get("/inAppPurchasesV2/#{iap.fetch('id')}/inAppPurchasePriceSchedule", {
                                   "limit" => 50,
                                   "include" => "baseTerritory,manualPrices"
                                 })&.dig("data") || api.safe_get("/inAppPurchases/#{iap.fetch('id')}/inAppPurchasePriceSchedule", {
                                                                   "limit" => 50,
                                                                   "include" => "baseTerritory,manualPrices"
                                                                 })&.dig("data")
      end
      if iap_price
        prices = iap_price.dig("relationships", "manualPrices", "data") || []
        puts "  IAP price schedule: id=#{iap_price['id']} manualPrices=#{prices.length} (verify the $19.99 tier in App Store Connect)"
      else
        points = api.safe_get("/inAppPurchasesV2/#{iap.fetch('id')}/pricePoints", { "filter[territory]" => "USA", "limit" => 10 })
        if points && (point = points.fetch("data", []).first)
          puts "  IAP price point (USA): #{point.dig('attributes', 'customerPrice').inspect}"
        else
          puts "  IAP price: unavailable through API (verify $19.99 in App Store Connect)"
        end
      end
    end
  else
    puts "IAP: none found or unavailable through API"
  end

  version_iaps = api.safe_get("/appStoreVersions/#{version.fetch('id')}/inAppPurchases", { "limit" => 50 }) ||
                 api.safe_get("/appStoreVersions/#{version.fetch('id')}/relationships/inAppPurchases", { "limit" => 50 })
  if version_iaps
    count = version_iaps.fetch("data", []).length
    puts "IAP attached to version: #{count.positive? ? count : 'none returned (attach the first IAP in the web UI)'}"
  else
    puts "IAP attached to version: unavailable through API (verify in the version's In-App Purchases section)"
  end

  privacy = api.safe_get("/apps/#{app.fetch('id')}/appDataUsages", { "limit" => 50 }) ||
            api.safe_get("/appDataUsages", { "filter[app]" => app.fetch('id'), "limit" => 50 })
  if privacy
    puts "App privacy data usages: #{privacy.fetch('data', []).length}"
  else
    puts "App privacy data usages: unavailable through API (verify in App Store Connect)"
  end

  accessibility = api.safe_get("/apps/#{app.fetch('id')}/accessibilityDeclarations", { "limit" => 50 })
  if accessibility
    declarations = accessibility.fetch("data", [])
    puts "Accessibility declarations: #{declarations.length}"
    declarations.each do |declaration|
      attributes = declaration.fetch("attributes", {})
      enabled = attributes.select { |key, value| key.start_with?("supports") && value == true }.keys
      puts "  #{attributes['deviceFamily'].inspect} state=#{attributes['state'].inspect} published=#{attributes['publish'].inspect} supports=#{enabled.join(',')}"
    end
  else
    puts "Accessibility declarations: unavailable through API (verify in App Store Connect)"
  end
end

def publish_accessibility(api, confirmation)
  abort "Type PUBLISH in confirm to publish accessibility declarations" unless confirmation == "PUBLISH"
  app = app_record(api)
  declarations = api.get("/apps/#{app.fetch('id')}/accessibilityDeclarations", {
    "limit" => 50
  }).fetch("data", [])
  abort "No accessibility declarations found for #{BUNDLE_ID}" if declarations.empty?

  declarations.each do |declaration|
    attributes = declaration.fetch("attributes", {})
    family = attributes["deviceFamily"]
    state = attributes["state"]
    if state == "PUBLISHED"
      puts "#{family}: already published"
      next
    end

    id = declaration.fetch("id")
    result = api.patch("/accessibilityDeclarations/#{id}", {
      data: {
        type: "accessibilityDeclarations",
        id: id,
        attributes: { publish: true }
      }
    })
    published_state = result.dig("data", "attributes", "state")
    puts "#{family}: state=#{state.inspect} -> #{published_state.inspect}"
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

# Attach a processed build to an editable version and change nothing else.
# This never submits the version for review.
def attach_only(api, requested_version, build_version, confirmation)
  abort "Type UPDATE in confirm to attach a build" unless confirmation == "UPDATE"
  abort "--version and --build are required for attach" if [requested_version, build_version].any? { |v| v.to_s.empty? }
  app = app_record(api)
  version = editable_version(api, app, requested_version)
  abort "App Store version #{requested_version} is not editable or does not exist" unless version
  build = api.get("/builds", {
    "filter[app]" => app.fetch("id"),
    "filter[version]" => build_version.to_s,
    "limit" => 10
  }).fetch("data", []).find { |item| item.dig("attributes", "version") == build_version.to_s }
  state = build&.dig("attributes", "processingState")
  abort "Build #{build_version} is not ready (state=#{state.inspect})" unless state == "VALID"
  attach_build(api, app, version, build_version)
end

BETA_REVIEW_PENDING = %w[WAITING_FOR_REVIEW IN_REVIEW].freeze

def beta_review_state(api, build)
  api.safe_get("/builds/#{build.fetch('id')}/betaAppReviewSubmission")&.dig("data", "attributes", "betaReviewState")
end

def build_label(api, build)
  api.get("/builds/#{build.fetch('id')}/preReleaseVersion").dig("data", "attributes", "version").to_s
end

# Give one external TestFlight group a build and ask Apple's beta review for it.
# Without UPDATE it only prints what the group has now. Builds already in the
# group stay there: testers are always offered the newest approved one. This never
# expires a build and has nothing to do with submitting an App Store version.
def beta_build(api, version, build_version, group_name, confirmation)
  if [version, build_version, group_name].any? { |value| value.to_s.empty? }
    abort "--version, --build and --group are required for beta"
  end
  app = app_record(api)
  groups = api.get("/betaGroups", { "filter[app]" => app.fetch("id"), "limit" => 200 }).fetch("data", [])
  group = groups.find { |item| item.dig("attributes", "name") == group_name }
  names = groups.map { |item| item.dig("attributes", "name") }.join(", ")
  abort "No TestFlight group #{group_name.inspect} (found: #{names})" unless group
  abort "#{group_name} is an internal group; it needs no beta review" if group.dig("attributes", "isInternalGroup")

  build = api.get("/builds", {
    "filter[app]" => app.fetch("id"),
    "filter[version]" => build_version.to_s,
    "limit" => 10
  }).fetch("data", []).find { |item| item.dig("attributes", "version") == build_version.to_s }
  abort "No build #{build_version} found" unless build
  # CI labels build 1199 of version 1.2 as "1.2.1199".
  label = build_label(api, build)
  unless label == version.to_s || label.start_with?("#{version}.")
    abort "Build #{build_version} belongs to version #{label}, not #{version}"
  end
  state = build.dig("attributes", "processingState")
  abort "Build #{build_version} is not ready (state=#{state.inspect})" unless state == "VALID"
  abort "Build #{build_version} has expired" if build.dig("attributes", "expired")

  current = api.get("/betaGroups/#{group.fetch('id')}/builds", { "limit" => 200 }).fetch("data", [])
  puts "#{group_name}: #{current.length} build(s)"
  reviews = {}
  (current + [build]).uniq { |item| item.fetch("id") }.each do |item|
    reviews[item.fetch("id")] = beta_review_state(api, item)
    detail = api.get("/builds/#{item.fetch('id')}/buildBetaDetail").dig("data", "attributes", "externalBuildState")
    puts "  #{item.dig('attributes', 'version')}: review=#{reviews[item.fetch('id')].inspect} external=#{detail.inspect} " \
         "expired=#{item.dig('attributes', 'expired')} in_group=#{current.any? { |c| c['id'] == item['id'] }}"
  end
  blocker = current.find { |item| item["id"] != build["id"] && BETA_REVIEW_PENDING.include?(reviews[item["id"]]) &&
                                    build_label(api, item) == label }
  if blocker
    puts "Build #{blocker.dig('attributes', 'version')} is with Beta App Review; Apple takes one build of a version at a time"
  end
  return puts("Preview only: type UPDATE to give #{group_name} build #{build_version}") unless confirmation == "UPDATE"

  abort "Nothing changed: another build is in beta review" if blocker
  if current.none? { |item| item["id"] == build["id"] }
    api.post("/betaGroups/#{group.fetch('id')}/relationships/builds", {
      data: [{ type: "builds", id: build.fetch("id") }]
    })
    puts "Added build #{build_version} to #{group_name}"
  end
  return puts("Beta review already #{reviews[build['id']]}") if reviews[build["id"]]

  api.post("/betaAppReviewSubmissions", {
    data: {
      type: "betaAppReviewSubmissions",
      relationships: { build: { data: { type: "builds", id: build.fetch("id") } } }
    }
  })
  puts "Sent build #{build_version} to Beta App Review"
end

OPEN_SUBMISSION_STATES = %w[READY_FOR_REVIEW WAITING_FOR_REVIEW IN_REVIEW UNRESOLVED_ISSUES CANCELING COMPLETING].freeze

# Send one App Store version to App Review. Run it only when the owner has asked for this version to be
# submitted. The build has to be named so a stale attachment can't go out, and SUBMIT is its own word so
# that no UPDATE run can submit. Without it, it only prints what would be sent.
def submit_version(api, requested_version, build_version, confirmation)
  abort "--version and --build are required for submit" if [requested_version, build_version].any? { |v| v.to_s.empty? }
  app = app_record(api)
  version = editable_version(api, app, requested_version)
  abort "App Store version #{requested_version} is not editable or does not exist" unless version
  attached = api.get("/appStoreVersions/#{version.fetch('id')}/build")["data"]
  number = attached&.dig("attributes", "version")
  abort "Version #{requested_version} has build #{number.inspect} attached, not #{build_version}" unless number == build_version.to_s
  state = attached.dig("attributes", "processingState")
  abort "Build #{build_version} is not ready (state=#{state.inspect})" unless state == "VALID"

  open = api.get("/reviewSubmissions", {
    "filter[app]" => app.fetch("id"),
    "filter[platform]" => "IOS",
    "filter[state]" => OPEN_SUBMISSION_STATES.join(","),
    "limit" => 50
  }).fetch("data", [])
  sent = open.reject { |item| item.dig("attributes", "state") == "READY_FOR_REVIEW" }
  abort "A submission is already with Apple: #{sent.map { |i| i.dig('attributes', 'state') }.join(', ')}" if sent.any?
  draft = open.first
  held = []
  if draft
    held = api.get("/reviewSubmissions/#{draft.fetch('id')}/items", { "include" => "appStoreVersion", "limit" => 50 })
              .fetch("data", []).map { |item| item.dig("relationships", "appStoreVersion", "data", "id") }
    abort "The open draft submission holds other items; check it in App Store Connect" if held.any? { |id| id != version["id"] }
  end

  puts "Version #{requested_version}, build #{build_version}, release #{version.dig('attributes', 'releaseType')}"
  return puts("Preview only: type SUBMIT to send it to App Review") unless confirmation == "SUBMIT"

  submission = draft&.fetch("id") || api.post("/reviewSubmissions", {
    data: {
      type: "reviewSubmissions",
      attributes: { platform: "IOS" },
      relationships: { app: { data: { type: "apps", id: app.fetch("id") } } }
    }
  }).dig("data", "id")
  if held.empty?
    api.post("/reviewSubmissionItems", {
      data: {
        type: "reviewSubmissionItems",
        relationships: {
          reviewSubmission: { data: { type: "reviewSubmissions", id: submission } },
          appStoreVersion: { data: { type: "appStoreVersions", id: version.fetch("id") } }
        }
      }
    })
  end
  result = api.patch("/reviewSubmissions/#{submission}", {
    data: { type: "reviewSubmissions", id: submission, attributes: { submitted: true } }
  })
  puts "Submitted version #{requested_version} for App Review: #{result.dig('data', 'attributes', 'state')} (#{submission})"
end

TEXT_LIMITS = { "description" => 4000, "promotionalText" => 170, "whatsNew" => 4000 }.freeze

# Update the description, promotional text and What's New of every locale in a
# metadata directory, writing only what differs. Everything is checked before
# the first write. Without UPDATE it only prints the differences. Screenshots,
# keywords, URLs, App Information and the attached build are never touched.
def update_text(api, metadata_dir, requested_version, confirmation)
  abort "--version is required for text" if requested_version.to_s.empty?
  files = Dir[File.join(metadata_dir, "*.json")].sort
  abort "No metadata files in #{metadata_dir}" if files.empty?
  app = app_record(api)
  version = editable_version(api, app, requested_version)
  abort "App Store version #{requested_version} is not editable or does not exist" unless version

  changes = files.map do |file|
    metadata = JSON.parse(File.read(file, encoding: "UTF-8"))
    locale = metadata.fetch("locale")
    existing = localization(api, version, locale)
    abort "Version #{requested_version} has no #{locale} localization" unless existing
    wanted = metadata.slice(*TEXT_LIMITS.keys)
    wanted.each do |key, value|
      abort "#{locale} #{key} is empty" if value.to_s.strip.empty?
      abort "#{locale} #{key} is over #{TEXT_LIMITS[key]} characters" if value.length > TEXT_LIMITS[key]
    end
    changed = wanted.reject { |key, value| existing.dig("attributes", key).to_s.strip == value.strip }
    changed.each do |key, value|
      puts "#{locale} #{key}"
      live = existing.dig("attributes", key).to_s.lines.map(&:chomp)
      new = value.lines.map(&:chomp)
      (live - new).each { |line| puts "  - #{line}" }
      (new - live).each { |line| puts "  + #{line}" }
    end
    [locale, existing, changed]
  end
  changes.reject! { |_, _, changed| changed.empty? }
  if changes.empty?
    puts "Listing text already up to date"
    return
  end
  unless confirmation == "UPDATE"
    puts "Preview only; pass --confirm UPDATE to write #{changes.length} locales"
    return
  end
  changes.each do |locale, existing, changed|
    api.patch("/appStoreVersionLocalizations/#{existing.fetch('id')}", {
      data: {
        type: "appStoreVersionLocalizations",
        id: existing.fetch("id"),
        attributes: changed
      }
    })
    puts "Updated #{locale} text: #{changed.keys.join(', ')}"
  end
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

def update_review_notes(api, notes_path, requested_version, confirmation)
  abort "Type UPDATE in confirm to update App Review notes" unless confirmation == "UPDATE"
  notes = File.read(notes_path).strip
  abort "App Review notes are empty" if notes.empty?
  if notes.length > 4000
    abort "App Review notes are #{notes.length} characters; App Store Connect allows at most 4000"
  end
  app = app_record(api)
  version = editable_version(api, app, requested_version)
  abort "No editable App Store version found for #{BUNDLE_ID}" unless version
  detail = api.get("/appStoreVersions/#{version.fetch('id')}/appStoreReviewDetail")["data"]
  abort "No App Review detail found for version #{version.dig('attributes', 'versionString')}" unless detail
  api.patch("/appStoreReviewDetails/#{detail.fetch('id')}", {
    data: {
      type: "appStoreReviewDetails",
      id: detail.fetch("id"),
      attributes: { notes: notes }
    }
  })
  puts "Updated App Review notes for #{version.dig('attributes', 'versionString')} (#{notes.length} characters)"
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
  notes: nil,
  build: nil,
  confirm: nil,
  group: nil,
  allow_partial_sets: false
}
command = ARGV.shift
OptionParser.new do |parser|
  parser.on("--screenshots DIR") { |value| options[:screenshots] = value }
  parser.on("--locale LOCALE") { |value| options[:locale] = value }
  parser.on("--version VERSION") { |value| options[:version] = value }
  parser.on("--create-version VERSION") { |value| options[:create_version] = value }
  parser.on("--metadata FILE") { |value| options[:metadata] = value }
  parser.on("--notes FILE") { |value| options[:notes] = value }
  parser.on("--build VERSION") { |value| options[:build] = value }
  parser.on("--group NAME") { |value| options[:group] = value }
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
when "attach"
  attach_only(api, options[:version], options[:build], options[:confirm])
when "beta"
  beta_build(api, options[:version], options[:build], options[:group], options[:confirm])
when "submit"
  submit_version(api, options[:version], options[:build], options[:confirm])
when "text"
  abort "--metadata DIR is required for text" unless options[:metadata]
  update_text(api, options[:metadata], options[:version], options[:confirm])
when "notes"
  abort "--notes is required for notes" unless options[:notes]
  update_review_notes(api, options[:notes], options[:version], options[:confirm])
when "accessibility"
  publish_accessibility(api, options[:confirm])
when "remove"
  remove_listing(api, options[:locale], options[:confirm])
else
  abort "Usage: #{$PROGRAM_NAME} inspect|apply|attach|beta|submit|text|notes|accessibility|remove ..."
end
