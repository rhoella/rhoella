# frozen_string_literal: true

# The extensions oracle (rhoella/rhoella#248, #249, #250, #251): the
# reference's locale_keywords, segmentations, sentence_suppressions,
# unit_gender, unit_grammatical_pattern and the derived-annotation
# surfaces as the byte-exact expectations the Rust, TypeScript and
# Python legs assert against.
#
#   ruby tools/extensions_oracle.rb /tmp/extensions-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

KEYWORD_PROBES = %w[
  de-u-co-phonebk en-US-u-ca-gregory-nu-latn ja-u-ca-japanese-co-kana
  en-u-ca-islamic-civil en-u-tz-usnyc de-u-co-phonebk-kf-upper-kn-true
  de-u-kr en-u-attr-ca-gregory en-u-ca-gregory-x-private en-u
  en en-US en-x-u-foo xx-u-ca-gregory
].freeze

SEG_LOCALES = %w[de el en es fr it ja pt ru und zh zh-Hant xx].freeze
SEG_PROBES = %w[de-AT en-US es-419 fr-CA zh-Hant-TW ja-JP ru-RU pt-BR xx].freeze

UNIT_GENDER_PROBES = [
  ["length-kilometer", "de", "long"],
  ["length-kilometer", "de-AT", "long"],
  ["length-kilometer", "fr", "long"],
  ["length-kilometer", "en", "long"],
  ["duration-hour", "de", "long"],
  ["length-kilometer", "de", "short"],
  ["length-kilometer", "xx", "long"]
].freeze

UNIT_GRAMMAR_PROBES = [
  ["length-kilometer", "other", "de", "long", "genitive"],
  ["length-kilometer", "one", "de", "long", "dative"],
  ["length-kilometer", "other", "de", "long", "nominative"],
  ["length-kilometer", "other", "de", "long", "nope"],
  ["length-kilometer", "other", "de", "short", "genitive"],
  ["duration-hour", "one", "ru", "long", "genitive"],
  ["duration-hour", "many", "ru", "long", "accusative"],
  ["length-kilometer", "other", "en", "long", "genitive"],
  ["length-kilometer", "other", "xx", "long", "genitive"]
].freeze

DERIVED_EMOJI_PROBES = ["👋🏻", "👋🏼", "⛹🏻‍♀", "🇦🇬", "😀", "x"].freeze
DERIVED_LOCALES = %w[en de ja zh-Hant en-AU en-US xx].freeze

cases = []

KEYWORD_PROBES.each do |locale|
  cases << { "kind" => "keywords", "locale" => locale,
             "want" => Rhoella::Cldr.locale_keywords(locale) }
end

(SEG_LOCALES + SEG_PROBES).each do |locale|
  cases << { "kind" => "segmentations", "locale" => locale,
             "want" => Rhoella::Cldr.segmentations(locale) }
  cases << { "kind" => "sentence_suppressions", "locale" => locale,
             "want" => Rhoella::Cldr.sentence_suppressions(locale) }
end

UNIT_GENDER_PROBES.each do |unit, locale, form|
  cases << { "kind" => "unit_gender", "unit" => unit, "locale" => locale, "form" => form,
             "want" => Rhoella::Cldr.unit_gender(unit, locale, form: form) }
end

UNIT_GRAMMAR_PROBES.each do |unit, count, locale, form, grammatical_case|
  cases << { "kind" => "unit_grammatical", "unit" => unit, "count" => count,
             "locale" => locale, "form" => form, "grammatical_case" => grammatical_case,
             "want" => Rhoella::Cldr.unit_grammatical_pattern(
               unit, count: count, locale: locale, form: form, grammatical_case: grammatical_case
             ) }
end

DERIVED_LOCALES.each do |locale|
  map = Rhoella::Cldr.emoji_derived_annotations(locale)
  cases << { "kind" => "derived_count", "locale" => locale,
             "want" => map ? map.length : nil }
end

DERIVED_EMOJI_PROBES.each do |emoji|
  DERIVED_LOCALES.each do |locale|
    cases << { "kind" => "derived_annotation", "emoji" => emoji, "locale" => locale,
               "want" => Rhoella::Cldr.emoji_derived_annotation(emoji, locale) }
  end
end

File.write(
  ARGV.fetch(0, "extensions-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "segmentations" => Rhoella::Cldr.segmentations("en"),
    "cases" => cases
  ) + "\n"
)
warn "extensions oracle: #{cases.length} cases"
