# frozen_string_literal: true

# The display-kinds-oracle generator (rhoella/rhoella#171): the
# reference's widened display_name surface — the setting vocabulary —
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's tests/fixtures display-kinds-oracle.json;
# the existing display-names-oracle.json keeps its 688 legacy rows). The
# cases pin:
#
#   * "name" rows: display_name(code, locale, kind:) across the five
#     kinds — language/script/territory (re-pinned as regression rows)
#     plus key ("calendar" → "Calendar") and type ("calendar@buddhist"
#     → "Buddhist Calendar");
#   * "code_pattern" rows: the locale's "Language: {0}" templates — the
#     {0} stays the host's to fill;
#   * the quiet lookups: an unknown code/key/value is a nil row.
#
# The loud error cases (an unknown kind) are assertions in each leg's
# test, not oracle rows — a row is an expected VALUE.
#
#   ruby tools/display_kinds_oracle.rb /tmp/display-kinds-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LOCALES = %w[
  en-US en en-AU fr de es it pt ja ko zh zh-Hant ru ar he th no
].freeze
KEYS = %w[calendar cf colCaseFirst colNumeric numbers timezone].freeze
TYPES = %w[
  calendar@buddhist calendar@gregorian calendar@iso8601
  colCaseFirst@upper colCaseFirst@lower
  numbers@arab numbers@latn
].freeze
PATTERN_KINDS = %w[language script territory].freeze

cases = []
LOCALES.each do |locale|
  KEYS.each do |key|
    cases << {
      "kind" => "name", "locale" => locale, "display_kind" => "key",
      "code" => key, "want" => Rhoella::Cldr.display_name(key, locale, kind: :key),
    }
  end
  TYPES.each do |compound|
    cases << {
      "kind" => "name", "locale" => locale, "display_kind" => "type",
      "code" => compound, "want" => Rhoella::Cldr.display_name(compound, locale, kind: :type),
    }
  end
  PATTERN_KINDS.each do |pk|
    cases << {
      "kind" => "code_pattern", "locale" => locale, "pattern_kind" => pk,
      "want" => Rhoella::Cldr.code_pattern(pk, locale),
    }
  end
  # Quiet lookups: an unknown key/value is a nil row.
  cases << {
    "kind" => "name", "locale" => locale, "display_kind" => "key",
    "code" => "nosuch", "want" => nil,
  }
  cases << {
    "kind" => "name", "locale" => locale, "display_kind" => "type",
    "code" => "calendar@nosuch", "want" => nil,
  }
end

File.write(
  ARGV.fetch(0, "display-kinds-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "display-kinds oracle: #{cases.length} cases"
