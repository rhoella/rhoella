# frozen_string_literal: true

# The official MessageFormat 2 conformance score (rhoella/rhoella#397):
# unicode-org/message-format-wg's test suite (test/tests/*.json) run through
# Rhoella.mf2_format — every case, with the parts the v1 core subset does
# not cover (.match selection, the ICU functions, bidi isolation, u-options,
# fallback part annotations) classified as out of scope rather than hidden.
# The report pins the suite commit so the score is reproducible.
#
#   ruby tools/mf2_conformance.rb                     # writes docs/messageformat2-conformance.md
#   ruby tools/mf2_conformance.rb /tmp/report.md      # ... elsewhere
#   ruby tools/mf2_conformance.rb /tmp/report.md /tmp/score.json
#
# The suite is fetched at SUITE_COMMIT into RHOELLA_MF2_SUITE_DIR (default:
# the tmpdir) and cached; nothing is vendored. The reference engine is the
# arbiter (RHOELLA_ENGINE=ruby), as for the vectors.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require "net/http"
require "time"
require "uri"

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

# The :number function reads the locale's number symbols from the sealed
# package: the vendored fixture (the oracle tools' convention).
fixture = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = fixture if File.directory?(fixture)

SUITE_REPO = "unicode-org/message-format-wg".freeze
SUITE_COMMIT = "f7de92a0593b2700e57bddc28233f17ea0876549".freeze
SUITE_FILES = %w[
  bidi.json data-model-errors.json fallback.json pattern-selection.json
  syntax-errors.json syntax.json u-options.json
  functions/currency.json functions/date.json functions/datetime.json
  functions/integer.json functions/number.json functions/offset.json
  functions/percent.json functions/string.json functions/time.json
].freeze

# The v1 core subset's function registry (docs/messageformat2.md).
MAPPED_FUNCTIONS = %w[number string spellout ordinal].freeze

def suite_dir
  @suite_dir ||= ENV["RHOELLA_MF2_SUITE_DIR"] || File.join(Dir.tmpdir, "rhoella-mf2-suite", SUITE_COMMIT[0, 12])
end

def fetch(file)
  path = File.join(suite_dir, file)
  return File.read(path) if File.exist?(path)

  FileUtils.mkdir_p(File.dirname(path))
  url = "https://raw.githubusercontent.com/#{SUITE_REPO}/#{SUITE_COMMIT}/test/tests/#{file}"
  response = Net::HTTP.get_response(URI(url))
  raise "cannot fetch #{url}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

  File.write(path, response.body)
  response.body
end

# Why a case is outside the v1 subset (nil when it is in scope). The v1
# grammar is a strict subset of the MF2 syntax (docs/messageformat2.md):
# markup placeables, attributes and unquoted literals are syntax it does
# not define, as are selection, the ICU functions, bidi isolation and the
# u-options — each named, so the distance to the standard is visible.
def out_of_scope(src, file, defaults)
  features = []
  features << ".match selection" if src.include?(".match")
  functions = src.scan(/:([a-z][a-z0-9-]*)/).flatten.uniq - MAPPED_FUNCTIONS
  features << "function calls beyond the mapped registry" unless functions.empty?
  features << "u-options" if src.match?(/:u:/) || file == "u-options.json"
  features << "bidi isolation" if file == "bidi.json" || defaults["bidiIsolation"].to_s != "none"
  features << "markup placeables" if src.match?(/\{\s*[#\/]/)
  features << "attributes" if src.match?(/@[A-Za-z]/)
  features << "unquoted literals" if unquoted_literal?(src)
  features.empty? ? nil : features.join(", ")
end

# A placeable that is a bare literal (MF2 lets any text be a literal: {a},
# {+}, {🥔}, ...) rather than one of the v1 forms: a variable ($),
# quoted literal (|), declaration (.) or a number literal (-?digits).
def unquoted_literal?(src)
  src.scan(/\{([^{}]*)\}/).flatten.any? do |inner|
    text = inner.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "")
    !text.empty? && !text.match?(/\A[$|.:]/) && !text.match?(/\A-?\d/)
  end
end

def run_case(test, defaults)
  src = test["src"]
  params = (test["params"] || []).to_h { |param| [param["name"], param["value"]] }
  locale = test["locale"] || defaults["locale"] || "en-US"
  [Rhoella.mf2_format(src, params, locale: locale), nil]
rescue StandardError => e
  [nil, e]
end

report_path, json_path = ARGV
require "fileutils"

files = SUITE_FILES.map do |file|
  data = JSON.parse(fetch(file))
  defaults = data["defaultTestProperties"] || {}
  cases = data["tests"].map do |test|
    exp_errors = test.key?("expErrors") ? test["expErrors"] : defaults["expErrors"]
    scope = out_of_scope(test["src"], file, defaults)
    output, error = run_case(test, defaults)
    verdict =
      if test["exp"]
        error.nil? && output == test["exp"] ? "pass" : "fail"
      elsif exp_errors && !exp_errors.empty?
        error.nil? ? "fail" : "pass"
      else
        "not evaluated"
      end
    {
      file: file, description: test["description"], src: test["src"], scope: scope,
      expects: test["exp"] ? "output" : (exp_errors && !exp_errors.empty? ? "error" : "parts"),
      expected: test["exp"], actual: output, error: error&.class&.name, message: error&.message,
      verdict: verdict
    }
  end
  { file: file, scenario: data["scenario"], cases: cases }
end

tally = lambda do |cases|
  {
    "total" => cases.size,
    "in scope" => cases.count { |c| c[:scope].nil? },
    "in scope pass" => cases.count { |c| c[:scope].nil? && c[:verdict] == "pass" },
    "out of scope" => cases.count { |c| !c[:scope].nil? },
    "out of scope pass" => cases.count { |c| !c[:scope].nil? && c[:verdict] == "pass" },
    "error cases" => cases.count { |c| c[:expects] == "error" },
    "error cases pass" => cases.count { |c| c[:expects] == "error" && c[:verdict] == "pass" },
    "not evaluated" => cases.count { |c| c[:verdict] == "not evaluated" }
  }
end

all = files.flat_map { |f| f[:cases] }
totals = tally.call(all)
scope_features = all.reject { |c| c[:scope].nil? }
                    .flat_map { |c| c[:scope].split(", ") }
                    .tally
                    .sort_by { |_, count| -count }
in_scope_failures = all.select { |c| c[:scope].nil? && c[:verdict] == "fail" }

score = {
  "suite" => { "repo" => SUITE_REPO, "commit" => SUITE_COMMIT, "files" => SUITE_FILES.size,
               "tests" => totals["total"], "fetched_at" => Time.now.utc.iso8601 },
  "rhoella" => Rhoella::VERSION,
  "totals" => totals,
  "out_of_scope_features" => scope_features.to_h,
  "files" => files.map { |f| { "file" => f[:file], "scenario" => f[:scenario] }.merge(tally.call(f[:cases])) },
  "in_scope_failures" => in_scope_failures.map do |c|
    { "file" => c[:file], "src" => c[:src], "expected" => c[:expected], "actual" => c[:actual],
      "error" => c[:error], "message" => c[:message] }
  end
}
File.write(json_path, JSON.pretty_generate(score)) if json_path

pct = ->(num, den) { den.zero? ? "—" : format("%.1f%%", 100.0 * num / den) }
lines = []
lines << "# MessageFormat 2 conformance — the official suite"
lines << ""
lines << "The Unicode MessageFormat 2 conformance suite ([#{SUITE_REPO}](https://github.com/#{SUITE_REPO})"
lines << "at commit `#{SUITE_COMMIT[0, 12]}` — #{SUITE_FILES.size} files, #{totals['total']} cases) run through"
lines << "`Rhoella.mf2_format` on the Ruby reference engine, rhoella #{Rhoella::VERSION}, #{score['suite']['fetched_at'][0, 10]}."
lines << "Rhoella's MF2 is the **v1 core subset** ([the scope decision](messageformat2.md)); every case is run, and the cases"
lines << "that use what the subset does not cover are classified **out of scope** rather than dropped, so the score is honest"
lines << "about both the distance to the standard and the distance to the subset's own contract."
lines << ""
lines << "## The score"
lines << ""
lines << "| measure | cases |"
lines << "|---|---|"
lines << "| suite cases | #{totals['total']} |"
lines << "| in scope for the v1 subset — pass | **#{totals['in scope pass']} / #{totals['in scope']} (#{pct.call(totals['in scope pass'], totals['in scope'])})** |"
lines << "| out of scope for the v1 subset (pass anyway) | #{totals['out of scope']} (#{totals['out of scope pass']}) |"
lines << "| error-behaviour cases (an error is the expected outcome) — pass | #{totals['error cases pass']} / #{totals['error cases']} |"
lines << "| not evaluated (fallback part annotations, `expParts`) | #{totals['not evaluated']} |"
lines << ""
lines << "## What is out of scope, by feature"
lines << ""
lines << "| feature (the subset does not cover it yet) | cases |"
lines << "|---|---|"
scope_features.each { |feature, count| lines << "| #{feature} | #{count} |" }
lines << ""
lines << "## Per file"
lines << ""
lines << "| file | scenario | cases | in scope | in scope pass | out of scope | error cases | error pass |"
lines << "|---|---|---|---|---|---|---|---|"
score["files"].each do |f|
  lines << "| `#{f['file']}` | #{f['scenario']} | #{f['total']} | #{f['in scope']} | #{f['in scope pass']} | #{f['out of scope']} | #{f['error cases']} | #{f['error cases pass']} |"
end
lines << ""
lines << "## The in-scope failures"
lines << ""
if in_scope_failures.empty?
  lines << "None."
else
  lines << "#{in_scope_failures.size} case#{in_scope_failures.size == 1 ? '' : 's'} inside the subset's contract do not pass — the subset's own bugs or"
  lines << "gaps, listed first (all #{in_scope_failures.size} in the JSON beside this report):"
  lines << ""
  in_scope_failures.first(25).each do |c|
    lines << "- `#{c[:file]}`: `#{c[:src].gsub('`', "'")[0, 100]}` — expected `#{c[:expected].to_s[0, 60].inspect}`; " \
             "#{c[:error] ? "raised #{c[:error].split('::').last}: #{c[:message].to_s[0, 80]}" : "got #{c[:actual].to_s[0, 60].inspect}"}`"
  end
end
lines << ""
lines << "## Reproduce"
lines << ""
lines << "```sh"
lines << "ruby tools/mf2_conformance.rb                      # rewrites docs/messageformat2-conformance.md"
lines << "ruby tools/mf2_conformance.rb /tmp/report.md /tmp/score.json   # the machine-readable score beside it"
lines << "```"
lines << ""
lines << "The suite is fetched at the pinned commit (override the cache with `RHOELLA_MF2_SUITE_DIR`);"
lines << "move `SUITE_COMMIT` forward deliberately and re-run — a new suite commit is a new score."
lines << ""

FileUtils.mkdir_p(File.dirname(report_path || "docs/messageformat2-conformance.md"))
File.write(report_path || "docs/messageformat2-conformance.md", lines.join("\n"))
puts lines.join("\n")
