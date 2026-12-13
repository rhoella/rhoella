# frozen_string_literal: true

# The cldr-oracle calendar-section refresher: the shared cldr-oracle
# (the ports' test_cldr.{rs,ts,py} fixture, generated ad hoc at
# rhoella@5eba762) deep-compares calendar_symbols against a frozen
# table for every baked locale — so widening the calendars artifact
# (quarters/eras, the 0.2.11 wave) breaks all three vendored copies.
# This tool regenerates ONLY the calendar section from the reference,
# carrying the untouched sections (spellout/ordinal/list/plural/
# extra_rulesets) through byte-stable.
#
#   ruby tools/cldr_oracle_calendar_refresh.rb path/to/cldr-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

path = ARGV.fetch(0) { raise "usage: ruby tools/cldr_oracle_calendar_refresh.rb <cldr-oracle.json>" }
oracle = JSON.parse(File.read(path))

locales = oracle["calendar"].keys
oracle["calendar"] = locales.to_h do |locale|
  [locale, Rhoella::Cldr.calendar_symbols(locale)]
end
oracle["generator"] =
  "#{oracle['generator'].sub(/ @ [0-9a-f]+ /, ' ')}; calendar section refreshed by tools/cldr_oracle_calendar_refresh.rb"

File.write(path, JSON.pretty_generate(oracle) << "\n")
warn "cldr-oracle calendar refreshed: #{locales.length} locale tables"
