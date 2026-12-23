# frozen_string_literal: true

# The runtime-collation-options oracle (rhoella/rhoella#270): the
# option sets — strength levels, case level, case-first, numeric digit
# ordering, ignore-punctuation — over a fixed string corpus, plus the
# collation-search vectors. The oracle is GENERATED from the Ruby
# reference; the ICU gate (Node's Intl.Collator via
# tools/collation_options_oracle_icu.mjs) must agree: a strict
# disagreement or a lost distinction fails, a finer distinction is
# reported (the gate's rules, as in collation_gate_tailored.rb).
#
#   ruby tools/collation_options_oracle.rb [OUT | testsuite/fuzz/collation-options-oracle.json]

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
require "open3"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Collation.data_path = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

LOCALE = "en"
ICU_SCRIPT = File.expand_path("collation_options_oracle_icu.mjs", __dir__)

STRINGS = [
  "a", "A", "b", "B", "á", "Á", "ä", "Ä", "å", "Å", "é", "É", "e", "E",
  "a-b", "ab", "a b", "a.b", "a,b", "a!b", "a?b", "a_b", "abc",
  "2", "10", "02", "002", "1", "0", "9", "007", "7", "a2", "a10", "a02",
  "2a", "2b", "10a", "1a", "resume", "résumé", "Resume", "RESUMÉ",
  "straße", "strasse", "Strasse", "O", "Ö", "o", "ö", "MA", "ma", "Ma",
  "é2", "e2", "e10"
].freeze

# [name, our options, the ICU Intl.Collator equivalent]
CASES = [
  ["variant", {}, {}],
  ["primary", { "strength" => "primary" }, { "sensitivity" => "base" }],
  ["secondary", { "strength" => "secondary" }, { "sensitivity" => "accent" }],
  ["case", { "strength" => "primary", "case_level" => true }, { "sensitivity" => "case" }],
  ["case-secondary", { "strength" => "secondary", "case_level" => true }, { "sensitivity" => "accent" }],
  ["numeric", { "numeric" => true }, { "numeric" => true }],
  ["ignore-punctuation", { "ignore_punctuation" => true }, { "ignorePunctuation" => true }],
  ["case-first-upper", { "case_first" => "upper" }, { "caseFirst" => "upper" }],
  ["primary-numeric", { "strength" => "primary", "numeric" => true }, { "sensitivity" => "base", "numeric" => true }],
  ["primary-ignore-punctuation", { "strength" => "primary", "ignore_punctuation" => true },
   { "sensitivity" => "base", "ignorePunctuation" => true }],
  ["numeric-ignore-punctuation", { "numeric" => true, "ignore_punctuation" => true },
   { "numeric" => true, "ignorePunctuation" => true }],
  ["case-case-first-upper", { "strength" => "primary", "case_level" => true, "case_first" => "upper" },
   { "sensitivity" => "case", "caseFirst" => "upper" }]
].freeze

# [name, haystack, needle, options, want (nil = no match)]
SEARCH_CASES = [
  ["search-default-case-sensitive", "Hello World", "world", {}, nil],
  ["search-primary-case-insensitive", "Hello World", "world", { "strength" => "primary" }, [6, 11]],
  ["search-default-punct", "a-b ab", "ab", {}, [4, 6]],
  ["search-ignore-punctuation", "a-b ab", "ab", { "ignore_punctuation" => true }, [0, 3]],
  ["search-numeric-ten", "x2 y10 z1", "10", { "numeric" => true }, [4, 6]],
  ["search-numeric-two", "x2 y10 z1", "2", { "numeric" => true }, [1, 2]],
  ["search-numeric-leading-zero", "x2 y10 z1", "02", { "numeric" => true }, [1, 2]],
  ["search-case-level-upper", "HELLO world", "hello",
   { "strength" => "primary", "case_level" => true }, nil],
  ["search-primary-caps", "HELLO world", "hello", { "strength" => "primary" }, [0, 5]],
  ["search-accent-primary", "café", "cafe", { "strength" => "primary" }, [0, 4]],
  ["search-accent-default", "café", "cafe", {}, nil],
  ["search-astral-offsets", "a日本b", "日本", {}, [1, 3]],
  ["search-empty-needle", "test", "", {}, nil],
  ["search-first-of-many", "aaa", "a", {}, [0, 1]],
  ["search-absent", "hello", "xyz", {}, nil],
  ["search-ignore-punctuation-case", "A-B", "ab",
   { "ignore_punctuation" => true, "strength" => "primary" }, [0, 3]]
].freeze

def ruby_opts(options)
  {}.tap do |h|
    h[:strength] = options["strength"].to_sym if options["strength"]
    h[:case_first] = options["case_first"] if options["case_first"]
    h[:case_level] = options["case_level"] if options.key?("case_level")
    h[:numeric] = options["numeric"] if options.key?("numeric")
    h[:ignore_punctuation] = options["ignore_punctuation"] if options.key?("ignore_punctuation")
  end
end

def sign(value)
  value.negative? ? "-" : value.positive? ? "+" : "0"
end

pairs = STRINGS.combination(2).to_a

cases = CASES.map do |name, options, icu|
  opts = ruby_opts(options)
  signs = pairs.map { |a, b| sign(Rhoella::Collation.compare(a, b, locale: LOCALE, **opts)) }.join
  { "name" => name, "options" => options, "icu" => icu, "signs" => signs }
end

# --- the ICU gate (skipped with COLLATION_ORACLE_NO_ICU — the fixture is
#     Ruby-generated; the gate is the authoring-time check) ----------------
gate_failures = 0
unless ENV["COLLATION_ORACLE_NO_ICU"]
  payload = { "cases" => CASES.map { |_n, _o, icu| { "locale" => LOCALE, "options" => icu, "pairs" => pairs } } }
  out, err, status = Open3.capture3("node", ICU_SCRIPT, stdin_data: JSON.generate(payload))
  abort "ICU oracle failed: #{err}" unless status.success?
  icu_signs = JSON.parse(out)

  cases.each_with_index do |c, ci|
    strict = lost = finer = 0
    c["signs"].chars.each_with_index do |ours, i|
      theirs = icu_signs[ci][i]
      next if ours == theirs

      if ours != "0" && theirs != "0"
        strict += 1
        warn "  STRICT #{c['name']}: #{pairs[i].inspect}: ours #{ours} icu #{theirs}" if strict <= 3
      elsif theirs != "0"
        lost += 1
        warn "  LOST #{c['name']}: #{pairs[i].inspect}: ours #{ours} icu #{theirs}" if lost <= 3
      else
        finer += 1
      end
    end
    gate_failures += strict + lost
    puts format("%-28s pairs=%d strict=%d lost=%d finer=%d", c["name"], pairs.size, strict, lost, finer)
  end
end

search = SEARCH_CASES.map do |name, haystack, needle, options, want|
  got = Rhoella::Collation.search(haystack, needle, locale: LOCALE, **ruby_opts(options))
  abort "#{name}: search gave #{got.inspect}, expected #{want.inspect}" unless got == want

  { "name" => name, "haystack" => haystack, "needle" => needle, "options" => options,
    "want" => want }
end

abort "the ICU gate failed (#{gate_failures})" unless gate_failures.zero?

out_path = ARGV[0] || File.expand_path("../testsuite/fuzz/collation-options-oracle.json", __dir__)
File.write(out_path, StableJson.pretty(
  {
    "generator" => "tools/collation_options_oracle.rb",
    "cldr_release" => Rhoella::Cldr.release,
    "locale" => LOCALE,
    "strings" => STRINGS,
    "cases" => cases,
    "search" => search
  }
) + "\n")
warn "collation options oracle: #{cases.length} option cases x #{pairs.size} pairs, " \
     "#{search.length} search vectors -> #{out_path}"
