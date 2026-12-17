# frozen_string_literal: true

# The parent-locales-oracle generator (rhoella/rhoella#206): the
# reference's parent_locale and collation_parent surfaces — the
# explicit parentLocale overrides, the nonlikelyScript rule, the
# default truncation, the collation-component overrides and the
# structural edge cases — as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# parent-locales-oracle.json).
#
#   ruby tools/parent_locales_oracle.rb /tmp/parent-locales-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "parent-locales.json")))
OVERRIDES = artifact["parent_locales"].keys
COLLATION_KEYS = artifact["collations"].keys

PROBES = %w[
  en-US en_GB en-001 en-150 es-419 es-AR es-ES pt-AO pt-PT pt-BR zh zh-TW
  zh-Hans zh-Hans-CN zh-Hant zh-Hant-TW zh-Hant-HK zh-Hant-MO hi hi-Latn
  sr sr-Latn sr-Latn-RS nb nn no no-NO und en de de-CH en-Latn en-Latn-US
  en-Latn-CA ru ru-Latn ja ja-Latn fr fr-Cyrl es es-Latn ar ar-Latn
  yue yue-Hant yue-Hans en-Dsrt en-Shaw ru-latn en-latn xx xx-YY xx-Latn
  EN
].freeze

COLLATION_PROBES = %w[
  yue yue-CN yue-Hans yue-Hans-CN yue-Hant yue-Hant-CN zh zh-Hant en xx
].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "parent_locale", "scope" => "locale", "locale" => locale,
             "want" => Rhoella::Cldr.parent_locale(locale) }
end
OVERRIDES.each do |locale|
  cases << { "kind" => "parent_locale", "scope" => "override", "locale" => locale,
             "want" => Rhoella::Cldr.parent_locale(locale) }
end
PROBES.each do |locale|
  cases << { "kind" => "parent_locale", "scope" => "probe", "locale" => locale,
             "want" => Rhoella::Cldr.parent_locale(locale) }
end
COLLATION_PROBES.each do |locale|
  cases << { "kind" => "collation_parent", "scope" => "probe", "locale" => locale,
             "want" => Rhoella::Cldr.collation_parent(locale) }
end

File.write(
  ARGV.fetch(0, "parent-locales-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "parent locales oracle: #{cases.length} cases " \
     "(#{Rhoella::Cldr.locales.length} locales, #{OVERRIDES.length} overrides, " \
     "#{COLLATION_KEYS.length} collation keys)"
