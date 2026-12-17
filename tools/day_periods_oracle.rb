# frozen_string_literal: true

# The day-periods-oracle generator (rhoella/rhoella#199): the
# reference's day_period_rules and day_period surfaces — the rule tables
# per locale, the time-to-period evaluation (fixed at points first, then
# the covering interval), the selection variant, the subtag ladder and
# the TR35 am/pm fallback — as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/day-periods-oracle.json).
#
#   ruby tools/day_periods_oracle.rb /tmp/day-periods-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

TIMES = %w[
  00:00 00:01 03:00 06:00 08:00 11:59 12:00 12:01 13:00 15:30 18:00 20:00
  21:00 23:59
].freeze
SELECTION_LOCALES = %w[en de ja zh es ar gsw hi-Latn no].freeze
SELECTION_TIMES = %w[00:00 06:00 11:59 12:00 18:00 23:59].freeze
LADDER_LOCALES = %w[ja-JP zh-Hant-TW en-GB-x sr-Latn-RS hi-Latn no und].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze
UNKNOWN_TIMES = %w[00:00 12:00 23:59].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "rules", "scope" => "locale", "locale" => locale,
             "want" => Rhoella::Cldr.day_period_rules(locale) }
end
LADDER_LOCALES.each do |locale|
  cases << { "kind" => "rules", "scope" => "ladder", "locale" => locale,
             "want" => Rhoella::Cldr.day_period_rules(locale) }
end
UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "rules", "scope" => "unknown", "locale" => locale,
             "want" => Rhoella::Cldr.day_period_rules(locale) }
end

Rhoella::Cldr.locales.each do |locale|
  TIMES.each do |time|
    cases << { "kind" => "day_period", "scope" => "locale", "locale" => locale,
               "time" => time, "type" => "format",
               "want" => Rhoella::Cldr.day_period(time, locale) }
  end
end

SELECTION_LOCALES.each do |locale|
  SELECTION_TIMES.each do |time|
    cases << { "kind" => "day_period", "scope" => "selection", "locale" => locale,
               "time" => time, "type" => "selection",
               "want" => Rhoella::Cldr.day_period(time, locale, type: :selection) }
  end
end

LADDER_LOCALES.each do |locale|
  %w[09:00 12:00].each do |time|
    cases << { "kind" => "day_period", "scope" => "ladder", "locale" => locale,
               "time" => time, "type" => "format",
               "want" => Rhoella::Cldr.day_period(time, locale) }
  end
end

UNKNOWN_LOCALES.each do |locale|
  UNKNOWN_TIMES.each do |time|
    cases << { "kind" => "day_period", "scope" => "unknown", "locale" => locale,
               "time" => time, "type" => "format",
               "want" => Rhoella::Cldr.day_period(time, locale) }
  end
end

File.write(
  ARGV.fetch(0, "day-periods-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "day periods oracle: #{cases.length} cases over #{Rhoella::Cldr.locales.length} locales"
