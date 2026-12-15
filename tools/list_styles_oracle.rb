# frozen_string_literal: true

# The list-styles-oracle generator: the reference's list join surface
# across the width variants, as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's tests/
# fixtures list-styles-oracle.json — the family-oracle pattern,
# rhoella/rhoella#167). The cases pin:
#
#   * every conjunction × style × item count (0/1/2/3/4) across the
#     script set — "A, B, & C" (en standard-short), "A、B" (ja
#     standard-short), the narrow joins;
#   * the subtag-ladder fallback (nil-locale rows join with ", ");
#   * the graceful variant fallback (a locale that lacks the variant
#     falls to the base type — none today, but the law is pinned by the
#     shape of the lookup, not by a row).
#
# The loud error cases (an unknown style or conjunction) are assertions
# in each leg's test, not oracle rows — a row is an expected VALUE.
#
#   ruby tools/list_styles_oracle.rb /tmp/list-styles-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LOCALES = %w[
  en-US en en-AU en-GB fr fr-CA de es it pt ja ko zh zh-Hant ru ar he
  th no
].freeze
CONJS = %w[and or unit].freeze
STYLES = %w[standard short narrow].freeze
ITEM_SETS = [[], %w[A], %w[A B], %w[A B C], %w[A B C D]].freeze

cases = []
LOCALES.each do |locale|
  CONJS.each do |conj|
    STYLES.each do |style|
      ITEM_SETS.each do |items|
        want = Rhoella::Cldr.list(items, locale: locale, conj: conj, style: style)
        cases << {
          "kind" => "list", "locale" => locale, "conj" => conj,
          "style" => style, "items" => items, "want" => want,
        }
      end
    end
  end
end

File.write(
  ARGV.fetch(0, "list-styles-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "list-styles oracle: #{cases.length} cases"
