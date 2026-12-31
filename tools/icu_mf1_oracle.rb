# frozen_string_literal: true

# The ICU MessageFormat 1 → MF2/FTL migration corpus (rhoella/rhoella#465):
#
#   ruby tools/icu_mf1_oracle.rb            # regenerate testsuite/fuzz/icu-mf1-corpus.json
#   ruby tools/icu_mf1_oracle.rb --check    # verify the committed corpus (CI gate)
#   ruby tools/icu_mf1_oracle.rb [OUT]
#
# Each case is an ICU MessageFormat 1 pattern with sample parameters.
# `expect.mf2` / `expect.ftl` are the strings the converted message
# formats to through Rhoella.mf2_format (bidi_isolation: none) and a
# Rhoella::Bundle (locales: [locale]); `losses` pins the loss categories
# the converter reports for the format. The conversion is checked
# against the ICU semantics with FormatJS `intl-messageformat` when a
# node + node_modules tree carrying it is available
# (INTL_MESSAGEFORMAT_DIR, or the sibling rhoella-rs four-way harness
# dir): every `oracle: "icu"` case's listed outputs (`icu_matches`,
# default both) must equal the FormatJS output after the whitespace
# normalization (CLDR 49.1 time patterns use U+202F before the day
# period where ICU 78/CLDR 48 uses U+0020). Cases marked
# `oracle: "rhoella"` are the RBNF spellout/ordinal functions (ICU's
# RuleBasedNumberFormat data; the expectation is rhoella's CLDR data);
# `oracle: "none"` are the deliberate loss cases (FormatJS rejects the
# construct too, or the MF2/FTL mapping is documented as fuzzy).
#
# Generated from the Ruby reference; the same fixture is replayed by
# spec/migrate_spec.rb.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require "open3"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

DEFAULT_OUT = File.expand_path("../testsuite/fuzz/icu-mf1-corpus.json", __dir__)

# name, icu, params, locale, oracle, icu_matches (nil = default both)
def c(name, icu, params, locale: "en-US", oracle: "icu", icu_matches: nil)
  { name: name, icu: icu, params: params, locale: locale, oracle: oracle, icu_matches: icu_matches }
end

DATE = "2026-12-31"
TIME = "2026-12-31T14:05:09"

CASES = [
  # ---- plain arguments, quoting ----------------------------------------
  c("plain/string", "Hello, {name}!", { "name" => "Ann" }),
  c("plain/positional", "{0} of {1}", { "0" => "alpha", "1" => "beta" }),
  c("plain/escaped-apostrophe", "It''s {name}''s turn", { "name" => "Ann" }),
  c("plain/quoted-argument", "'{name}' is literal, {name} is not", { "name" => "Ann" }),
  c("plain/quoted-braces", "'{' brace and '}' brace", {}),
  c("plain/literal-apostrophe", "don't panic, {name}", { "name" => "Ann" }),
  c("plain/hash-outside-plural", 'Issue #{n} of {total}', { "n" => 3, "total" => 5 }),
  c("plain/leading-whitespace", "  {name} padded", { "name" => "Ann" }),
  c("plain/trailing-whitespace", "{name} padded  ", { "name" => "Ann" }),
  c("plain/newline", "line one\nline two {name}", { "name" => "Ann" }),

  # ---- number ------------------------------------------------------------
  c("number/default", "{n, number}", { "n" => 1234.5 }),
  c("number/integer", "{n, number, integer}", { "n" => 3.7 }),
  c("number/percent", "{n, number, percent}", { "n" => 0.25 }),
  c("number/locale-de", "{n, number}", { "n" => 1234.5 }, locale: "de"),
  c("number/skeleton-currency", "{n, number, ::currency/USD}", { "n" => 1234.5 }),
  c("number/skeleton-fraction", "{n, number, ::.00}", { "n" => 3.5 }),
  c("number/skeleton-maxfraction", "{n, number, ::.##}", { "n" => 3.567 }),
  c("number/skeleton-combined", "{n, number, ::currency/EUR .00}", { "n" => 1234.5 },
    icu_matches: ["ftl"]),
  c("number/skeleton-compact", "{n, number, ::compact-short}", { "n" => 1500 },
    oracle: "none", icu_matches: ["ftl"]),
  c("number/currency-without-code", "{n, number, currency}", { "n" => 5 }, oracle: "none"),
  c("number/custom-pattern", "{n, number, #,##0.00}", { "n" => 3.5 }, oracle: "none"),
  c("number/unsupported-type", "{n, duration}", { "n" => 3 }, oracle: "none"),

  # ---- date / time -------------------------------------------------------
  c("date/medium", "{d, date, medium}", { "d" => DATE }),
  c("date/long", "{d, date, long}", { "d" => DATE }),
  c("date/full", "{d, date, full}", { "d" => DATE }, oracle: "none", icu_matches: ["ftl"]),
  c("date/short", "{d, date, short}", { "d" => DATE }, oracle: "none", icu_matches: ["ftl"]),
  c("date/default", "{d, date}", { "d" => DATE }),
  c("date/skeleton-yMMMEd", "{d, date, ::yMMMEd}", { "d" => DATE }),
  c("date/skeleton-yMd", "{d, date, ::yMd}", { "d" => DATE }),
  c("time/short", "{t, time, short}", { "t" => TIME }),
  c("time/medium", "{t, time, medium}", { "t" => TIME }),
  c("time/long", "{t, time, long}", { "t" => TIME }, oracle: "none", icu_matches: ["ftl"]),
  c("time/full", "{t, time, full}", { "t" => TIME }, oracle: "none", icu_matches: ["ftl"]),
  c("time/default", "{t, time}", { "t" => TIME }),
  c("time/skeleton-Hm", "{t, time, ::Hm}", { "t" => TIME }),

  # ---- plural ------------------------------------------------------------
  c("plural/one", "{count, plural, one {# item} other {# items}}", { "count" => 1 }),
  c("plural/other", "{count, plural, one {# item} other {# items}}", { "count" => 3 }),
  c("plural/exact-zero", "{count, plural, =0 {No items} one {# item} other {# items}}", { "count" => 0 }),
  c("plural/exact-one-wins", "{count, plural, =1 {Just one} one {# item} other {# items}}", { "count" => 1 }),
  c("plural/grouping-in-arm", "{count, plural, one {# item} other {# items}}", { "count" => 1234 }),
  c("plural/few-pl", "{n, plural, one {# plik} few {# pliki} many {# plików} other {# pliku}}",
    { "n" => 2 }, locale: "pl"),
  c("plural/many-pl", "{n, plural, one {# plik} few {# pliki} many {# plików} other {# pliku}}",
    { "n" => 5 }, locale: "pl"),
  c("plural/offset-zero", "{count, plural, offset:1 =0 {No one} one {# item for {name}} other {# items for {name}}}",
    { "count" => 0, "name" => "Ann" }, icu_matches: ["mf2"]),
  c("plural/offset-one", "{count, plural, offset:1 =0 {No one} one {# item for {name}} other {# items for {name}}}",
    { "count" => 1, "name" => "Ann" }, icu_matches: ["mf2"]),
  c("plural/offset-two", "{count, plural, offset:1 =0 {No one} one {# item for {name}} other {# items for {name}}}",
    { "count" => 2, "name" => "Ann" }, icu_matches: ["mf2"]),
  c("plural/arm-leading-whitespace", "{n, plural, one { one} other {many}}", { "n" => 1 }),
  c("plural/nested-plural-inner-hash", "{a, plural, one {{b, plural, other {# inner}}} other {# outer}}",
    { "a" => 1, "b" => 5 }),
  c("plural/nested-plural-outer-hash", "{a, plural, one {{b, plural, other {# inner}}} other {# outer}}",
    { "a" => 2, "b" => 5 }),

  # ---- selectordinal ------------------------------------------------------
  c("selectordinal/first", "{n, selectordinal, one {#st} two {#nd} few {#rd} other {#th}}",
    { "n" => 1 }, icu_matches: ["mf2"]),
  c("selectordinal/two", "{n, selectordinal, one {#st} two {#nd} few {#rd} other {#th}}",
    { "n" => 22 }, icu_matches: ["mf2"]),
  c("selectordinal/eleven", "{n, selectordinal, one {#st} two {#nd} few {#rd} other {#th}}",
    { "n" => 11 }, icu_matches: ["mf2"]),

  # ---- select & nesting ----------------------------------------------------
  c("select/basic", "{g, select, male {He} female {She} other {They}}", { "g" => "female" }),
  c("select/other", "{g, select, male {He} female {She} other {They}}", { "g" => "unknown" }),
  c("select/numeric-key", "{v, select, 0 {zero} 1 {one} other {other}}", { "v" => "0" }),
  c("select+plural/select-with-nested-plural",
    "{g, select, male {{n, plural, one {He has # item} other {He has # items}}} " \
    "other {{n, plural, one {They have # item} other {They have # items}}}}",
    { "g" => "male", "n" => 1 }),
  c("select+plural/plural-with-nested-select",
    "{n, plural, one {{g, select, male {He} other {They}} has one item} " \
    "other {{g, select, male {He} other {They}} has # items}}",
    { "n" => 3, "g" => "male" }),
  c("select/two-selects",
    "{a, select, x {A=a} other {A=o}} {b, select, y {B=b} other {B=o}}",
    { "a" => "x", "b" => "y" }),

  # ---- spellout / ordinal (RBNF; rhoella's CLDR data is the expectation) ----
  c("spellout", "{n, spellout}", { "n" => 42 }, oracle: "rhoella"),
  c("ordinal", "{n, ordinal}", { "n" => 22 }, oracle: "rhoella")
].freeze

def normalize_ws(text)
  text.to_s.gsub("\u202f", " ").gsub("\u00a0", " ")
end

def ftl_param(value)
  case value
  when String then value
  when Float then value.to_s
  else value.to_s
  end
end

def mf2_params(result, params)
  mapping = result.arguments
  params.each_with_object({}) { |(key, value), out| out[mapping[key] || key] = value }
end

def ftl_params(result, params)
  mapping = result.arguments
  params.each_with_object({}) { |(key, value), out| out[mapping[key] || key] = ftl_param(value) }
end

# Run one case through the reference converters and formatters.
def run_case(spec)
  locale = spec[:locale] || "en-US"
  params = spec[:params] || {}
  mf2 = Rhoella::Migrate.icu_mf1(spec[:icu], format: :mf2)
  mf2_errors = []
  mf2_out = Rhoella.mf2_format(mf2.text, mf2_params(mf2, params), locale: locale,
                                                                            errors: mf2_errors,
                                                                            bidi_isolation: :none)
  ftl = Rhoella::Migrate.icu_mf1(spec[:icu], format: :ftl, id: "m",
                                  locale: (locale == "en-US" ? nil : locale))
  bundle = Rhoella::Bundle.new(locales: [locale])
  bundle.add_resource(ftl.text)
  ftl_out = bundle.format("m", ftl_params(ftl, params))
  {
    mf2_text: mf2.text, ftl_text: ftl.text,
    mf2: mf2_out, ftl: ftl_out,
    mf2_errors: mf2_errors.map(&:type),
    mf2_losses: mf2.losses.map(&:category),
    ftl_losses: ftl.losses.map(&:category),
    ftl_errors: bundle.errors.map(&:type)
  }
end

def intl_dir
  return ENV["INTL_MESSAGEFORMAT_DIR"] if ENV["INTL_MESSAGEFORMAT_DIR"]

  sibling = File.expand_path("../../rhoella-rs/benches/fourway/js", __dir__)
  File.directory?(File.join(sibling, "node_modules", "intl-messageformat")) ? sibling : nil
end

# Format every case with FormatJS intl-messageformat (ICU MF1 semantics).
def formatjs_outputs(cases)
  dir = intl_dir
  return nil if dir.nil?

  script = <<~JS
    import { readFileSync } from "node:fs";
    import { IntlMessageFormat } from "intl-messageformat";
    const cases = JSON.parse(readFileSync(0, "utf8"));
    const iso = /^\\d{4}-\\d{2}-\\d{2}(T\\d{2}:\\d{2}:\\d{2})?$/;
    const out = cases.map((c) => {
      try {
        const params = {};
        for (const [k, v] of Object.entries(c.params || {})) {
          params[k] = (typeof v === "string" && iso.test(v)) ? new Date(v) : v;
        }
        return { value: new IntlMessageFormat(c.icu, c.locale || "en-US", undefined, { ignoreTag: true }).format(params) };
      } catch (e) {
        return { error: String(e && e.message ? e.message : e) };
      }
    });
    console.log(JSON.stringify(out));
  JS
  payload = JSON.generate(cases.map { |s| { icu: s[:icu], params: s[:params], locale: s[:locale] || "en-US" } })
  out, err, status = Open3.capture3({ "TZ" => "UTC" }, "node", "--input-type=module", "-e", script,
                                    stdin_data: payload, chdir: dir)
  raise "intl-messageformat run failed: #{err}" unless status.success?

  JSON.parse(out.lines.last)
rescue Errno::ENOENT
  nil
end

def check_node(spec, run, node_out)
  return [] if node_out.nil? || spec[:oracle] != "icu"

  matches = spec[:icu_matches] || %w[mf2 ftl]
  problems = []
  if node_out["error"]
    problems << "#{spec[:name]}: FormatJS errored (#{node_out['error']}) but the case expects ICU parity"
    return problems
  end
  matches.each do |fmt|
    want = normalize_ws(node_out["value"])
    got = normalize_ws(run[fmt.to_sym])
    problems << "#{spec[:name]}: #{fmt} #{got.inspect} != FormatJS #{want.inspect}" unless got == want
  end
  problems
end

def build_corpus
  node = formatjs_outputs(CASES)
  problems = []
  cases = CASES.each_with_index.map do |spec, i|
    run = run_case(spec)
    problems.concat(check_node(spec, run, node && node[i]))
    entry = {
      "name" => spec[:name],
      "icu" => spec[:icu],
      "params" => spec[:params],
      "locale" => spec[:locale] || "en-US",
      "expect" => { "mf2" => run[:mf2], "ftl" => run[:ftl] },
      "losses" => { "mf2" => run[:mf2_losses], "ftl" => run[:ftl_losses] },
      "oracle" => spec[:oracle]
    }
    entry["icu_matches"] = spec[:icu_matches] if spec[:icu_matches]
    entry
  end
  unless problems.empty?
    problems.each { |p| warn "ICU cross-check: #{p}" }
    raise "the corpus does not match the ICU MF1 semantics (#{problems.length} problem(s))"
  end
  node.nil? ? warn("note: FormatJS intl-messageformat not found; ICU cross-check skipped") : warn("ICU cross-check: #{CASES.count { |s| s[:oracle] == 'icu' }} case(s) match FormatJS intl-messageformat")
  {
    "generator" => "tools/icu_mf1_oracle.rb",
    "version" => 1,
    "cldr_release" => Rhoella::Cldr.release,
    "note" => "ICU MessageFormat 1 -> MF2/FTL migration corpus (rhoella/rhoella#465): " \
              "expect.mf2 is the Rhoella.mf2_format output (bidi_isolation: none), expect.ftl the " \
              "Rhoella::Bundle output of the converted message; losses pin the converter's loss categories.",
    "cases" => cases
  }
end

def verify_corpus(path)
  corpus = JSON.parse(File.read(path))
  problems = []
  corpus["cases"].each do |entry|
    spec = { name: entry["name"], icu: entry["icu"], params: entry["params"], locale: entry["locale"],
             oracle: entry["oracle"], icu_matches: entry["icu_matches"] }
    run = run_case(spec)
    if run[:mf2_errors].any? || run[:ftl_errors].any?
      problems << "#{entry['name']}: formatter errors mf2=#{run[:mf2_errors].inspect} ftl=#{run[:ftl_errors].inspect}"
    end
    %w[mf2 ftl].each do |fmt|
      want = entry.dig("expect", fmt)
      got = run[fmt.to_sym]
      problems << "#{entry['name']}: #{fmt} #{got.inspect} != committed #{want.inspect}" unless got == want
    end
    { "mf2" => run[:mf2_losses], "ftl" => run[:ftl_losses] }.each do |fmt, got|
      want = entry.dig("losses", fmt) || []
      problems << "#{entry['name']}: #{fmt} losses #{got.inspect} != committed #{want.inspect}" unless got == want
    end
  end
  problems.each { |p| warn "migrate corpus: #{p}" }
  if problems.empty?
    puts "migrate corpus: #{corpus['cases'].length} cases match (#{path})"
    0
  else
    1
  end
end

if __FILE__ == $PROGRAM_NAME
  if ARGV.include?("--check")
    file = ARGV.find { |a| !a.start_with?("--") } || DEFAULT_OUT
    exit verify_corpus(file)
  else
    out = ARGV.find { |a| !a.start_with?("--") } || DEFAULT_OUT
    corpus = build_corpus
    File.write(out, StableJson.pretty(corpus) + "\n")
    warn "icu-mf1 corpus: #{corpus['cases'].length} cases -> #{out}"
  end
end
