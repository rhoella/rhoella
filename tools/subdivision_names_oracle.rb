# frozen_string_literal: true

# The subdivision-names oracle (rhoella/rhoella#435): the reference's
# subdivision_names / subdivision_name surfaces — every baked locale's
# record (English the full table; the other locales the localized
# entries they define), the subtag ladder, the localized gb* names, an
# unknown code and the missing-names locales (bo, eo, nb, xh) — as the
# byte-exact expectations the Rust, TypeScript and Python legs assert
# against (each vendor's tests/cldr-data/ or fixtures/cldr/
# subdivision-names-oracle.json).
#
#   ruby tools/subdivision_names_oracle.rb /tmp/subdivision-names-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[
  fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x sr-Latn-ME en-US
].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze
# [code, locale] rows: the full English table, the localized gb*
# entries, a code a non-English locale lacks, the missing-names locales
# and the unknown code/locale nils.
CODE_CASES = [
  ["ad02", "en"], ["gbeng", "en"], ["usca", "en"], ["zzzz", "en"],
  ["gbeng", "fr"], ["gbsct", "de"], ["gbwls", "ja"], ["gbeng", "ar"],
  ["gbeng", "zh-Hant"], ["gbeng", "sr"], ["gbeng", "en-GB"], ["gbeng", "fr-CA"],
  ["ad02", "de"], ["gbeng", "bo"], ["gbeng", "xx"], ["usca", "en-US"]
].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "subdivision_names", "locale" => locale,
             "want" => Rhoella::Cldr.subdivision_names(locale) }
end

LADDER_LOCALES.each do |locale|
  cases << { "kind" => "ladder", "locale" => locale,
             "want" => Rhoella::Cldr.subdivision_names(locale) }
end

UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "unknown", "locale" => locale,
             "want" => Rhoella::Cldr.subdivision_names(locale) }
end

CODE_CASES.each do |code, locale|
  cases << { "kind" => "subdivision_name", "code" => code, "locale" => locale,
             "want" => Rhoella::Cldr.subdivision_name(code, locale) }
end

File.write(
  ARGV.fetch(0, "subdivision-names-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "subdivision names oracle: #{cases.length} cases over " \
     "#{Rhoella::Cldr.locales.length} locales"
