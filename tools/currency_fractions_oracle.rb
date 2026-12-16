# frozen_string_literal: true

# The currency-fractions-oracle generator (rhoella/rhoella#193): the
# reference's currency_fraction surface — the resolved fraction record
# (digits, rounding, cash_digits, cash_rounding) for every listed code
# and the DEFAULT fallback for codes the table does not list — as the
# byte-exact expectations the Rust, TypeScript and Python legs assert
# against (each vendor's tests/cldr-data/currency-fractions-oracle.json).
#
#   ruby tools/currency_fractions_oracle.rb /tmp/currency-fractions-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

UNLISTED_CODES = %w[USD EUR GBP USN ZZZ DEFAULT usd].freeze

table = JSON.parse(
  File.read(File.expand_path("../vendor/cldr/currency-fractions.json", __dir__))
)

cases = table["fractions"].keys.sort.map do |code|
  { "kind" => "listed", "code" => code,
    "want" => Rhoella::Cldr.currency_fraction(code) }
end
UNLISTED_CODES.each do |code|
  cases << { "kind" => "default", "code" => code,
             "want" => Rhoella::Cldr.currency_fraction(code) }
end

File.write(
  ARGV.fetch(0, "currency-fractions-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "currency fractions oracle: #{cases.length} cases"
