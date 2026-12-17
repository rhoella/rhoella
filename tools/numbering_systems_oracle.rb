# frozen_string_literal: true

# The numbering-systems-oracle generator (rhoella/rhoella#218): the
# reference's numbering-system surface — the 97-system registry record
# per code, the per-locale default numbering system and other numbering
# systems map, the subtag ladder and the unknown-code / unknown-locale
# nils — as the byte-exact expectations the Rust, TypeScript and Python
# legs assert against (each vendor's numbering-systems-oracle.json).
#
# The cases pin:
#
#   * "system" rows: numbering_system(code) for every registry code;
#   * "unknown_system" rows: a code the registry lacks — nil;
#   * "default" rows: default_numbering_system(locale) for every baked
#     locale;
#   * "other" rows: other_numbering_systems(locale) for every baked
#     locale;
#   * "ladder" rows: subtag locales resolving onto a baked locale;
#   * "unknown_locale" rows: a locale the package lacks — nil.
#
# Plus the whole `numbering_systems` registry under "registry".
#
#   ruby tools/numbering_systems_oracle.rb /tmp/numbering-systems-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "numbering-systems.json")))

UNKNOWN_SYSTEMS = %w[LATN latnX arabic 012 xxx].freeze
LADDER_LOCALES = %w[fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x sr-Latn-RS].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

cases = []

artifact["systems"].each_key do |code|
  cases << { "kind" => "system", "code" => code,
             "want" => Rhoella::Cldr.numbering_system(code) }
end
UNKNOWN_SYSTEMS.each do |code|
  cases << { "kind" => "unknown_system", "code" => code,
             "want" => Rhoella::Cldr.numbering_system(code) }
end
artifact["locales"].each_key do |locale|
  cases << { "kind" => "default", "locale" => locale,
             "want" => Rhoella::Cldr.default_numbering_system(locale) }
  cases << { "kind" => "other", "locale" => locale,
             "want" => Rhoella::Cldr.other_numbering_systems(locale) }
end
LADDER_LOCALES.each do |locale|
  cases << { "kind" => "ladder_default", "locale" => locale,
             "want" => Rhoella::Cldr.default_numbering_system(locale) }
  cases << { "kind" => "ladder_other", "locale" => locale,
             "want" => Rhoella::Cldr.other_numbering_systems(locale) }
end
UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "unknown_locale_default", "locale" => locale,
             "want" => Rhoella::Cldr.default_numbering_system(locale) }
  cases << { "kind" => "unknown_locale_other", "locale" => locale,
             "want" => Rhoella::Cldr.other_numbering_systems(locale) }
end

File.write(
  ARGV.fetch(0, "numbering-systems-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "registry" => Rhoella::Cldr.numbering_systems,
    "cases" => cases
  ) + "\n"
)
warn "numbering systems oracle: #{cases.length} cases over " \
     "#{artifact["systems"].length} systems, #{artifact["locales"].length} locales"
