# frozen_string_literal: true

# The language-matching-oracle generator (rhoella/rhoella#233): the
# reference's language-match-distance surface — the TR35 matching
# distance (MD) over the written language-matching table for a grid of
# locale pairs (maximized locales; the `*` wildcards; the $variables
# expanded over the territory containment; the oneway rules) — as the
# byte-exact expectations the Rust, TypeScript and Python legs assert
# against (each vendor's language-matching-oracle.json).
#
# The cases pin:
#
#   * "distance" rows: language_match_distance(desired, supported) for
#     every ordered pair of the probe locale set.
#
# Plus the whole baked record under "language_matching".
#
#   ruby tools/language_matching_oracle.rb /tmp/language-matching-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

LOCALES = %w[
  en en-US en-GB en-AU en-CA en-IN en-001
  es es-ES es-419 es-AR es-MX
  pt pt-BR pt-PT pt-AO
  zh zh-Hans zh-Hant zh-CN zh-TW zh-HK zh-MO
  ja ja-Jpan ja-Hrkt
  ko ko-Kore ko-Hang
  sr sr-Latn sr-Cyrl
  nb nn no da hr bs sh
  ar ar-MA ar-EG ar-SA
  de fr ru uk th hi my und
].freeze

cases = []

LOCALES.each do |desired|
  LOCALES.each do |supported|
    cases << { "kind" => "distance", "desired" => desired,
               "supported" => supported,
               "want" => Rhoella::Cldr.language_match_distance(desired, supported) }
  end
end

File.write(
  ARGV.fetch(0, "language-matching-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "language_matching" => Rhoella::Cldr.language_matching,
    "cases" => cases
  ) + "\n"
)
warn "language matching oracle: #{cases.length} cases over " \
     "#{LOCALES.length} locales"
