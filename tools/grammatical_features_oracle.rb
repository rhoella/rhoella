# frozen_string_literal: true

# The grammatical-features-oracle generator (rhoella/rhoella#236): the
# reference's grammatical-features surfaces — grammatical_features
# (the nominal target record per locale through the ladder),
# grammatical_derivations (the locale's own record or the root und
# record) and person_list_gender (the gender-list policy per locale) —
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's grammatical-features-oracle.json).
#
# The cases pin:
#
#   * "features" rows: grammatical_features(locale) for the 61 baked
#     nominal-target locales plus ladder/probe locales (de-DE, ru-RU,
#     en-US, zh-Hant-TW, fil-PH, nb-NO, xx, …).
#   * "derivations" rows: grammatical_derivations(locale) for the
#     derivation locales (de, fr, und) plus the ladder fallback probes
#     (de-AT, fr-CA, es, ja, en-US, und-US, xx).
#   * "person_list_gender" rows: person_list_gender(locale) for the 55
#     baked personList locales plus ladder/probe locales.
#
# Plus the whole baked record under "grammatical_data".
#
#   ruby tools/grammatical_features_oracle.rb /tmp/grammatical-features-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

data = Rhoella::Cldr.grammatical_data

FEATURE_PROBES = %w[de-DE de-AT ru-RU en-US ja-JP zh-Hant zh-Hant-TW zh-Hans-CN
                    fil-PH nb-NO nn-NO no-NO sr-Cyrl-ME xx qaa].freeze
DERIVATION_PROBES = %w[de fr und de-AT fr-CA es ja en-US und-US xx de-Latn-DE].freeze
PERSON_PROBES = %w[zh-Hant-TW zh-Hant-HK zh-Hans-CN zh-CN en-GB de-DE fil-PH
                   lij-IT nb-NO no-NO xx qaa].freeze

cases = []

(data["locales"].keys + FEATURE_PROBES).each do |locale|
  cases << { "kind" => "features", "locale" => locale,
             "want" => Rhoella::Cldr.grammatical_features(locale) }
end

DERIVATION_PROBES.each do |locale|
  cases << { "kind" => "derivations", "locale" => locale,
             "want" => Rhoella::Cldr.grammatical_derivations(locale) }
end

(data["person_list_gender"].keys + PERSON_PROBES).each do |locale|
  cases << { "kind" => "person_list_gender", "locale" => locale,
             "want" => Rhoella::Cldr.person_list_gender(locale) }
end

File.write(
  ARGV.fetch(0, "grammatical-features-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "grammatical_data" => data,
    "cases" => cases
  ) + "\n"
)
warn "grammatical features oracle: #{cases.length} cases"
