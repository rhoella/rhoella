# frozen_string_literal: true

# The week-data-oracle generator (rhoella/rhoella#190): the reference's
# week_data surface — the resolved weekData record for every baked
# locale (region, first_day, min_days, weekend_start, weekend_end,
# week_of_preference), the subtag ladder and the unknown-locale nil —
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's tests/cldr-data/week-data-oracle.json).
#
# The cases pin:
#
#   * "week_data" rows: week_data(locale) for every baked locale (the
#     whole record per locale);
#   * "ladder" rows: subtag locales resolving onto a baked locale (the
#     standard ladder: fr-FR -> fr, zh-Hant-TW -> zh-Hant, …);
#   * "unknown" rows: a locale the package lacks — nil.
#
#   ruby tools/week_data_oracle.rb /tmp/week-data-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[
  fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x sr-Latn-RS
].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "week_data", "locale" => locale,
             "want" => Rhoella::Cldr.week_data(locale) }
end

LADDER_LOCALES.each do |locale|
  cases << { "kind" => "ladder", "locale" => locale,
             "want" => Rhoella::Cldr.week_data(locale) }
end

UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "unknown", "locale" => locale,
             "want" => Rhoella::Cldr.week_data(locale) }
end

File.write(
  ARGV.fetch(0, "week-data-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "week data oracle: #{cases.length} cases over #{Rhoella::Cldr.locales.length} locales"
