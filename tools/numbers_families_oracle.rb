# frozen_string_literal: true

# The numbers-families oracle generator (rhoella/rhoella#254, #260,
# #262): the three numbers.json surfaces — compact_decimal_formats /
# compact_decimal_pattern, currency_spacing and number_symbols_for —
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's tests/cldr-data/numbers-families-oracle.json).
#
# The cases pin:
#
#   * "compact_decimal_formats" rows: the whole {short, long} record
#     for every baked locale;
#   * "compact_decimal_pattern" rows: the magnitude counts per locale,
#     the category fallback and the fr long 1000 "1" exception;
#   * "currency_spacing" rows: the whole record for every baked locale;
#   * "number_symbols_for" rows: every numbering system each baked
#     locale carries (latn, arab, hanidec, …);
#   * ladder rows and the unknown-locale / unknown-system nils.
#
#   ruby tools/numbers_families_oracle.rb /tmp/numbers-families-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[
  fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x sr-Latn-RS
].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

PATTERN_SAMPLES = [
  ["en", "1000", "one", "short"],
  ["en", "1000", "few", "short"],          # no few entry → other fallback
  ["en", "1000000", "other", "long"],
  ["fr", "1000", "1", "long"],             # the literal "1" exception → mille
  ["fr", "1000", "one", "long"],
  ["fr", "1000000", "one", "long"],
  ["de", "1000", "other", "short"],
  ["ja", "1000", "other", "short"],
  ["ar", "1000", "few", "short"],
  ["ar", "1000", "two", "short"],
  ["ru", "1000", "few", "short"],
  ["hi", "1000", "other", "short"],
].freeze
PATTERN_NILS = [
  ["en", "1000", "other", "medium"],       # unknown style
  ["en", "100", "other", "short"],         # unknown magnitude
  ["xx", "1000", "other", "short"],        # unknown locale
].freeze

locales = Rhoella::Cldr.locales
systems_table = JSON.parse(
  File.read(File.expand_path("../vendor/cldr/numbering-system-symbols.json", __dir__))
)["locales"]

cases = []

# Whole-record rows for every baked locale.
locales.each do |locale|
  cases << { "kind" => "compact_decimal_formats", "locale" => locale,
             "want" => Rhoella.compact_decimal_formats(locale) }
  cases << { "kind" => "currency_spacing", "locale" => locale,
             "want" => Rhoella.currency_spacing(locale) }
end

# compact_decimal_pattern: other at 1000/1000000 × short/long per locale.
locales.each do |locale|
  %w[short long].each do |style|
    %w[1000 1000000].each do |magnitude|
      cases << { "kind" => "compact_decimal_pattern", "locale" => locale,
                 "magnitude" => magnitude, "count" => "other", "style" => style,
                 "want" => Rhoella.compact_decimal_pattern(locale, magnitude,
                                                           count: "other", style: style) }
    end
  end
end
PATTERN_SAMPLES.each do |locale, magnitude, count, style|
  cases << { "kind" => "compact_decimal_pattern", "locale" => locale,
             "magnitude" => magnitude, "count" => count, "style" => style,
             "want" => Rhoella.compact_decimal_pattern(locale, magnitude,
                                                       count: count, style: style) }
end
PATTERN_NILS.each do |locale, magnitude, count, style|
  cases << { "kind" => "compact_decimal_pattern", "locale" => locale,
             "magnitude" => magnitude, "count" => count, "style" => style,
             "want" => Rhoella.compact_decimal_pattern(locale, magnitude,
                                                       count: count, style: style) }
end

# number_symbols_for: every numbering system each locale carries.
locales.each do |locale|
  systems_table.fetch(locale).each_key do |system|
    cases << { "kind" => "number_symbols_for", "locale" => locale,
               "numbering_system" => system,
               "want" => Rhoella.number_symbols_for(locale, system) }
  end
end
cases << { "kind" => "number_symbols_for", "locale" => "en",
           "numbering_system" => "bogus", "want" => nil }

# Ladder and unknown rows.
LADDER_LOCALES.each do |locale|
  cases << { "kind" => "compact_decimal_formats", "locale" => locale,
             "want" => Rhoella.compact_decimal_formats(locale) }
  cases << { "kind" => "currency_spacing", "locale" => locale,
             "want" => Rhoella.currency_spacing(locale) }
  cases << { "kind" => "compact_decimal_pattern", "locale" => locale,
             "magnitude" => "1000", "count" => "other", "style" => "short",
             "want" => Rhoella.compact_decimal_pattern(locale, "1000",
                                                       count: "other", style: "short") }
  cases << { "kind" => "number_symbols_for", "locale" => locale,
             "numbering_system" => "latn",
             "want" => Rhoella.number_symbols_for(locale, "latn") }
end
UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "compact_decimal_formats", "locale" => locale, "want" => nil }
  cases << { "kind" => "currency_spacing", "locale" => locale, "want" => nil }
  cases << { "kind" => "number_symbols_for", "locale" => locale,
             "numbering_system" => "latn", "want" => nil }
end

File.write(
  ARGV.fetch(0, "numbers-families-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "numbers families oracle: #{cases.length} cases over #{locales.length} locales"
