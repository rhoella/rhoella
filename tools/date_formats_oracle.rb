# frozen_string_literal: true

# The date-formats-oracle generator: the reference's date/time pattern
# surface, as the byte-exact expectations the Rust, TypeScript and
# Python legs assert against (each vendor's tests/cldr-data/
# date-formats-oracle.json — the units-oracle pattern). The cases pin:
#
#   * the twelve standard patterns per locale — date / time / datetime
#     × full / long / medium / short (a datetime pattern composes date
#     and time through {1}/{0}, which stay the host's to fill);
#   * the availableFormats skeleton lookups ("yMd" → "M/d/y");
#   * the subtag-ladder fallback (nil for a locale the package lacks).
#
# The loud error cases (an unknown kind or width) are assertions in
# each leg's test, not oracle rows — a row is an expected VALUE.
#
#   ruby tools/date_formats_oracle.rb /tmp/date-formats-oracle.json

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
KINDS = %w[date time datetime].freeze
WIDTHS = %w[full long medium short].freeze
SKELETONS = %w[yMd yMMMd yMMMMd yMMMEd Eh EH hms Hms GyMMM yQ yM d E].freeze

def oracle_case(kind, locale, wanted, extra)
  { "kind" => kind, "locale" => locale, "want" => wanted }.merge(extra)
end

cases = []
LOCALES.each do |locale|
  KINDS.each do |date_kind|
    WIDTHS.each do |width|
      want = Rhoella::Cldr.date_pattern(locale, kind: date_kind, format: width)
      cases << oracle_case("pattern", locale, want, "date_kind" => date_kind, "width" => width)
    end
  end
  SKELETONS.each do |skeleton|
    want = Rhoella::Cldr.date_skeleton(locale, skeleton)
    cases << oracle_case("skeleton", locale, want, "skeleton" => skeleton)
  end
end

File.write(
  ARGV.fetch(0, "date-formats-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "date-formats oracle: #{cases.length} cases"
