# frozen_string_literal: true

# The unit-conversion oracle (rhoella/rhoella#445): the reference's
# convert_unit / convert_unit_to_parts / convert_unit_to_preferred /
# unit_quantity surfaces as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# unit-conversion-oracle.json). Cases:
#
#   convert    { from, to, value, want } — every convertUnit row to its
#              base unit and to a sibling unit of the same base class,
#              the prefixed and compound ids, the temperature offsets,
#              the beaufort scale, the deprecated unit aliases
#   parts      { from, to, value, want } — mixed chains (unit id or
#              array)
#   preferred  { from, value, locale, usage, want } — the locale
#              preference selection and the mixed decomposition
#   quantity   { unit, want } — the unit's CLDR quantity (category)
#   errors     { call, args, error } — the loud error classes
#
#   ruby tools/unit_conversion_oracle.rb /tmp/unit-conversion-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

ART = Rhoella::Cldr.unit_conversion
UNITS = ART["units"]

cases = []

# every convertUnit row: to the base unit, and to a sibling of the same
# base class (the first other unit sorting before/after it)
by_base = UNITS.group_by { |_, e| e["base_unit"] }
UNITS.keys.sort.each do |u|
  entry = UNITS[u]
  base = entry["base_unit"]
  if entry["special"]
    next
  end
  cases << { "kind" => "convert", "from" => u, "to" => base, "value" => "1",
             "want" => Rhoella.convert_unit(1, from: u, to: base) }
  cases << { "kind" => "convert", "from" => u, "to" => base, "value" => "2.5",
             "want" => Rhoella.convert_unit("2.5", from: u, to: base) }
  sibling = by_base[base].map(&:first).sort.find { |x| x != u }
  if sibling
    cases << { "kind" => "convert", "from" => u, "to" => sibling, "value" => "3",
               "want" => Rhoella.convert_unit(3, from: u, to: sibling) }
  end
end

CURATED = [
  ["kilometer", "meter", "3.5"], ["millisecond", "second", "2500"],
  ["megabyte", "byte", "1"], ["gibibyte", "byte", "1"],
  ["kilogram", "gram", "1.5"], ["milligram", "gram", "1500"],
  ["kilometer-per-hour", "meter-per-second", "36"],
  ["mile-per-hour", "kilometer-per-hour", "60"],
  ["knot", "kilometer-per-hour", "10"],
  ["pound-force-per-square-inch", "pascal", "1"],
  ["kilowatt-hour", "joule", "1"], ["square-foot", "square-meter", "100"],
  ["cubic-inch", "liter", "100"], ["degree", "radian", "180"],
  ["acre", "square-meter", "1"], ["hectare", "square-meter", "2"],
  ["liter-per-100-kilometer", "cubic-meter-per-meter", "5"],
  ["quart", "liter", "2"], ["fluid-ounce", "milliliter", "8"],
  ["teaspoon", "milliliter", "3"], ["horsepower", "watt", "100"],
  ["bar", "pascal", "1.013"], ["atmosphere", "pascal", "1"],
  ["light-year", "meter", "1"], ["parsec", "meter", "1"],
  ["astronomical-unit", "kilometer", "1"], ["tonne", "kilogram", "2"],
  ["stone", "kilogram", "10"], ["ounce", "gram", "16"],
  ["ounce-troy", "gram", "1"], ["carat", "gram", "5"],
  ["byte", "bit", "1"], ["kibibyte", "byte", "1"],
  ["inch-ofhg", "pascal", "30"], ["millimeter-ofhg", "pascal", "760"],
  ["meter-per-second-squared", "meter-per-square-second", "9.8"],
  ["inch-hg", "inch-ofhg", "1"], ["metric-ton", "tonne", "1"],
  ["part-per-million", "part-per-1e6", "5"], ["portion", "part", "2"],
  ["million", "1e6", "1"], ["pound-foot", "newton-meter", "1"],
  ["pound-per-square-inch", "pascal", "14.7"],
  ["knot", "meter-per-second", "10"]
].freeze
CURATED.each do |from, to, value|
  cases << { "kind" => "convert", "from" => from, "to" => to, "value" => value,
             "want" => Rhoella.convert_unit(value, from: from, to: to) }
end

TEMPS = [
  ["celsius", "fahrenheit", "0"], ["celsius", "fahrenheit", "32"],
  ["celsius", "fahrenheit", "100"], ["celsius", "fahrenheit", "-40"],
  ["fahrenheit", "celsius", "32"], ["fahrenheit", "celsius", "212"],
  ["fahrenheit", "celsius", "-40"], ["fahrenheit", "celsius", "98.6"],
  ["celsius", "kelvin", "0"], ["celsius", "kelvin", "-273.15"],
  ["kelvin", "celsius", "300"], ["fahrenheit", "kelvin", "32"],
  ["kelvin", "fahrenheit", "273.15"], ["fahrenheit", "celsius", "32.0001"],
  ["celsius", "fahrenheit", "36.6"]
].freeze
TEMPS.each do |from, to, value|
  cases << { "kind" => "convert", "from" => from, "to" => to, "value" => value,
             "want" => Rhoella.convert_unit(value, from: from, to: to) }
end

[
  ["beaufort", "meter-per-second", "0"], ["beaufort", "meter-per-second", "5"],
  ["beaufort", "meter-per-second", "10"], ["beaufort", "meter-per-second", "12"],
  ["meter-per-second", "beaufort", "0"], ["meter-per-second", "beaufort", "10"],
  ["meter-per-second", "beaufort", "33.5"], ["kilometer-per-hour", "beaufort", "50"]
].each do |from, to, value|
  cases << { "kind" => "convert", "from" => from, "to" => to, "value" => value,
             "want" => Rhoella.convert_unit(value, from: from, to: to) }
end

PARTS = [
  ["1.88", "meter", "foot-and-inch"], ["1", "meter", "foot-and-inch"],
  ["0.5", "meter", "foot-and-inch"], ["2.54", "meter", "foot-and-inch"],
  ["-5.5", "foot", "foot-and-inch"], ["5", "foot", "inch"],
  ["90", "second", "minute-and-second"], ["3661", "second", "minute-and-second"],
  ["30", "second", "minute-and-second"], ["1.5", "kilogram", "pound-and-ounce"],
  ["0.3", "kilogram", "pound-and-ounce"], ["10", "degree", "degree-and-arc-minute"],
  ["1.88", "meter", ["foot", "inch"]], ["3661", "second", ["hour", "minute", "second"]]
].freeze
PARTS.each do |value, from, to|
  cases << { "kind" => "parts", "from" => from, "to" => to, "value" => value,
             "want" => Rhoella.convert_unit_to_parts(value, from: from, to: to) }
end

PREFERRED = [
  ["5", "kilometer", "en-US", "default"],
  ["0.5", "kilometer", "en-US", "default"],
  ["5", "kilometer", "fr", "default"],
  ["5", "kilometer", "de", "default"],
  ["5", "kilometer", "ja", "default"],
  ["5", "kilometer", "zh-Hant", "default"],
  ["5", "kilometer", "ar", "default"],
  ["5", "kilometer", "en-001", "default"],
  ["5", "kilometer", "en-GB", "default"],
  ["5", "kilometer", "xx", "default"],
  ["1.88", "meter", "en-US", "person-height"],
  ["0.5", "meter", "en-US", "person-height"],
  ["1.88", "meter", "en-US", "road"],
  ["3", "mile", "en-US", "road"],
  ["100", "meter", "en-US", "road"],
  ["1.88", "meter", "fr", "person-height"],
  ["0.3", "kilogram", "en-US", "person"],
  ["70", "kilogram", "en-US", "person"],
  ["70", "kilogram", "en-GB", "person"],
  ["20", "celsius", "en-US", "weather"],
  ["20", "celsius", "de", "default"],
  ["20", "celsius", "fr", "default"],
  ["1", "liter", "en-US", "fluid"],
  ["2", "hectare", "en-US", "land"],
  ["50", "second", "en-US", "media"],
  ["50", "second", "en-US", "music-track"],
  ["10", "meter-per-second", "en-US", "wind"],
  ["10", "meter-per-second", "en-US", "default"],
  ["1000", "joule", "en-US", "default"],
  ["5000", "watt", "en-US", "default"],
  ["2.5", "meter-per-second-squared", "en-US", "default"],
  ["-5", "kilometer", "en-US", "default"]
].freeze
PREFERRED.each do |value, from, locale, usage|
  usage_kw = usage == "default" ? "default" : usage
  cases << { "kind" => "preferred", "from" => from, "value" => value,
             "locale" => locale, "usage" => usage_kw,
             "want" => Rhoella.convert_unit_to_preferred(value, from: from,
                                                          locale: locale, usage: usage_kw) }
end

QUANTITIES = %w[
  meter kilometer mile foot inch square-meter square-foot cubic-meter liter
  gram kilogram pound second millisecond minute hour day year kelvin celsius
  fahrenheit ampere volt watt kilowatt-hour pascal bar meter-per-second
  kilometer-per-hour mile-per-hour acre hectare byte bit meter-per-second-squared
  mile-per-gallon mile-per-gallon-imperial liter-per-100-kilometer
  foot-and-inch nope
].freeze
QUANTITIES.each do |u|
  cases << { "kind" => "quantity", "unit" => u, "want" => Rhoella.unit_quantity(u) }
end

errors = []
def capture_error(errors, call, args)
  yield
  errors << { "call" => call, "args" => args, "error" => "NOERROR" }
rescue Rhoella::UnitConversion::Error => e
  errors << { "call" => call, "args" => args,
              "error" => e.class.name.split("::").last }
end
capture_error(errors, "convert", ["1", "meter", "second"]) { Rhoella.convert_unit(1, from: "meter", to: "second") }
capture_error(errors, "convert", ["1", "nope", "meter"]) { Rhoella.convert_unit(1, from: "nope", to: "meter") }
capture_error(errors, "convert", ["1", "meter", "nope"]) { Rhoella.convert_unit(1, from: "meter", to: "nope") }
capture_error(errors, "convert", ["10", "beaufort", "meter-per-second"]) { Rhoella.convert_unit(-10, from: "beaufort", to: "meter-per-second") }
capture_error(errors, "convert", ["10", "meter-per-second", "beaufort"]) { Rhoella.convert_unit(-10, from: "meter-per-second", to: "beaufort") }
capture_error(errors, "parts", ["1", "meter", ["foot", "second"]]) { Rhoella.convert_unit_to_parts(1, from: "meter", to: ["foot", "second"]) }
capture_error(errors, "preferred", ["1", "nope", "en-US"]) { Rhoella.convert_unit_to_preferred(1, from: "nope", locale: "en-US") }

# argument errors (not UnitConversion::Error): the mixed from/to and the
# malformed value
arg_errors = []
[
  ["convert", ["1", "foot-and-inch", "meter"], -> { Rhoella.convert_unit(1, from: "foot-and-inch", to: "meter") }],
  ["convert", ["1", "meter", "foot-and-inch"], -> { Rhoella.convert_unit(1, from: "meter", to: "foot-and-inch") }],
  ["parts", ["1", "foot-and-inch", "meter"], -> { Rhoella.convert_unit_to_parts(1, from: "foot-and-inch", to: "meter") }],
  ["convert", ["abc", "meter", "foot"], -> { Rhoella.convert_unit("abc", from: "meter", to: "foot") }]
].each do |call, args, fn|
  begin
    fn.call
    arg_errors << { "call" => call, "args" => args, "error" => "NOERROR" }
  rescue ArgumentError
    arg_errors << { "call" => call, "args" => args, "error" => "ArgumentError" }
  end
end
errors.concat(arg_errors)

payload = {
  "cldr_release" => Rhoella::Cldr.release,
  "cases" => cases,
  "errors" => errors
}
File.write(ARGV.fetch(0, "unit-conversion-oracle.json"),
           JSON.pretty_generate(payload) + "\n")
warn "unit conversion oracle: #{cases.length} cases, #{errors.length} errors"
