# frozen_string_literal: true

# The date-intervals-oracle generator: the reference's date interval
# surface, as the byte-exact expectations the Rust, TypeScript and
# Python legs assert against (each vendor's tests/cldr-data/
# date-intervals-oracle.json — the date-formats-oracle pattern,
# rhoella/rhoella#166). The cases pin:
#
#   * the skeleton greatest-difference maps ("yMMMd" → {"d": "MMM d – d,
#     y", …}) and the lookup misses (an unknown skeleton, a locale the
#     package lacks);
#   * the composed patterns (skeleton × greatest difference) and the
#     fallback composition (a difference the skeleton lacks resolves to
#     the locale's intervalFormatFallback);
#   * the intervalFormatFallback templates across the script set;
#   * the subtag-ladder fallback (nil for a locale the package lacks).
#
# The quiet-lookup law is the oracle: every miss is a nil row, never an
# error row — locateness is quiet, vocabulary is loud.
#
#   ruby tools/date_intervals_oracle.rb /tmp/date-intervals-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# One locale per script family plus `no`, whose subtag ladder resolves
# to nothing (the package carries nb; the nil rows pin that law).
LOCALES = %w[
  en-US en en-AU fr fr-CA de es it pt ja ko zh zh-Hant ru ar he th
  no
].freeze
DIFFS = %w[y M d H m a].freeze
PROBE_SKELETONS = %w[yM yMd yMMMd yMMMEd yMMMM GyMMM Md M Hm hm Hms Gy d].freeze

def oracle_case(kind, locale, wanted, extra)
  { "kind" => kind, "locale" => locale, "want" => wanted }.merge(extra)
end

cases = []
LOCALES.each do |locale|
  fallback = Rhoella::Cldr.interval_format_fallback(locale)
  cases << oracle_case("fallback", locale, fallback, {})

  PROBE_SKELETONS.each do |skeleton|
    want = Rhoella::Cldr.date_interval_patterns(locale, skeleton)
    cases << oracle_case("patterns", locale, want, "skeleton" => skeleton)

    DIFFS.each do |diff|
      want = Rhoella::Cldr.date_interval_pattern(locale, skeleton, diff)
      cases << oracle_case("pattern", locale, want, "skeleton" => skeleton, "diff" => diff)
    end
  end

  # An unknown skeleton is a lookup miss on every accessor.
  cases << oracle_case("patterns", locale, nil, "skeleton" => "nosuch")
  cases << oracle_case("pattern", locale, nil, "skeleton" => "nosuch", "diff" => "d")
end

File.write(
  ARGV.fetch(0, "date-intervals-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "date-intervals oracle: #{cases.length} cases"
