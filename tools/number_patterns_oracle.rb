# frozen_string_literal: true

# The number-patterns oracle (rhoella/rhoella#436): the reference's
# number_patterns surface — every baked locale's resolved record (the
# scientific format pattern, the rational patterns and the misc
# patterns), the subtag ladder and the unknown-locale nil — as the
# byte-exact expectations the Rust, TypeScript and Python legs assert
# against.
#
#   ruby tools/number_patterns_oracle.rb /tmp/number-patterns-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LADDER_LOCALES = %w[
  fr-FR es-ES de-DE pt-BR zh-Hant-TW en-GB-x ar-EG sr-Latn-RS hi-IN
].freeze
UNKNOWN_LOCALES = %w[xx zz].freeze

cases = []

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "number_patterns", "locale" => locale,
             "want" => Rhoella::Cldr.number_patterns(locale) }
end

LADDER_LOCALES.each do |locale|
  cases << { "kind" => "ladder", "locale" => locale,
             "want" => Rhoella::Cldr.number_patterns(locale) }
end

UNKNOWN_LOCALES.each do |locale|
  cases << { "kind" => "unknown", "locale" => locale,
             "want" => Rhoella::Cldr.number_patterns(locale) }
end

File.write(
  ARGV.fetch(0, "number-patterns-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "number patterns oracle: #{cases.length} cases over " \
     "#{Rhoella::Cldr.locales.length} locales"
