# frozen_string_literal: true

# The units-oracle generator: the reference's unit vocabulary surface,
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's tests/cldr-data/units-oracle.json — the
# display-names-oracle pattern). The cases pin:
#
#   * display names across locales and forms;
#   * per-count patterns — the count derives the plural category
#     through the package's rules, with per-locale category sets
#     (be's many, ar's zero, ja's other-only) covered;
#   * the compound patterns (per/times/power2/power3, counted powers);
#   * the subtag-ladder fallback (nil for a locale the package lacks).
#
# The loud error cases (unknown form/unit/compound, a count on per) are
# assertions in each leg's test, not oracle rows — a row is an expected
# VALUE.
#
#   ruby tools/units_oracle.rb /tmp/units-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# One locale per plural-rule family plus the major scripts: one/other
# (en, de, it, es, pt, nl, sv, da, fi, el, tr), other-only (ja, ko, vi,
# th, zh, id), one/few/many/other (ru, uk, pl, be, cs), zero..many
# (ar), one/two/other (he) — and `no`, whose subtag ladder resolves to
# nothing (the package carries nb; the nil rows pin that law).
LOCALES = %w[
  en-US fr de es it pt nl sv da fi el tr ja ko vi th zh
  ru uk pl be cs ar he no
].freeze
FORMS = %w[long short narrow].freeze
UNITS = %w[
  length-kilometer length-meter
  speed-kilometer-per-hour
  duration-day duration-hour
  mass-kilogram
  volume-liter
  energy-kilowatt-hour
  digital-gigabyte
].freeze
COUNTS = ["0", "1", "2", "3", "5", "11", "21", "101", "1.5", "0.5"].freeze
COMPOUNDS = [%w[per], %w[times], %w[power2], %w[power3]].freeze

def oracle_case(kind, locale, form, wanted, extra)
  { "kind" => kind, "locale" => locale, "form" => form,
    "want" => wanted }.merge(extra)
end

cases = []
LOCALES.each do |locale|
  FORMS.each do |form|
    UNITS.each do |unit|
      want = Rhoella::Cldr.unit_name(unit, locale, form: form)
      cases << oracle_case("name", locale, form, want,
                           "unit" => unit)
      COUNTS.each do |count|
        want = Rhoella::Cldr.unit_pattern(unit, count: count, locale: locale, form: form)
        cases << oracle_case("pattern", locale, form, want,
                             "unit" => unit, "count" => count)
      end
    end
    COMPOUNDS.each do |(compound)|
      want = Rhoella::Cldr.unit_compound_pattern(compound, locale: locale, form: form)
      cases << oracle_case("compound", locale, form, want,
                           "compound" => compound)
    end
    %w[power2 power3].each do |compound|
      want = Rhoella::Cldr.unit_compound_pattern(compound, count: "1", locale: locale, form: form)
      cases << oracle_case("compound", locale, form, want,
                           "compound" => compound, "count" => "1")
    end
  end
end

# The subtag-ladder fallback: a locale the package lacks is nil.
%w[length-kilometer speed-kilometer-per-hour].each do |unit|
  want = Rhoella::Cldr.unit_name(unit, "xx", form: "long")
  cases << oracle_case("name", "xx", "long", want, "unit" => unit)
end
%w[area-square-meter volume-liter].each do |unit|
  %w[long short].each do |form|
    want = Rhoella::Cldr.unit_pattern(unit, count: "2", locale: "xx", form: form)
    cases << oracle_case("pattern", "xx", form, want, "unit" => unit, "count" => "2")
  end
end
want = Rhoella::Cldr.unit_compound_pattern(:per, locale: "xx", form: "long")
cases << oracle_case("compound", "xx", "long", want, "compound" => "per")

File.write(
  ARGV.fetch(0, "units-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "units oracle: #{cases.length} cases"
