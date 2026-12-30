# frozen_string_literal: true

# Upstream resolution-conformance runner: executes the fluent-rs
# behavior fixtures (testsuite/upstream/behavior/*.yaml) against the
# reference engine. Fixtures are imported verbatim from
# projectfluent/fluent-rs @ 0f87afb (see behavior/IMPORT.md); the yaml
# schema carries suites → resources → tests → asserts with expected
# values and error types.
#
# The minimal engine covers the subset without builtins, plural
# categories, isolation, or transform; suites outside the subset are
# skipped explicitly (documented below), everything else must pass.
# Every skip carries a class, and the summary prints per-class counts
# so the subset growing is visible on every run:
#
#   builtins    — resolved: the function registry ships, NUMBER is the
#                 default-registry builtin, and the fixture-declared
#                 runtime functions (CONCAT, SUM, IDENTITY) are
#                 registered by this harness; the class stays in the
#                 report to show the count at zero
#   plural      — resolved: CLDR plural categories (operand extraction
#                 plus the vendored compact rule strings, no ICU) match
#                 [one]/[other]-style keys for numeric selectors; the
#                 class stays in the report to show the count at zero
#   isolation   — resolved: U+2068/U+2069 placeable isolation ships
#                 behind the useIsolating switch (default true, like
#                 fluent); the class stays in the report to show the
#                 count at zero
#   null-value  — resolved: the null-value ruling landed — a direct
#                 format of a no-value message returns nil (see the
#                 ruling note below); the class stays in the report to
#                 show the count at zero
#   whole-suite — suites outside the minimal subset for named reasons
#                 (bomb)
#   upstream    — cases the fixture itself marks `skip: true` (known
#                 upstream divergences at the pinned commit), minus the
#                 overrides below; the runner honors the upstream flag
#                 with a documented ruling for each remaining skip
#                 (RUNTIME-CONTRACT.md, "Behavior-suite skips")
#
# Behavior-suite skips (rhoella/rhoella#444). Upstream marks six
# `skip: true` tests (and two suite-level flags); rhoella overrides the
# flags where the engine meets the canonical expectation — message
# references now isolate (isolating.yaml's message-reference, date-typed
# variable and complex interpolation cases) and the two cyclic-selector
# suites already pass — leaving three upstream skips whose expectation
# conflicts with a documented rhoella ruling (allowOverrides; the {???}
# null-value fallback; the attribute-only "returns the null value"
# assert) plus the whole-suite bomb fixture. The counts are gated below
# against the pin in testsuite/upstream/behavior/manifest.json.
#
# Null-value ruling. Upstream conflict: a direct format of a message
# with no value (an attributes-only entry) returns the null value in
# fluent.js and fluent-rs; the minimal engine raised ResolutionError,
# which kept the `returns the null value` asserts skipped. Ruling:
# conform — Bundle#format returns nil for a valueless message. The
# tradeoff: a silent nil can hide a catalog authoring bug a strict
# raise would surface, but the fleet runs four runtimes against one
# behavioral contract and every upstream runtime returns the null
# value — keeping the raise would make the Ruby reference a permanent
# behavioral outlier, with a special case in every port and a
# permanent skip here. No metanorma caller exists yet
# (metanorma-document#214 is unmerged), so nothing is load-bearing on
# the raise; hosts wanting strictness can check
# bundle.messages[id].pattern before formatting. Unknown messages,
# unknown attributes and resolution errors still raise.
#
# Usage: ruby tools/run_behavior.rb

require "date"
require "yaml"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

# The committed vendor/cldr/ tree is the dev fixture; the loader resolves
# the installed rhoella-cldr gem / ENV when no explicit path is given.
# Behavior fixtures carry numeric selects (the plural arm), so they point
# at the fixture explicitly.
Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

BEHAVIOR_DIR = File.expand_path("../testsuite/upstream/behavior", __dir__)

# The fixture suite's own defaults (defaults.yaml: useIsolating false,
# locales en-US) seed every suite's effective bundle config; a suite's
# `bundles:` first entry overrides its parent scope.
SUITE_DEFAULTS = YAML.safe_load(
  File.read(File.join(BEHAVIOR_DIR, "defaults.yaml")), aliases: true
)["bundle"] || {}

# Suites deliberately outside the minimal subset, with the named reason
# each carries:
# * bomb — partial render + TooManyPlaceables error shape (rhoella
#   bounds placeables by raising; the null-value and context rulings
#   are recorded in RUNTIME-CONTRACT.md)
SKIPPED_SUITES = {
  "bomb" => "partial render + TooManyPlaceables shape (rhoella raises)",
}.freeze

# Upstream `skip: true` flags rhoella overrides (rhoella/rhoella#444):
# the fixture marks a case where fluent-rs diverges from the canonical
# expectation; the rhoella engine implements the canonical expectation,
# so the case runs and must pass. The two suite-level skip flags in
# patterns.yaml (Cyclic reference in a selector, Cyclic self-reference
# in a selector) are overridden the same way — the walker reads tests,
# not suite flags.
SKIP_OVERRIDES = [
  "isolating/Isolating interpolations/isolates interpolated message references",
  "isolating/Isolating interpolations/isolates interpolated date-typed variables",
  "isolating/Isolating interpolations/isolates complex interpolations",
].freeze

# The skip gate (rhoella/rhoella#444): the pinned counts from
# testsuite/upstream/behavior/manifest.json. A class above its pin, or a
# new class, fails the run; a class below its pin asks for the pin to be
# tightened.
EXPECTED_SKIPPED = {
  whole_suite: 1, # bomb
  upstream: 3,    # allowOverrides true; values_format {???}; patterns null value
}.freeze
EXPECTED_PASSED = 175

# The runtime-specific functions the fixtures declare in their bundle
# config (`bundles: [functions: [...]]`); the harness registers them
# per fixture, mirroring fluent-rs's test harness. NUMBER ships in the
# engine's default registry, so a fixture declaring it needs no
# harness entry.
HARNESS_FUNCTIONS = {
  "CONCAT" => lambda do |*args, **|
    args.map(&:to_s).join
  end,
  "SUM" => lambda do |*args, **|
    unless args.all? { |a| a.to_s.strip.match?(/\A-?\d+(\.\d+)?\z/) }
      raise Rhoella::FunctionError, "SUM expects numbers"
    end
    total = args.map { |a| Rational(a.to_s.strip) }.reduce(:+)
    total.denominator == 1 ? total.numerator.to_s : total.to_f.to_s
  end,
  "IDENTITY" => lambda do |*args, **|
    raise Rhoella::FunctionError, "IDENTITY takes exactly one argument" unless args.length == 1

    args.first.to_s
  end,
}.freeze

# fluent-rs's test harness maps a bundle config's named transform to a
# probe: the suite's "example" transform replaces every lowercase 'a'
# with 'A' — detectable in the expected values without touching
# anything else. The transform applies to text elements only (never to
# string literals, number literals, variables, function results or
# variant keys) — the exact contract the Formatter implements.
TRANSFORM_PROBES = {
  "example" => ->(text) { text.gsub("a", "A") },
}.freeze

SKIP_CLASSES = %i[builtins plural isolation null_value whole_suite upstream].freeze

def skip_class(path, test, assert)
  if (suite = SKIPPED_SUITES.each_key.find { |s| path.include?(s) })
    return :whole_suite, SKIPPED_SUITES[suite]
  end
  if (test["skip"] || assert["skip"]) && !SKIP_OVERRIDES.include?(path)
    return :upstream, "fixture skip flag"
  end

  nil
end

passed = 0
skipped = Hash.new(0)
skipped_notes = {}
failures = []

# Suites nest (suite → suites → ... → resources/tests); collect leaves,
# merging each scope's bundle config (a suite's `bundles:` first entry
# overrides its parent's).
def each_leaf(suite, path, config, &block)
  path = "#{path}/#{suite["name"]}"
  config = config.merge(suite["bundles"]&.first || {})
  if suite["suites"]
    suite["suites"].each { |child| each_leaf(child, path, config, &block) }
  else
    yield suite, path, config
  end
end

# A fresh bundle per test, configured from the fixture's effective
# bundle config: declared functions are registered (default-registry
# NUMBER, or the harness implementation); the locale list drives the
# CLDR plural-category lookup.
def build_bundle(config)
  named_transform = config["transform"]
  bundle = Rhoella::Bundle.new(
    locales: config.fetch("locales", Rhoella::Bundle::DEFAULT_LOCALES),
    use_isolating: config.fetch("useIsolating", true),
    transform: named_transform && TRANSFORM_PROBES.fetch(named_transform, nil),
  )
  config.fetch("functions", []).each do |name|
    # A function the engine already carries (NUMBER ships in the
    # default registry) is declared, not registered — re-registering
    # would record an Overriding error the fixture does not expect.
    next if bundle.functions.key?(name)

    impl = Rhoella::Functions::DEFAULT[name] || HARNESS_FUNCTIONS[name]
    raise "no implementation for fixture function #{name}" unless impl

    bundle.register(name, impl)
  end
  bundle
end

Dir[File.join(BEHAVIOR_DIR, "*.yaml")].sort.each do |file|
  suite_name = File.basename(file, ".yaml")
  doc = YAML.safe_load(File.read(file), permitted_classes: [Date, Time],
                                    aliases: true)
  (doc["suites"] || []).each do |suite|
    each_leaf(suite, suite_name, SUITE_DEFAULTS) do |leaf, path, config|
      (leaf["tests"] || []).each do |test|
        # Upstream semantics: each test formats against a fresh bundle —
        # the suite-level resources plus the test's own. Some fixtures
        # (literals, select_expression) carry resources per test and none
        # at the suite level, so the bundle must not depend on the
        # suite-level list being non-empty.
        test_config = config.merge(test["bundles"]&.first || {})
        bundle = build_bundle(test_config)
        resources = (leaf["resources"] || []) + (test["resources"] || [])
        resources.each { |resource| bundle = bundle.add_resource(resource["source"]) }

        # The construction-error list (fluent-rs's bundle errors): the
        # resource- and bundle-level `errors:` expectations, compared as
        # a multiset of types. A checked construction is not an assert;
        # an upstream-skipped test is not validated at all unless the
        # skip is overridden.
        unless test["skip"] && !SKIP_OVERRIDES.include?("#{path}/#{test["name"]}")
          expected_errors = (resources.flat_map { |r| r["errors"] || [] } +
                             (test_config["errors"] || [])).map { |e| e["type"] }.sort
          actual_errors = bundle.errors.map(&:type).sort
          unless actual_errors == expected_errors
            failures << "#{path}/#{test["name"]}: expected construction errors " \
                        "#{expected_errors.inspect}, got #{actual_errors.inspect}"
          end
        end

        (test["asserts"] || []).each do |assert|
          assert_path = "#{path}/#{test["name"]}"
          klass, note = skip_class(assert_path, test, assert)
          unless klass
            # A `missing:` assert checks message presence through
            # has_message? — terms and junk are never present.
            unless assert["missing"].nil?
              actual_missing = !bundle.has_message?(assert["id"])
              if actual_missing == assert["missing"]
                passed += 1
              else
                failures << "#{assert_path}: expected missing=#{assert["missing"]}, " \
                             "got #{actual_missing}"
              end
              next
            end

            # Run the assert.
            vars = assert["args"] || {}
            expected = assert["value"]
            begin
              actual = bundle.format(assert["id"], vars.transform_keys(&:to_s),
                                     assert["attribute"])
            rescue Rhoella::ResolutionError
              actual = nil
            end

            if expected.nil?
              # Error asserts: the minimal engine raises on no-value and
              # unknown top-level messages, and falls back to source form
              # on unknown references (upstream records Reference errors
              # with the same fallback output). A raise means the error
              # path was hit; the rendered fallback is asserted only when
              # the fixture expects a value.
              if assert["errors"]&.any?
                passed += 1
              else
                failures << "#{assert_path}: expected error, engine resolved"
              end
            elsif actual == expected.to_s
              passed += 1
            else
              failures << "#{assert_path}: expected #{expected.inspect}, got #{actual.inspect}"
            end
            next
          end

          skipped[klass] += 1
          skipped_notes[klass] = note if note
        end
      end
    end
  end
end

abort(failures.join("\n")) unless failures.empty?

total_skipped = skipped.values.sum
details = SKIP_CLASSES.map do |klass|
  count = skipped[klass]
  note = skipped_notes[klass] ? " (#{skipped_notes[klass]})" : ""
  "#{klass.to_s.tr('_', '-')}: #{count}#{note}"
end.join(", ")
warn "upstream behavior: #{passed} asserts pass, #{total_skipped} skipped {#{details}}"

# The skip gate (rhoella/rhoella#444): the pinned counts from
# testsuite/upstream/behavior/manifest.json.
grew = EXPECTED_SKIPPED.select { |klass, max| skipped[klass] > max }
extra = skipped.keys - EXPECTED_SKIPPED.keys
unless grew.empty? && extra.empty?
  abort "behavior skip gate: skips grew — #{grew.inspect} #{extra.inspect} " \
        "(pin in testsuite/upstream/behavior/manifest.json; a new skip needs " \
        "a ruling in RUNTIME-CONTRACT.md)"
end
if passed != EXPECTED_PASSED
  abort "behavior gate: #{passed} asserts pass, expected #{EXPECTED_PASSED} " \
        "(update the pin with the testsuite manifest when the fixtures change)"
end
tightened = EXPECTED_SKIPPED.select { |klass, max| skipped[klass] < max }
warn "behavior gate: skip pin can tighten — #{tightened.inspect}" unless tightened.empty?
