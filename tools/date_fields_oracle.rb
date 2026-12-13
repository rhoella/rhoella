# frozen_string_literal: true

# The date-fields-oracle generator: the reference's relative-date
# vocabulary surface, as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/date-fields-oracle.json — the units-oracle pattern).
# The cases pin:
#
#   * field display names across locales;
#   * the exact relatives for the offsets -2..2 (a locale that lacks
#     an exact form is a nil row — the lookup-miss law);
#   * the future/past relative-time patterns per count (the count
#     derives the plural category; the {0} stays the host's to fill);
#   * the subtag-ladder fallback (nil for a locale the package lacks).
#
# The loud error cases (an unknown field, category or direction) are
# assertions in each leg's test, not oracle rows.
#
#   ruby tools/date_fields_oracle.rb /tmp/date-fields-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# One locale per plural-rule family plus the major scripts (the
# units-oracle set) — and `no`, whose subtag ladder resolves to nothing.
LOCALES = %w[
  en-US fr de es it pt nl sv da fi el tr ja ko vi th zh
  ru uk pl be cs ar he no
].freeze
FIELDS = %w[year quarter month week day weekday hour minute second].freeze
OFFSETS = [-2, -1, 0, 1, 2].freeze
COUNTS = %w[1 2 5 21].freeze
DIRECTIONS = %w[future past].freeze

def oracle_case(kind, locale, wanted, extra)
  { "kind" => kind, "locale" => locale, "want" => wanted }.merge(extra)
end

cases = []
LOCALES.each do |locale|
  FIELDS.each do |field|
    want = Rhoella::Cldr.date_field_name(field, locale)
    cases << oracle_case("name", locale, want, "field" => field)
    OFFSETS.each do |offset|
      want = Rhoella::Cldr.relative_date(field, offset, locale)
      cases << oracle_case("relative", locale, want, "field" => field, "offset" => offset)
    end
    DIRECTIONS.each do |direction|
      COUNTS.each do |count|
        # A field that structurally carries no relative-time patterns
        # (weekday is name-only in CLDR) is LOUD through the reference —
        # the loud law is pinned in each leg's test, not as a row; a row
        # is an expected VALUE.
        begin
          want = Rhoella::Cldr.relative_time_pattern(field, count: count, locale: locale,
                                                     direction: direction)
        rescue Rhoella::CldrError
          next
        end
        cases << oracle_case("time", locale, want,
                             "field" => field, "count" => count, "direction" => direction)
      end
    end
  end
end

File.write(
  ARGV.fetch(0, "date-fields-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "date-fields oracle: #{cases.length} cases"
