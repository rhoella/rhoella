# frozen_string_literal: true

# The cldr-misc-families oracle generator (rhoella/rhoella#255-#259):
# the five cldr-misc surfaces — exemplar_characters, context_transforms
# / context_transform, character_labels / character_label /
# character_label_pattern, typographic_names / typographic_name and
# locale_layout — as the byte-exact expectations the Rust, TypeScript
# and Python legs assert against (each vendor's
# tests/cldr-data/cldr-misc-oracle.json).
#
# The cases pin:
#
#   * "<family>" rows: the whole record for every baked locale;
#   * "context_transform" / "character_label" /
#     "character_label_pattern" / "typographic_name" rows: one lookup
#     per locale over the family's vocabulary;
#   * ladder rows: subtag locales resolving onto a baked locale;
#   * unknown rows: a locale (or key) the package lacks — nil.
#
#   ruby tools/cldr_misc_oracle.rb /tmp/cldr-misc-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[
  fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x sr-Latn-RS
].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

LABEL_KEYS = %w[
  digits emoji activities currency_symbols african_scripts animals_nature
  box_drawing braille
].freeze
TYPOGRAPHIC_CODES = %w[
  ital wght ital-subtype-1 opsz-subtype-12 frac
].freeze

locales = Rhoella::Cldr.locales
cases = []

# Whole-record rows for every baked locale.
locales.each do |locale|
  cases << { "kind" => "layout", "locale" => locale,
             "want" => Rhoella.locale_layout(locale) }
  cases << { "kind" => "context_transforms", "locale" => locale,
             "want" => Rhoella.context_transforms(locale) }
  cases << { "kind" => "character_labels", "locale" => locale,
             "want" => Rhoella.character_labels(locale) }
  cases << { "kind" => "typographic_names", "locale" => locale,
             "want" => Rhoella.typographic_names(locale) }
  cases << { "kind" => "exemplar_characters", "locale" => locale,
             "want" => Rhoella.exemplar_characters(locale) }
end

# context_transform: every usage x context for the locales carrying
# data; one nil row for each data-less locale.
locales.each do |locale|
  transforms = Rhoella.context_transforms(locale) || {}
  if transforms.empty?
    cases << { "kind" => "context_transform", "locale" => locale,
               "usage" => "languages", "context" => "stand_alone", "want" => nil }
  else
    transforms.each do |usage, contexts|
      contexts.each do |context, value|
        cases << { "kind" => "context_transform", "locale" => locale,
                   "usage" => usage, "context" => context, "want" => value }
      end
    end
  end
end
cases << { "kind" => "context_transform", "locale" => "en", "usage" => "languages",
           "context" => "bogus", "want" => nil }
cases << { "kind" => "context_transform", "locale" => "en", "usage" => "bogus",
           "context" => "stand_alone", "want" => nil }

# character_label / character_label_pattern lookups per locale.
locales.each do |locale|
  LABEL_KEYS.each do |key|
    cases << { "kind" => "character_label", "locale" => locale, "key" => key,
               "want" => Rhoella.character_label(locale, key) }
  end
  ((Rhoella.character_labels(locale) || {})["patterns"] || {}).each_key do |key|
    cases << { "kind" => "character_label_pattern", "locale" => locale,
               "key" => key,
               "want" => Rhoella.character_label_pattern(locale, key) }
  end
end
cases << { "kind" => "character_label", "locale" => "en", "key" => "bogus", "want" => nil }
cases << { "kind" => "character_label_pattern", "locale" => "en", "key" => "bogus",
           "want" => nil }

# typographic_name lookups per locale.
locales.each do |locale|
  TYPOGRAPHIC_CODES.each do |code|
    cases << { "kind" => "typographic_name", "locale" => locale, "code" => code,
               "want" => Rhoella.typographic_name(locale, code) }
  end
end
cases << { "kind" => "typographic_name", "locale" => "en", "code" => "bogus", "want" => nil }

# Ladder and unknown rows for the record-level families.
LADDER_LOCALES.each do |locale|
  cases << { "kind" => "layout", "locale" => locale,
             "want" => Rhoella.locale_layout(locale) }
  cases << { "kind" => "context_transforms", "locale" => locale,
             "want" => Rhoella.context_transforms(locale) }
  cases << { "kind" => "character_labels", "locale" => locale,
             "want" => Rhoella.character_labels(locale) }
  cases << { "kind" => "typographic_names", "locale" => locale,
             "want" => Rhoella.typographic_names(locale) }
  cases << { "kind" => "exemplar_characters", "locale" => locale,
             "want" => Rhoella.exemplar_characters(locale) }
end
UNKNOWN_LOCALES.each do |locale|
  %w[layout context_transforms character_labels typographic_names exemplar_characters].each do |kind|
    cases << { "kind" => kind, "locale" => locale, "want" => nil }
  end
end

File.write(
  ARGV.fetch(0, "cldr-misc-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "cldr-misc oracle: #{cases.length} cases over #{locales.length} locales"
