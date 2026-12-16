# frozen_string_literal: true

# The calendar-supplemental-oracle generator (rhoella/rhoella#196): the
# reference's calendar_preference and time_data surfaces — the ordered
# calendar list and the hour-cycle preference record per locale, the
# subtag ladder and the unknown-locale nil — as the byte-exact
# expectations the Rust, TypeScript and Python legs assert against
# (each vendor's tests/cldr-data/calendar-supplemental-oracle.json).
#
#   ruby tools/calendar_supplemental_oracle.rb /tmp/calendar-supplemental-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[ja-JP th-TH ar-EG zh-Hant-TW it-IT hi-IN en-GB-x].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

def supplemental_cases(cases, scope, locale)
  cases << { "kind" => "calendar_preference", "scope" => scope, "locale" => locale,
             "want" => Rhoella::Cldr.calendar_preference(locale) }
  cases << { "kind" => "time_data", "scope" => scope, "locale" => locale,
             "want" => Rhoella::Cldr.time_data(locale) }
end

cases = []
Rhoella::Cldr.locales.each { |locale| supplemental_cases(cases, "locale", locale) }
LADDER_LOCALES.each { |locale| supplemental_cases(cases, "ladder", locale) }
UNKNOWN_LOCALES.each { |locale| supplemental_cases(cases, "unknown", locale) }

File.write(
  ARGV.fetch(0, "calendar-supplemental-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "calendar supplemental oracle: #{cases.length} cases over #{Rhoella::Cldr.locales.length} locales"
