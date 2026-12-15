# frozen_string_literal: true

# The calendar-oracle generator (rhoella/rhoella#169): the non-gregorian
# calendar surface — the reference's calendar_symbols(locale, calendar:)
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's tests/cldr-data/calendar-oracle.json).
# The cases pin:
#
#   * "table" rows: the whole symbol table (months, days, dayPeriods,
#     quarters, eras) for every baked calendar across the reference's
#     core locale set — the fourteen CORE_LOCALES;
#   * "month" rows: the month-1 wide name for every locale the package
#     carries × every baked calendar — the subtag ladder and calendar
#     selection across the full 96-locale set.
#
# The loud error cases (an unknown calendar name) and the quiet
# unknown-locale nil are assertions in each leg's test, not oracle rows
# — a row is an expected VALUE.
#
#   ruby tools/calendar_oracle.rb /tmp/calendar-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

CORE_LOCALES = %w[en ja zh zh-Hant fr de es ru ar ko it pt].freeze

cases = []
Rhoella::Cldr.locales.each do |locale|
  Rhoella::Cldr::CALENDARS.each do |calendar|
    months = Rhoella::Cldr.calendar_symbols(locale, calendar: calendar)
    if CORE_LOCALES.include?(locale)
      cases << {
        "kind" => "table", "locale" => locale, "calendar" => calendar,
        "want" => months,
      }
    end
    cases << {
      "kind" => "month", "locale" => locale, "calendar" => calendar,
      "want" => months&.dig("months", "format", "wide", "1"),
    }
  end
end

File.write(
  ARGV.fetch(0, "calendar-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "calendar oracle: #{cases.length} cases (#{cases.count { |row| row['kind'] == 'table' }} tables)"
