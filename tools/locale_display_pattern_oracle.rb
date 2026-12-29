# frozen_string_literal: true

# The locale-display-pattern oracle (rhoella/rhoella#437): the
# reference's locale_display_pattern surface — every baked locale's
# composed pattern record (locale_pattern, locale_separator,
# locale_key_type_pattern), the subtag ladder and the unknown-locale
# nil — as the byte-exact expectations the Rust, TypeScript and Python
# legs assert against.
#
#   ruby tools/locale_display_pattern_oracle.rb /tmp/locale-display-pattern-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[
  fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x ar-EG sr-Latn-RS
].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "locale_display_pattern", "locale" => locale,
             "want" => Rhoella::Cldr.locale_display_pattern(locale) }
end

LADDER_LOCALES.each do |locale|
  cases << { "kind" => "ladder", "locale" => locale,
             "want" => Rhoella::Cldr.locale_display_pattern(locale) }
end

UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "unknown", "locale" => locale,
             "want" => Rhoella::Cldr.locale_display_pattern(locale) }
end

File.write(
  ARGV.fetch(0, "locale-display-pattern-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "locale display pattern oracle: #{cases.length} cases over " \
     "#{Rhoella::Cldr.locales.length} locales"
