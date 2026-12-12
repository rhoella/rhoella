# frozen_string_literal: true

# The RBNF-oracle generator: the reference's ruleset discovery surface
# and the evaluator's reach per ruleset, as the byte-exact expectations
# the Rust, TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/rbnf-oracle.json — the units-oracle pattern). The
# cases pin:
#
#   * the discovery table per baked rbnf locale — the public rulesets
#     (single-% entries, prefix stripped; private %% rulesets stay out:
#     mid-word glue that renders nonsense on direct entry) and the
#     roles map (the citation cardinal/ordinal as bare names);
#   * a render row per public ruleset × integer sample, the value the
#     evaluator returns or, where the ruleset's syntax is beyond the
#     documented subset, the UnsupportedRuleError class.
#
# The loud cases (a locale the package lacks, a fractional number) are
# assertions in each leg's test, not oracle rows.
#
#   ruby tools/rbnf_oracle.rb /tmp/rbnf-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

manifest = JSON.parse(File.read(File.expand_path("../vendor/cldr/manifest.json", __dir__)))
locales = manifest["artifacts"].keys
                              .grep(/\Arbnf\/(.+)\.json\z/) { Regexp.last_match(1) }
NUMBERS = [0, 1, 2, 3, 5, 11, 21, 42, 100, 1000, -3].freeze

cases = []
locales.sort.each do |locale|
  table = Rhoella::Cldr.rbnf_rulesets(locale)
  cases << { "kind" => "rulesets", "locale" => locale, "want" => table["rulesets"] }
  cases << { "kind" => "roles", "locale" => locale, "want" => table["roles"] }
  table["rulesets"].each do |name|
    surface = name.include?("ordinal") ? :ordinal : :spellout
    NUMBERS.each do |number|
      row = { "kind" => "render", "locale" => locale, "ruleset" => name, "n" => number }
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
  ARGV.fetch(0, "rbnf-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "rbnf oracle: #{cases.length} cases over #{locales.length} locales"
