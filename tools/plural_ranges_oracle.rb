# frozen_string_literal: true

# The plural-ranges-oracle generator (rhoella/rhoella#187): the
# reference's plural_range surface — the TR35 plural-ranges table
# through the locale ladder, the numeric and category-name coercion and
# the end-category default — as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/plural-ranges-oracle.json).
#
# The cases pin:
#
#   * "category" rows: plural_range(start, end, locale) for every baked
#     locale × all 36 category pairs (zero one two few many other) —
#     the table entries and the TR35 default (the end category) alike;
#   * "number" rows: plural_range(start, end, locale) for every baked
#     locale × a sample of numeric pairs (the category derives through
#     the plural rules for the locale);
#   * the ladder rows: subtag locales (en-US, ru-RU, ar-EG, zh-Hant-TW)
#     resolving onto the language-level table;
#   * the quiet edges: locales the plural-ranges table lacks (bo, eo,
#     mt, xh) and an unknown locale — the TR35 default, the end
#     category, never nil.
#
# The loud error cases (an unknown plural category name) are assertions
# in each leg's test, not oracle rows — a row is an expected VALUE.
#
#   ruby tools/plural_ranges_oracle.rb /tmp/plural-ranges-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

CATEGORIES = %w[zero one two few many other].freeze
NUMBER_PAIRS = [
  %w[0 1], %w[1 2], %w[2 5], %w[1 5], %w[5 11], %w[11 21],
  %w[21 22], %w[2 3], %w[1 1], %w[1.5 2.5], %w[0 2], %w[2 1],
].freeze
LADDER_LOCALES = %w[en-US ru-RU ar-EG zh-Hant-TW].freeze
NO_TABLE_LOCALES = %w[bo eo mt xh].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  CATEGORIES.each do |start|
    CATEGORIES.each do |finish|
      cases << { "kind" => "category", "locale" => locale, "start" => start,
                 "end" => finish,
                 "want" => Rhoella::Cldr.plural_range(start, finish, locale) }
    end
  end
  NUMBER_PAIRS.each do |start, finish|
    cases << { "kind" => "number", "locale" => locale, "start" => start,
               "end" => finish,
               "want" => Rhoella::Cldr.plural_range(start, finish, locale) }
  end
end

(LADDER_LOCALES + NO_TABLE_LOCALES + %w[xx]).each do |locale|
  CATEGORIES.each do |start|
    CATEGORIES.each do |finish|
      cases << { "kind" => "edge", "locale" => locale, "start" => start,
                 "end" => finish,
                 "want" => Rhoella::Cldr.plural_range(start, finish, locale) }
    end
  end
end

File.write(
  ARGV.fetch(0, "plural-ranges-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "plural ranges oracle: #{cases.length} cases over #{Rhoella::Cldr.locales.length} locales"
