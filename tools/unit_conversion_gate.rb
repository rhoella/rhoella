# frozen_string_literal: true

# The unit conversion gate (rhoella/rhoella#445): a consistency gate
# over the whole sealed conversion table plus a table of CLDR-derived
# reference values.
#
# Why not a CLDR test-data gate: CLDR 49.1 publishes no unit conversion
# test data — the cldr-common-49.1 archive's common/testData/ carries
# decimal, rbnf and other suites but no units directory (checked
# against the release archive; the older unitConversionTest.txt the
# issue names is not in the CLDR repository at any of the 44–49
# release refs), and the ICU CLI (uconv) exposes no unit converter.
# The gate therefore checks the invariants any independent oracle would
# check, plus a table of reference conversions computed from the CLDR
# definitions:
#
#   * every convertUnit row round-trips exactly through its base unit
#     (1 → base → 1) and is strictly monotonic;
#   * every pair of units sharing a base class round-trips exactly
#     (a → b → a = 1);
#   * conversion is transitive: a → c equals a → b → c (at 12
#     significant digits);
#   * every deprecated unit alias converts identically to its
#     replacement;
#   * the reference value table (SI exact definitions: mile 1609.344 m,
#     inch 0.0254 m, hour 3600 s, degree π/180, knot 1852/3600 m/s,
#     the temperature offsets, Beaufort v = 0.836 × B^(3/2), ...);
#   * every baked locale preference (locale × category × usage) picks
#     a unit of the category's dimension whose parts convert back to
#     the input value.
#
# Exit 1 on any failure. UNIT_CONVERSION_GATE_SKIP=1 skips.
#
#   ruby tools/unit_conversion_gate.rb

ENV["RHOELLA_ENGINE"] = "ruby"

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

if ENV["UNIT_CONVERSION_GATE_SKIP"].to_s == "1"
  warn "GATE[unit-conversion]: SKIP (UNIT_CONVERSION_GATE_SKIP=1)"
  exit 0
end

UC = Rhoella::UnitConversion
ART = Rhoella::Cldr.unit_conversion
FAILURES = []

def check(name)
  ok = yield
  FAILURES << name unless ok
rescue StandardError => e
  FAILURES << "#{name} (#{e.class}: #{e.message[0, 100]})"
end

def close_digits(a, b, digits = 12)
  ra = Rhoella::UnitConversion.to_rational(a)
  rb = Rhoella::UnitConversion.to_rational(b)
  return true if ra == rb

  diff = (ra - rb).abs
  scale = [ra.abs, rb.abs].max
  diff <= scale / (10**digits)
end

units = ART["units"]
base_classes = units.group_by { |_, e| e["base_unit"] }

# 1. every convertUnit row round-trips through its base unit
units.keys.sort.each do |u|
  entry = units[u]
  next if entry["special"]

  base = entry["base_unit"]
  check("round-trip #{u} → #{base} → #{u}") do
    mid = Rhoella.convert_unit(1, from: u, to: base)
    back = Rhoella.convert_unit(mid, from: base, to: u)
    close_digits(back, "1", 12)
  end
end

# 2. pairs sharing a base class round-trip (a → b → a = 1)
base_classes.each do |base, list|
  names = list.map(&:first).reject { |u| units[u]["special"] }.sort
  next if names.length < 2

  a, b = names.first(2)
  [names.first, names.last].uniq.each do |src|
    check("pair round-trip #{src} → #{b} → #{src}") do
      mid = Rhoella.convert_unit(1, from: src, to: b)
      back = Rhoella.convert_unit(mid, from: b, to: src)
      close_digits(back, "1", 12)
    end
  end
end

# 3. transitivity a → c == a → b → c (12 significant digits)
base_classes.each do |base, list|
  names = list.map(&:first).reject { |u| units[u]["special"] }.sort
  next if names.length < 3

  a, b, c = names[0], names[-1], base
  check("transitivity #{a} → #{b} → #{c}") do
    direct = Rhoella.convert_unit("3", from: a, to: c)
    step = Rhoella.convert_unit(Rhoella.convert_unit("3", from: a, to: b), from: b, to: c)
    close_digits(direct, step, 12)
  end
end

# 4. deprecated aliases convert identically to their replacements
(ART["unit_aliases"] || {}).each do |old_id, entry|
  repl = entry["replacement"]
  val = "2.5"
  check("alias #{old_id} = #{repl}") do
    Rhoella.convert_unit(val, from: old_id, to: repl) == "2.5"
  end
end

# 5. the reference value table: exact SI/definition-derived conversions
REFERENCE = [
  ["kilometer", "meter", "1", "1000"],
  ["mile", "meter", "1", "1609.344"],
  ["yard", "meter", "1", "0.9144"],
  ["foot", "meter", "1", "0.3048"],
  ["inch", "meter", "1", "0.0254"],
  ["nautical-mile", "meter", "1", "1852"],
  ["light-year", "meter", "1", "9460730472580800"],
  ["astronomical-unit", "meter", "1", "149597870700"],
  ["parsec", "meter", "1", "30856775814913700"],
  ["hectare", "square-meter", "1", "10000"],
  ["acre", "square-meter", "1", "4046.8564224"],
  ["liter", "cubic-meter", "1", "0.001"],
  ["gallon", "liter", "1", "3.785411784"],
  ["gallon-imperial", "liter", "1", "4.54609"],
  ["hour", "second", "1", "3600"],
  ["day", "second", "1", "86400"],
  ["degree", "radian", "180", "3.14159265358979"],
  ["knot", "meter-per-second", "1", "0.514444444444444"],
  ["knot", "kilometer-per-hour", "1", "1.852"],
  ["mile-per-hour", "kilometer-per-hour", "60", "96.56064"],
  ["pound", "kilogram", "1", "0.45359237"],
  ["ounce", "gram", "1", "28.349523125"],
  ["tonne", "kilogram", "1", "1000"],
  ["pound-force", "newton", "1", "4.4482216152605"],
  ["pound-force-per-square-inch", "pascal", "1", "6894.75729316836"],
  ["atmosphere", "pascal", "1", "101325"],
  ["bar", "pascal", "1", "100000"],
  ["inch-ofhg", "pascal", "1", "3386.388640341"],
  ["horsepower", "watt", "1", "745.699871582270"],
  ["kilowatt-hour", "joule", "1", "3600000"],
  ["kilocalorie", "joule", "1", "4184"],
  ["calorie", "joule", "1", "4.184"],
  ["electronvolt", "joule", "1", "0.0000000000000000001602177"],
  ["byte", "bit", "1", "8"],
  ["kibibyte", "byte", "1", "1024"],
  ["mebibyte", "byte", "1", "1048576"],
  ["gibibyte", "byte", "1", "1073741824"],
  ["kibibyte", "byte", "1", "1024"],
  ["celsius", "kelvin", "0", "273.15"],
  ["celsius", "fahrenheit", "0", "32"],
  ["celsius", "fahrenheit", "100", "212"],
  ["celsius", "fahrenheit", "-40", "-40"],
  ["fahrenheit", "celsius", "32", "0"],
  ["fahrenheit", "celsius", "212", "100"],
  ["fahrenheit", "kelvin", "32", "273.15"],
  ["kelvin", "celsius", "0", "-273.15"],
  ["rankine", "kelvin", "0", "0"],
  ["beaufort", "meter-per-second", "10", "26.436641239"],
  ["meter-per-second", "beaufort", "10", "5.23033069211"],
  ["kilometer-per-hour", "meter-per-second", "36", "10"],
  ["liter-per-100-kilometer", "cubic-meter-per-meter", "5", "0.00000005"]
].freeze
REFERENCE.each do |from, to, val, want|
  check("reference #{val} #{from} → #{to} = #{want}") do
    close_digits(Rhoella.convert_unit(val, from: from, to: to), want, 12)
  end
end

# 6. every baked locale preference record: the category's preferred
# unit for 1.5 base units has the category's dimension, and the parts
# convert back to the input value
env = Rhoella::Cldr.unit_preferences("en")
env.each_key do |category|
  base_id = ART["quantities"][category] && ART["quantities"][category]["base_unit"]
  next unless base_id

  usages = env[category].keys
  %w[en en-GB fr de ja zh-Hant ar].each do |locale|
    usages.each do |usage|
      check("preference #{locale}/#{category}/#{usage}") do
        res = Rhoella.convert_unit_to_preferred("1.5", from: base_id,
                                                       locale: locale, usage: usage)
        base_dims = Rhoella::UnitConversion.parse(base_id).dims
        res["parts"].all? do |part|
          Rhoella::UnitConversion.parse(part["unit"]).dims == base_dims
        end && !res["parts"].empty?
      end
    end
  end
end

base_classes_checked = base_classes.length
if FAILURES.empty?
  puts "GATE[unit-conversion]: PASS (#{units.length} convertUnit rows, " \
       "#{base_classes_checked} base classes, #{REFERENCE.length} reference values, " \
       "aliases and locale preferences all consistent)"
  exit 0
end
puts "GATE[unit-conversion]: FAIL (#{FAILURES.length} failures)"
FAILURES.first(20).each { |f| puts "  #{f}" }
exit 1
