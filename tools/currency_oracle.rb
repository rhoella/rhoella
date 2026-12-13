# frozen_string_literal: true

# The currency-oracle generator: the reference's currency vocabulary
# surface, as the byte-exact expectations the Rust, TypeScript and
# Python legs assert against (each vendor's tests/cldr-data/
# currency-oracle.json — the units-oracle pattern). The cases pin:
#
#   * display names across locales;
#   * the standard and narrow symbols (the narrow form falls back to
#     the standard symbol where the locale distinguishes none);
#   * per-count amount patterns — the count derives the plural category
#     through the package's rules, composed as "{0} <name>";
#   * the subtag-ladder fallback (nil for a locale the package lacks).
#
# The loud error cases (an unknown form or category, a currency the
# package does not carry) are assertions in each leg's test, not
# oracle rows — a row is an expected VALUE.
#
#   ruby tools/currency_oracle.rb /tmp/currency-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# One locale per plural-rule family plus the major scripts (the
# units-oracle set) — and `no`, whose subtag ladder resolves to nothing
# (the package carries nb; the nil rows pin that law).
LOCALES = %w[
  en-US fr de es it pt nl sv da fi el tr ja ko vi th zh
  ru uk pl be cs ar he no
].freeze
CODES = %w[USD EUR JPY GBP CHF CNY INR RUB BRL KRW TRY XXX].freeze
COUNTS = ["0", "1", "2", "3", "5", "11", "21", "101", "1.5", "0.5"].freeze

def oracle_case(kind, locale, wanted, extra)
  { "kind" => kind, "locale" => locale, "want" => wanted }.merge(extra)
end

cases = []
LOCALES.each do |locale|
  CODES.each do |code|
    want = Rhoella::Cldr.currency_name(code, locale)
    cases << oracle_case("name", locale, want, "code" => code)
    %w[standard narrow].each do |form|
      want = Rhoella::Cldr.currency_symbol(code, locale, form: form)
      cases << oracle_case("symbol", locale, want, "code" => code, "form" => form)
    end
    COUNTS.each do |count|
      want = Rhoella::Cldr.currency_pattern(code, count: count, locale: locale)
      cases << oracle_case("pattern", locale, want, "code" => code, "count" => count)
    end
  end
end

File.write(
  ARGV.fetch(0, "currency-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "currency oracle: #{cases.length} cases"
