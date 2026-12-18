# frozen_string_literal: true

# The character-fallbacks-oracle generator (rhoella/rhoella#230): the
# reference's character fallback surface — character_fallback (the
# ordered substitute strings for a U+XXXX code point) and
# character_fallbacks (the whole 169-entry map) — as the byte-exact
# expectations the Rust, TypeScript and Python legs assert against (each
# vendor's character-fallbacks-oracle.json).
#
# The cases pin:
#
#   * "fallback" rows: character_fallback(code) for every code point;
#   * "unknown" rows: a code point the map lacks — nil.
#
# Plus the whole map under "fallbacks".
#
#   ruby tools/character_fallbacks_oracle.rb /tmp/character-fallbacks-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "character-fallbacks.json")))
fallbacks = artifact["fallbacks"]

UNKNOWN = %w[U+0000 U+0041 U+1F600 nope].freeze

cases = []

fallbacks.each_key do |code|
  cases << { "kind" => "fallback", "code" => code,
             "want" => Rhoella::Cldr.character_fallback(code) }
end

UNKNOWN.each do |code|
  cases << { "kind" => "unknown", "code" => code,
             "want" => Rhoella::Cldr.character_fallback(code) }
end

File.write(
  ARGV.fetch(0, "character-fallbacks-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "fallbacks" => Rhoella::Cldr.character_fallbacks,
    "cases" => cases
  ) + "\n"
)
warn "character fallbacks oracle: #{cases.length} cases over " \
     "#{fallbacks.length} code points"
