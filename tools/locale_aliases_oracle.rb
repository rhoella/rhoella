# frozen_string_literal: true

# The locale-aliases-oracle generator (rhoella/rhoella#215): the
# reference's canonical_locale surface — the TR35 Annex C Alias Rules
# loop, the BCP47 legacy rules, the Territory Exception and the syntax
# canonicalization — as the byte-exact expectations the Rust, TypeScript
# and Python legs assert against (each vendor's
# locale-aliases-oracle.json).
#
# The cases pin:
#
#   * "rule" rows: canonical_locale of every baked Alias Rule's type id
#     (reconstructed from the multimap: the language, script, region or
#     variant alias form);
#   * "legacy" rows: canonical_locale of every BCP47 legacy-rule key;
#   * "probe" rows: hand-picked cases (the Territory Exception, the
#     rule ordering, syntax canonicalization, chained rules, misses).
#
#   ruby tools/locale_aliases_oracle.rb /tmp/locale-aliases-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "locale-aliases.json")))

def rule_type_id(rule)
  type = rule["type"]
  parts = [type["l"].first || "und"]
  parts << type["s"].first if type["s"].first
  parts << type["r"].first if type["r"].first
  parts.concat(type["v"])
  parts.join("-")
end

PROBES = %w[
  en en-US EN-us en_US zh-Hant-TW ZH-hant-tw en-scouse-fonipa iw iw-IL sh
  sh-RS sh-YU sh-CS sh-SU en-UK en-UK-x ru-SU en-SU uk-SU und-UK und-SU
  und-GB und und-hepburn-heploc ja-Latn-hepburn-heploc und-heploc
  en-heploc Latn-US root zh-guoyu zh-cmn-Hans en-GB-oed i-mingo i-default
  no-bok hy-arevmda und-aaland und-arevela und-419 es-419 sgn-BE-FR
  zh-yue zh-min und-polytoni el-polyton und-Qaai en-Qaai en-AN fr-AN
  pap-AN x-y-z
].freeze

cases = []

artifact["rules"].each do |rule|
  id = rule_type_id(rule)
  cases << { "kind" => "rule", "locale" => id,
             "want" => Rhoella::Cldr.canonical_locale(id) }
end
artifact["legacy"].each_key do |key|
  cases << { "kind" => "legacy", "locale" => key,
             "want" => Rhoella::Cldr.canonical_locale(key) }
end
PROBES.each do |id|
  cases << { "kind" => "probe", "locale" => id,
             "want" => Rhoella::Cldr.canonical_locale(id) }
end

File.write(
  ARGV.fetch(0, "locale-aliases-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "locale aliases oracle: #{cases.length} cases " \
     "(#{artifact["rules"].length} rule types, #{artifact["legacy"].length} legacy, " \
     "#{PROBES.length} probes)"
