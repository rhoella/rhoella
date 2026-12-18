# frozen_string_literal: true

# The BCP 47 keywords + subdivision/zone aliases oracle
# (rhoella/rhoella#242): the reference's bcp47_keyword, bcp47_keywords,
# subdivision_alias and zone_alias surfaces as the byte-exact
# expectations the Rust, TypeScript and Python legs assert against.
#
#   ruby tools/bcp47_oracle.rb /tmp/bcp47-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

keywords = Rhoella::Cldr.bcp47_keywords
KEY_PROBES = (keywords["u"].keys + keywords["t"].keys).sort + %w[zz xx zz9]

alias_artifact = JSON.parse(File.read(File.join(DATA_PATH, "subdivision-zone-aliases.json")))
SUB_PROBES = alias_artifact["subdivision_aliases"].keys.sort + %w[zz cn99]
ZONE_PROBES = alias_artifact["zone_aliases"].keys.sort + ["America/Nope", "Nope/Zone"]

cases = []

KEY_PROBES.each do |key|
  cases << { "kind" => "keyword", "key" => key,
             "want" => Rhoella::Cldr.bcp47_keyword(key) }
end

SUB_PROBES.each do |code|
  cases << { "kind" => "subdivision_alias", "code" => code,
             "want" => Rhoella::Cldr.subdivision_alias(code) }
end

ZONE_PROBES.each do |zone|
  cases << { "kind" => "zone_alias", "zone" => zone,
             "want" => Rhoella::Cldr.zone_alias(zone) }
end

File.write(
  ARGV.fetch(0, "bcp47-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "bcp47_keywords" => keywords,
    "cases" => cases
  ) + "\n"
)
warn "bcp47 oracle: #{cases.length} cases"
