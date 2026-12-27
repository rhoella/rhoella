# frozen_string_literal: true

# The official MessageFormat 2 conformance score (rhoella/rhoella#397,
# #405): unicode-org/message-format-wg's test suite (test/tests/*.json)
# run through Rhoella.mf2_format and Rhoella.mf2_format_parts — every
# case, with the suite's assertions applied as written: `exp` (the
# formatted string), `expParts` (the structured parts), `expErrors`
# (the errors emitted, in order — and none when absent or empty).
# The suite's test-only functions (:test:function, :test:select,
# :test:format — test/README.md) live here, not in the library.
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

require "digest"
require "fileutils"
require "json"
require "net/http"
require "time"
require "tmpdir"
require "uri"

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

# The number and date functions read the sealed package: the vendored
# fixture (the oracle tools' convention).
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

# ---- the suite's test-only functions (test/README.md) ---------------------

# The resolved value of :test:function / :test:select / :test:format:
# the numeric Input plus DecimalPlaces / FailsFormat / FailsSelect.
class TestValue < Rhoella::MF2::Value
  attr_reader :input, :decimal_places, :fails_format, :fails_select

  def initialize(input, decimal_places, fails_format, fails_select, formattable:, selectable:)
    super()
    @input = input
    @decimal_places = decimal_places
    @fails_format = fails_format
    @fails_select = fails_select
    @formattable = formattable
    @selectable = selectable
  end

  def type
    :test
  end

  # Used as an option value, the resolved value is the Input value.
  def unwrap
    @input
  end

  def direction
    :ltr
  end

  def selectable?
    @selectable && !@fails_select
  end

  def match?(key, _ev)
    return false unless @input == 1

    key == "1" || (@decimal_places == 1 && key == "1.0")
  end

  def better_than?(k1, _k2, _ev)
    k1 == "1.0"
  end

  def to_s(_locale = nil)
    if @fails_format
      raise Rhoella::MF2::FormatError.new("bad-option", "the test function fails to format")
    end

    unless @formattable
      raise Rhoella::MF2::FormatError.new("not-formattable", ":test:select cannot be formatted")
    end

    sign = @input.negative? ? "-" : ""
    abs = @input.abs
    int = abs.floor
    text = "#{sign}#{int}"
    if @decimal_places == 1
      text = "#{text}.#{((abs - int) * 10).floor}"
    end
    text
  end

  def parts(locale = nil)
    [{ type: "test", value: to_s(locale) }]
  end
end

# The :test:function handler: resolves its operand and options into a
# TestValue per test/README.md.
class TestFunction
  def initialize(name)
    @name = name
  end

  def resolve(operand, options, ctx)
    input = nil
    decimal_places = 0
    fails_format = false
    fails_select = false

    case operand
    when TestValue
      input = operand.input
      decimal_places = operand.decimal_places
      fails_format = operand.fails_format
      fails_select = operand.fails_select
    when Rhoella::MF2::NumberValue
      input = operand.unwrap
    when Rhoella::MF2::StringValue
      input = Rhoella::MF2.parse_decimal(operand.value)
    when Rhoella::MF2::UnknownValue
      raw = operand.unwrap
      input = raw.is_a?(Numeric) ? Rhoella::MF2.rational_from(raw) : nil
    end

    if input.nil?
      ctx.emit("bad-operand", "the test function requires a numeric operand")
      return ctx.fallback
    end

    if (ropt = options["decimalPlaces"])
      v =
        case ropt.value
        when Integer then ropt.value
        when Rational then ropt.value.denominator == 1 ? ropt.value.to_i : nil
        when String then ropt.value.match?(/\A[01]\z/) ? ropt.value.to_i : nil
        end
      if v == 0 || v == 1
        decimal_places = v
      else
        ctx.emit("bad-option", "invalid decimalPlaces #{ropt.value.inspect}")
        return ctx.fallback
      end
    end

    if (ropt = options["fails"])
      case ropt.value.to_s
      when "always"
        fails_format = true
        fails_select = true
      when "format" then fails_format = true
      when "select" then fails_select = true
      when "never" then nil
      else
        ctx.emit("bad-option", "invalid fails #{ropt.value.inspect}")
      end
    end

    TestValue.new(input, decimal_places, fails_format, fails_select,
                  formattable: @name != "test:select", selectable: @name != "test:format")
  end
end

TEST_FUNCTIONS = {
  "test:function" => TestFunction.new("test:function"),
  "test:select" => TestFunction.new("test:select"),
  "test:format" => TestFunction.new("test:format")
}.freeze

# ---- running --------------------------------------------------------------

# The suite is VENDORED (rhoella/rhoella#411): testsuite/mf2/ carries the 16
# files at SUITE_COMMIT with a manifest.json recording the commit and each
# file's sha256 — the single source of truth the four legs share. Every read
# is seal-verified against that manifest. RHOELLA_MF2_SUITE_DIR overrides the
# directory (moving SUITE_COMMIT forward is: re-vendor with
# tools/vendor_mf2_suite.rb, then re-run).
def vendored_dir
  File.expand_path("../testsuite/mf2", __dir__)
end

def suite_dir
  @suite_dir ||= ENV["RHOELLA_MF2_SUITE_DIR"] || vendored_dir
end

def vendored_manifest
  @vendored_manifest ||= begin
    path = File.join(vendored_dir, "manifest.json")
    File.exist?(path) ? JSON.parse(File.read(path)) : nil
  end
end

def fetch(file)
  path = File.join(suite_dir, file)
  raise "the vendored MF2 suite is missing #{file} (#{suite_dir}) — run tools/vendor_mf2_suite.rb" unless File.exist?(path)

  body = File.read(path)
  manifest = vendored_manifest
  if manifest && suite_dir == vendored_dir
    if manifest["commit"] != SUITE_COMMIT
      raise "testsuite/mf2/manifest.json is at #{manifest["commit"]}, expected #{SUITE_COMMIT} — re-vendor"
    end
    expected = manifest.dig("files", file, "sha256")
    raise "testsuite/mf2/manifest.json carries no seal for #{file}" unless expected
    actual = Digest::SHA256.hexdigest(body)
    raise "testsuite/mf2/#{file} does not match its manifest seal (#{actual} != #{expected})" unless actual == expected
  end
  body
end

# The suite's part comparison is a subset match on objects (an extra
# key or option in the actual part is allowed) and an exact-length,
# element-wise match on arrays.
def subset_match?(expected, actual)
  case expected
  when Hash
    return false unless actual.is_a?(Hash)

    expected.all? { |key, value| actual.key?(key) && subset_match?(value, actual[key]) }
  when Array
    expected.length == actual.length &&
      expected.zip(actual).all? { |e, a| subset_match?(e, a) }
  else
    expected == actual
  end
end

def run_case(test, defaults)
  src = test["src"]
  params = (test["params"] || []).to_h { |param| [param["name"], param["value"]] }
  locale = test["locale"] || defaults["locale"] || "en-US"
  isolation = (test["bidiIsolation"] || defaults["bidiIsolation"] || "default").to_sym
  exp_errors = test.key?("expErrors") ? test["expErrors"] : defaults["expErrors"]
  expected_errors = (exp_errors || []).map { |e| e["type"] }

  result = { src: src, description: test["description"], assertions: {}, failures: [] }

  errors = []
  out = nil
  parts = nil
  parse_error = nil
  begin
    out = Rhoella.mf2_format(src, params, locale: locale, functions: TEST_FUNCTIONS,
                             errors: errors, bidi_isolation: isolation)
  rescue Rhoella::MF2::DataModelError => e
    parse_error = e.type
  rescue Rhoella::MF2::SyntaxError
    parse_error = "syntax-error"
  end
  emitted = parse_error ? [parse_error] : errors.map(&:type)

  # The error assertion: the emitted errors in order, and none when the
  # suite expects none.
  result[:assertions][:errors] = emitted == expected_errors
  unless result[:assertions][:errors]
    result[:failures] << { assertion: "errors", expected: expected_errors, actual: emitted }
  end

  if test.key?("exp")
    result[:assertions][:string] = parse_error.nil? && out == test["exp"]
    unless result[:assertions][:string]
      result[:failures] << { assertion: "string", expected: test["exp"],
                             actual: parse_error ? "raise #{parse_error}" : out }
    end
  end

  if test.key?("expParts")
    if parse_error.nil?
      parts_errors = []
      begin
        parts = Rhoella.mf2_format_parts(src, params, locale: locale, functions: TEST_FUNCTIONS,
                                         errors: parts_errors, bidi_isolation: isolation)
      rescue Rhoella::MF2::Error => e
        result[:failures] << { assertion: "parts", expected: test["expParts"], actual: "raise #{e.class}" }
      end
      if parts
        result[:assertions][:parts] = subset_match?(test["expParts"], parts)
        unless result[:assertions][:parts]
          result[:failures] << { assertion: "parts", expected: test["expParts"], actual: parts }
        end
      else
        result[:assertions][:parts] = false
      end
    else
      result[:assertions][:parts] = false
      result[:failures] << { assertion: "parts", expected: test["expParts"], actual: "raise #{parse_error}" }
    end
  end

  result[:pass] = result[:failures].empty?
  result
end

report_path, json_path = ARGV

files = SUITE_FILES.map do |file|
  data = JSON.parse(fetch(file))
  defaults = data["defaultTestProperties"] || {}
  cases = data["tests"].map { |test| run_case(test, defaults) }
  { file: file, scenario: data["scenario"], cases: cases }
end

tally = lambda do |cases|
  strings = cases.select { |c| c[:assertions].key?(:string) }
  parts_cases = cases.select { |c| c[:assertions].key?(:parts) }
  {
    "total" => cases.size,
    "pass" => cases.count { |c| c[:pass] },
    "string cases" => strings.size,
    "string pass" => strings.count { |c| c[:assertions][:string] },
    "parts cases" => parts_cases.size,
    "parts pass" => parts_cases.count { |c| c[:assertions][:parts] },
    "error pass" => cases.count { |c| c[:assertions][:errors] }
  }
end

all = files.flat_map { |f| f[:cases] }
totals = tally.call(all)
failures = all.reject { |c| c[:pass] }

score = {
  "suite" => { "repo" => SUITE_REPO, "commit" => SUITE_COMMIT, "files" => SUITE_FILES.size,
               "tests" => totals["total"], "fetched_at" => Time.now.utc.iso8601 },
  "rhoella" => Rhoella::VERSION,
  "totals" => totals,
  "files" => files.map { |f| { "file" => f[:file], "scenario" => f[:scenario] }.merge(tally.call(f[:cases])) },
  "failures" => failures.map do |c|
    { "src" => c[:src], "description" => c[:description], "failures" => c[:failures] }
  end
}
File.write(json_path, JSON.pretty_generate(score)) if json_path

pct = ->(num, den) { den.zero? ? "—" : format("%.1f%%", 100.0 * num / den) }
lines = []
lines << "# MessageFormat 2 conformance — the official suite"
lines << ""
lines << "The Unicode MessageFormat 2 conformance suite ([#{SUITE_REPO}](https://github.com/#{SUITE_REPO})"
lines << "at commit `#{SUITE_COMMIT[0, 12]}` — #{SUITE_FILES.size} files, #{totals['total']} cases) run through"
lines << "`Rhoella.mf2_format` and `Rhoella.mf2_format_parts` on the Ruby reference engine, rhoella #{Rhoella::VERSION},"
lines << "#{score['suite']['fetched_at'][0, 10]}. Every case runs with the suite's own assertions: the formatted"
lines << "string (`exp`), the structured parts (`expParts`), and the emitted errors in order (`expErrors` — and"
lines << "none when the suite expects none). The suite's test-only functions (`:test:function`, `:test:select`,"
lines << "`:test:format`) are provided by the runner, not the library."
lines << ""
lines << "## The score"
lines << ""
lines << "| measure | cases |"
lines << "|---|---|"
lines << "| suite cases — pass | **#{totals['pass']} / #{totals['total']} (#{pct.call(totals['pass'], totals['total'])})** |"
lines << "| string assertions (`exp`) — pass | #{totals['string pass']} / #{totals['string cases']} |"
lines << "| parts assertions (`expParts`) — pass | #{totals['parts pass']} / #{totals['parts cases']} |"
lines << "| error assertions (`expErrors`, in order) — pass | #{totals['error pass']} / #{totals['total']} |"
lines << ""
lines << "## Per file"
lines << ""
lines << "| file | scenario | cases | pass | string pass | parts pass | error pass |"
lines << "|---|---|---|---|---|---|---|"
score["files"].each do |f|
  lines << "| `#{f['file']}` | #{f['scenario']} | #{f['total']} | #{f['pass']} | #{f['string pass']}/#{f['string cases']} | #{f['parts pass']}/#{f['parts cases']} | #{f['error pass']} |"
end
lines << ""
lines << "## The failures"
lines << ""
if failures.empty?
  lines << "None."
else
  lines << "#{failures.size} case#{failures.size == 1 ? '' : 's'} fail at least one assertion (the full detail, with"
  lines << "every failed assertion's expected and actual value, is in the JSON beside this report):"
  lines << ""
  failures.first(40).each do |c|
    first = c[:failures].first
    src = c[:src].gsub("`", "'")[0, 90]
    lines << "- `#{src}` — #{first[:assertion]}: expected `#{first[:expected].to_s[0, 60].inspect}`, " \
             "got `#{first[:actual].to_s[0, 60].inspect}`"
  end
  lines << "- ... and #{failures.size - 40} more" if failures.size > 40
end
lines << ""
lines << "## Reproduce"
lines << ""
lines << "```sh"
lines << "ruby tools/mf2_conformance.rb                      # rewrites docs/messageformat2-conformance.md"
lines << "ruby tools/mf2_conformance.rb /tmp/report.md /tmp/score.json   # the machine-readable score beside it"
lines << "```"
lines << ""
lines << "The suite is vendored at `testsuite/mf2/` (every read seal-verified against its `manifest.json`);"
lines << "`ruby tools/vendor_mf2_suite.rb` re-vendors at `SUITE_COMMIT` — a new suite commit is a new score."
lines << ""

FileUtils.mkdir_p(File.dirname(report_path || "docs/messageformat2-conformance.md"))
File.write(report_path || "docs/messageformat2-conformance.md", lines.join("\n"))
puts lines.join("\n")
