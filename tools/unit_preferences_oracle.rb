# frozen_string_literal: true

# The unit-preferences-oracle generator (rhoella/rhoella#202): the
# reference's unit_preferences and unit_preference surfaces — the
# resolved territory record per locale, the category/usage ranked lists
# for every baked locale, the TR35 usage truncation fallback, the subtag
# ladder and the unknown-locale nil — as the byte-exact expectations the
# Rust, TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/unit-preferences-oracle.json).
#
#   ruby tools/unit_preferences_oracle.rb /tmp/unit-preferences-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

record = Rhoella::Cldr.unit_preferences("en")
PAIRS = record.keys.sort.flat_map do |category|
  record[category].keys.sort.map { |usage| [category, usage] }
end

RECORD_LOCALES = %w[en en-GB fr-CA ja zh-Hant es-419 en-001 en-150 ar de-CH].freeze
LADDER_LOCALES = %w[fr-FR en-GB-x zh-Hant-TW es-419 ar-EG sr-Latn-RS].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze
FALLBACK_PROBES = [
  ["area", "land-agriculture-grain", "en"],
  ["area", "land-detail", "en"],
  ["length", "person-height-imperial", "en"],
  ["length", "person-height-metric", "en"],
  ["length", "road-detail", "en"],
  ["length", "unknown-usage-name", "en"],
  ["volume", "fluid-milk", "en"],
  ["temperature", "weather-hourly", "en"],
  ["speed", "wind-gust", "en"],
  ["year-duration", "person-age-years", "en"],
].freeze

cases = []

RECORD_LOCALES.each do |locale|
  cases << { "kind" => "preferences", "scope" => "locale", "locale" => locale,
             "want" => Rhoella::Cldr.unit_preferences(locale) }
end
LADDER_LOCALES.each do |locale|
  cases << { "kind" => "preferences", "scope" => "ladder", "locale" => locale,
             "want" => Rhoella::Cldr.unit_preferences(locale) }
end
UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "preferences", "scope" => "unknown", "locale" => locale,
             "want" => Rhoella::Cldr.unit_preferences(locale) }
end

Rhoella::Cldr.locales.each do |locale|
  PAIRS.each do |category, usage|
    cases << { "kind" => "preference", "scope" => "locale", "locale" => locale,
               "category" => category, "usage" => usage,
               "want" => Rhoella::Cldr.unit_preference(category, locale, usage: usage) }
  end
end

FALLBACK_PROBES.each do |category, usage, locale|
  cases << { "kind" => "preference", "scope" => "fallback", "locale" => locale,
             "category" => category, "usage" => usage,
             "want" => Rhoella::Cldr.unit_preference(category, locale, usage: usage) }
end

LADDER_LOCALES.each do |locale|
  cases << { "kind" => "preference", "scope" => "ladder", "locale" => locale,
             "category" => "length", "usage" => "default",
             "want" => Rhoella::Cldr.unit_preference("length", locale) }
end

UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "preference", "scope" => "unknown", "locale" => locale,
             "category" => "length", "usage" => "default",
             "want" => Rhoella::Cldr.unit_preference("length", locale) }
end

File.write(
  ARGV.fetch(0, "unit-preferences-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "unit preferences oracle: #{cases.length} cases over #{Rhoella::Cldr.locales.length} locales"
