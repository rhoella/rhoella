# frozen_string_literal: true

# The RBNF-fractions-oracle generator (rhoella/rhoella#170): the
# reference's fraction subset as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/rbnf-fractions-oracle.json). The cases pin:
#
#   * a render row per public ruleset × fractional sample, the value
#     the evaluator returns or, where the ruleset has no applicable
#     fraction rule (x.x / 0.x / x.0), the UnsupportedRuleError class.
#
#   ruby tools/rbnf_fractions_oracle.rb /tmp/rbnf-fractions-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

manifest = JSON.parse(File.read(File.expand_path("../vendor/cldr/manifest.json", __dir__)))
locales = manifest["artifacts"].keys
                              .grep(/\Arbnf\/(.+)\.json\z/) { Regexp.last_match(1) }
NUMBERS = ["1.5", "0.5", "3.25", "-2.5"].freeze

cases = []
locales.sort.each do |locale|
  table = Rhoella::Cldr.rbnf_rulesets(locale)
  table["rulesets"].each do |name|
    surface = name.include?("ordinal") ? :ordinal : :spellout
    NUMBERS.each do |number|
      row = { "kind" => "fraction", "locale" => locale, "ruleset" => name, "n" => number }
      begin
        row["want"] = if surface == :ordinal
                        Rhoella.ordinal(number, locale: locale, ruleset: name)
                      else
                        Rhoella.spellout(number, locale: locale, ruleset: name)
                      end
      rescue Rhoella::Rbnf::UnsupportedRuleError
        row["want"] = nil
        row["error"] = "UnsupportedRuleError"
      end
      cases << row
    end
  end
end

File.write(
  ARGV.fetch(0, "rbnf-fractions-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
errors = cases.count { |row| row["error"] }
warn "rbnf fractions oracle: #{cases.length} cases (#{errors} unsupported rows) over #{locales.length} locales"
