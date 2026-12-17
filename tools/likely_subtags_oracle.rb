# frozen_string_literal: true

# The likely-subtags-oracle generator (rhoella/rhoella#209): the
# reference's maximize_locale and minimize_locale surfaces — the TR35
# Add Likely Subtags lookup order (lang-script-region -> lang-script ->
# lang-region -> lang), the Zzzz/ZZ stripping, the und filling, the
# Remove Likely Subtags trials (region-favoring default and the
# script-favoring variant) and the miss/edge probes — as the byte-exact
# expectations the Rust, TypeScript and Python legs assert against
# (each vendor's likely-subtags-oracle.json).
#
#   ruby tools/likely_subtags_oracle.rb /tmp/likely-subtags-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "likely-subtags.json")))
KEYS = artifact["likely_subtags"].keys
DASHED_KEYS = KEYS.select { |key| key.include?("-") }
SAMPLE_KEYS = KEYS.reject { |key| key.include?("-") }.each_slice(36).map(&:first)

PROBES = %w[
  en en-US en-Latn en-Latn-US zh zh-TW zh-Hant zh-Hant-TW zh-Hans zh-HK
  sr-ME de-Latn-DE und und-TW und-Arab-AF und-Latn-US en-ZZ en-Latn-ZZ
  EN-us en_US abq-TR xx xx-YY xx-Latn es-419 en-001 und-419
].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "maximize", "scope" => "locale", "locale" => locale,
             "want" => Rhoella::Cldr.maximize_locale(locale) }
  cases << { "kind" => "minimize", "scope" => "locale", "locale" => locale,
             "favor" => "region", "want" => Rhoella::Cldr.minimize_locale(locale) }
  cases << { "kind" => "minimize", "scope" => "locale", "locale" => locale,
             "favor" => "script", "want" => Rhoella::Cldr.minimize_locale(locale, favor: "script") }
end
(DASHED_KEYS + SAMPLE_KEYS).each do |locale|
  cases << { "kind" => "maximize", "scope" => "key", "locale" => locale,
             "want" => Rhoella::Cldr.maximize_locale(locale) }
end
PROBES.each do |locale|
  cases << { "kind" => "maximize", "scope" => "probe", "locale" => locale,
             "want" => Rhoella::Cldr.maximize_locale(locale) }
  cases << { "kind" => "minimize", "scope" => "probe", "locale" => locale,
             "favor" => "region", "want" => Rhoella::Cldr.minimize_locale(locale) }
  cases << { "kind" => "minimize", "scope" => "probe", "locale" => locale,
             "favor" => "script", "want" => Rhoella::Cldr.minimize_locale(locale, favor: "script") }
end

File.write(
  ARGV.fetch(0, "likely-subtags-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "likely subtags oracle: #{cases.length} cases " \
     "(#{Rhoella::Cldr.locales.length} locales, #{DASHED_KEYS.length} dashed keys, " \
     "#{SAMPLE_KEYS.length} sampled language keys, #{PROBES.length} probes)"
