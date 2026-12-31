# frozen_string_literal: true

# Generates the expected-resolution vectors from the Ruby reference
# (the arbiter). Usage: ruby tools/gen_vectors.rb  — writes the
# testsuite/semantics/expected/ family: core.json, errors.json,
# parse-errors.json, punctuation.json and (tools/fluent_functions_oracle.rb)
# fluent-functions.json — plus the punctuation profile resources.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
require "yaml"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

# The committed vendor/cldr/ tree is the dev fixture; the loader resolves
# the installed rhoella-cldr gem / ENV when no explicit path is given.
# The vectors drive the plural-select surfaces, so they point at the
# fixture explicitly.
Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# Optional fourth element: resource file (default: core.ftl).
CORE_CASES = [
  ["hello", "hello", {"name" => "TSE"}],
  ["hello-missing-var", "hello", {}],
  ["greeting", "greeting", {"version" => "2.1"}],
  ["ref-msg", "ref-msg", {"name" => "X", "version" => "1.0"}],
  ["multiline", "multiline", {"thing" => "boxes"}],
  ["selector-one", "selector", {"count" => "one"}],
  ["selector-three", "selector", {"count" => 3}],
  ["selector-other", "selector", {"count" => "9"}],
  ["nested-admin-one", "nested-select", {"role" => "admin", "count" => "one"}],
  ["nested-admin-many", "nested-select", {"role" => "admin", "count" => "5"}],
  ["nested-user", "nested-select", {"role" => "user", "count" => "2"}],
  ["escaped", "escaped", {"name" => "ignored"}],
  ["empty", "empty", {}],
  ["only-continuation", "only-continuation", {}],
  ["trailing-space", "trailing-space", {}],
  ["term-param", "term-param", {}, "testsuite/semantics/resources/features.ftl"],
  ["msg-attr-ref", "msg-attr-ref", {}, "testsuite/semantics/resources/features.ftl"],
  ["term-attr-ref", "term-attr-ref", {}, "testsuite/semantics/resources/features.ftl"],
  ["attr-selector", "attr-selector", {}, "testsuite/semantics/resources/features.ftl"],
  ["missing-attr-ref", "missing-attr-ref", {}, "testsuite/semantics/resources/features.ftl"],
  ["func-unknown", "func-unknown", {"n" => 3}, "testsuite/semantics/resources/features.ftl"],
  ["func-missing-var", "func-missing-var", {}, "testsuite/semantics/resources/features.ftl"],
  ["func-number", "func-number", {"n" => 3}, "testsuite/semantics/resources/features.ftl"],
  ["func-number-fraction", "func-number-fraction", {"n" => 3}, "testsuite/semantics/resources/features.ftl"],
  ["func-number-grouping", "func-number-grouping", {"n" => "1234.5"}, "testsuite/semantics/resources/features.ftl"],
  ["select-plural-one", "select-plural", {"n" => 1}, "testsuite/semantics/resources/features.ftl"],
  ["select-plural-other", "select-plural", {"n" => 2}, "testsuite/semantics/resources/features.ftl"],
  ["select-plural-decimal", "select-plural", {"n" => "1.5"}, "testsuite/semantics/resources/features.ftl"],
  ["select-plural-exact", "select-plural-exact", {"n" => "3"}, "testsuite/semantics/resources/features.ftl"],
  ["null-value-direct", "null-value-message", {}, "testsuite/semantics/resources/features.ftl"],
  ["unicode-U-escape", "unicode-U-escape", {}, "testsuite/semantics/resources/features.ftl"],
  ["unicode-u-escape", "unicode-u-escape", {}, "testsuite/semantics/resources/features.ftl"],
  ["deep-chain", "deep1", {}, "testsuite/semantics/resources/depth.ftl"],
  ["term-shadow", "term-shadow", {"name" => "EXTERNAL"}, "testsuite/semantics/resources/features.ftl"],
  ["attr-args-placeable", "attr-args-placeable", {}, "testsuite/semantics/resources/features.ftl"],
  ["nested-placeable", "nested-placeable", {}, "testsuite/semantics/resources/features.ftl"],
  ["literal-string-selector", "literal-string-selector", {}, "testsuite/semantics/resources/features.ftl"],
  ["literal-number-selector", "literal-number-selector", {}, "testsuite/semantics/resources/features.ftl"],
  ["null-value-ref", "null-value-ref", {}, "testsuite/semantics/resources/features.ftl"],
  ["attr-self-ref", "attr-self-ref", {}, "testsuite/semantics/resources/features.ftl"],
  # A message used as a select selector that references the message
  # being formatted is a cyclic reference: it renders its source form
  # `{id}` and resolution continues (rhoella-rs#145 / PR #152 fuzz
  # find). Direct and indirect cycles, both directions.
  ["selector-cycle-self", "selector-cycle-self", {}],
  ["selector-cycle-indirect-a", "selector-cycle-indirect-a", {}],
  ["selector-cycle-indirect-b", "selector-cycle-indirect-b", {}],
  # The CLDR package surfaces (rhoella#22/#23): SPELLOUT, ORDINAL, LIST
  # through the default registry, en plus ja/zh catalogs.
  ["cldr-clause", "clause", {"n" => 42}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-clause-ja", "clause-ja", {"n" => 42}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-clause-zh", "clause-zh", {"n" => 42}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-clause-big", "clause-big", {"n" => 12345}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-clause-negative", "clause-negative", {"n" => -3}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-annex", "annex", {"n" => 3}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-annex-de", "annex-de", {"n" => 9}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-annex-ja", "annex-ja", {"n" => 3}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-annex-hundred", "annex-hundred", {"n" => 100}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-refs", "refs", {"items" => ["ISO", "IEC", "ITU"]}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-refs-or", "refs-or", {"items" => ["ISO", "IEC", "ITU"]}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-refs-ja", "refs-ja", {"items" => ["ISO", "IEC", "ITU"]}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-refs-zh", "refs-zh", {"items" => ["ISO", "IEC", "ITU"]}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-refs-single", "refs-single", {"items" => ["ISO"]}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-refs-unknown-locale", "refs-unknown-locale",
   {"items" => ["ISO", "IEC"]}, "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-spellout-fallback", "spellout-fallback", {"n" => "soon"},
   "testsuite/semantics/resources/cldr.ftl"],
  ["cldr-ordinal-fallback", "ordinal-fallback", {"n" => 1.5},
   "testsuite/semantics/resources/cldr.ftl"],
].freeze

# Optional fourth element: the attribute to format (an unknown one is
# the reachable ResolutionError). An error records its CLASS and its
# MESSAGE — the text is contract too (rhoella-rs#35 found three legs
# saying "near" where the reference says "at", and the Python leg
# rendering 'single-quoted' ids where the reference prints "double").
ERROR_CASES = [
  ["unknown-message", "testsuite/semantics/resources/core.ftl", "unknown-message"],
  ["cycle-a", "testsuite/semantics/resources/cycle.ftl", "cycle-a"],
  ["cycle-b", "testsuite/semantics/resources/cycle.ftl", "cycle-b"],
  ["self-cycle", "testsuite/semantics/resources/features.ftl", "self-cycle"],
  ["select-without-default", "testsuite/semantics/resources/select-no-default.ftl", "bad-select"],
  ["unknown-attribute", "testsuite/semantics/resources/core.ftl", "greeting", "no-such-attr"],
  ["missing-attr-reference", "testsuite/semantics/resources/features.ftl", "missing-attr-ref"],
  ["budget-bomb", "testsuite/semantics/resources/bomb.ftl", "boom"],
].freeze

def format_or_error(resource, id, vars, attribute = nil)
  begin
    bundle = Rhoella::Bundle.new.add_resource(File.read(resource))
    result = {"message" => id, "vars" => vars}
    result["attribute"] = attribute if attribute
    result["expected"] = bundle.format(id, vars, attribute)
    result
  rescue Rhoella::Error => e
    result = {"message" => id, "vars" => vars}
    result["attribute"] = attribute if attribute
    result["error"] = e.class.name.split("::").last
    result["error_message"] = e.message
    result
  end
end

core = CORE_CASES.to_h do |case_id, message_id, vars, resource|
  [case_id, format_or_error(resource || "testsuite/semantics/resources/core.ftl",
                             message_id, vars)]
end
File.write("testsuite/semantics/expected/core.json", StableJson.pretty(core))

errors = ERROR_CASES.to_h do |case_id, resource, message_id, attribute = nil|
  [case_id, format_or_error(resource, message_id, {}, attribute)]
end
File.write("testsuite/semantics/expected/errors.json", StableJson.pretty(errors))

# Raw-pattern parse failures: the message TEXT is the contract — every
# leg renders the reference's wording, character window and all. The
# error vectors above pin the error class only, which is how three legs
# drifted to "near" where the reference says "at" (found through the
# Ruby gem's native lane). Each case carries its pattern, variables and
# ad-hoc messages inline: the raw-format entry point takes no resource
# file. A case that PARSES records its rendered value — the argument
# grammar the gem's native core once lacked is pinned here too.
PARSE_VARS = { "x" => "1", "obj" => "o" }.freeze
PARSE_MESSAGES = { "foo" => "F", "-t" => "T" }.freeze
PARSE_CASES = [
  # the argument grammar (rhoella-rs >= 0.3.9): nested calls and member
  # references inside call arguments
  ["nested-call-argument", "{ NUMBER(IDENTITY(1)) }"],
  ["member-reference-argument", "{ NUMBER($obj.attr) }"],
  # positional parse failures — every message carries a context window
  ["empty-placeable", "{ }"],
  ["number-placeable", "{ 1 }"],
  ["bare-variable", "{ $ }"],
  ["bad-argument-star", "{ NUMBER(*) }"],
  ["selector-without-arms", "{ $x -> }"],
  ["selector-unclosed-arm-key", "{ $x -> [one }"],
  ["term-dot-identifier", "{ -t. }"],
  ["call-argument-missing", "{ NUMBER( }"],
  ["call-argument-unterminated", "{ NUMBER($x }"],
  ["call-argument-trailing-comma", "{ NUMBER($x, }"],
  ["call-argument-named-value-missing", "{ NUMBER($x: 1) }"],
  ["call-argument-two-positional", "{ NUMBER(1 2) }"],
  ["call-argument-leading-comma", "{ NUMBER(, ) }"],
  ["placeable-unclosed", "{ NUMBER($x) "],
  ["placeable-double-closed", "{ NUMBER($x)) }"],
  ["variable-attribute-placeable", "{ $x.attr }"],
  ["junk-in-placeable", "{ foo bar }"],
  ["empty-variant", "{ $x -> *[one] { } }"],
  ["attribute-access-placeable", "{ .attr }"],
  ["attribute-assignment-placeable", "{ .a = 1 }"],
  ["nested-select-variant-key", "{ $x -> *[one] { [two] b } }"],
  # non-positional parse failures
  ["unterminated-string", "{ \"abc }"],
  ["bad-escape", "{ \"a\\qb\" }"],
  ["bad-unicode-escape-range", "{ \"a\\u{110000}\" }"],
  ["bad-unicode-escape-short", "{ \"a\\u00\" }"],
  ["selector-without-default", "{ $x -> [one] a }"],
  ["function-without-arguments", "{ NUMBER }"],
  ["message-not-callable", "{ foo() }"],
  ["term-value-selector", "{ -t -> *[one] a }"],
  # the character window: ten characters back, twenty forward, on
  # character boundaries — a multibyte run and a long prefix pin it
  ["multibyte-context", "日本語 { $x -> }"],
  ["long-prefix-context", "0123456789abcdefghij { NUMBER($x }"],
  # surrogate pairs straddling adjacent placeables (rhoella-rs#38:
  # the core flushed the run per placeable and produced U+FFFD pairs
  # where the reference merges adjacent text)
  ["surrogate-straddle-emoji", "{\"\\uD83D\"}{\"\\uDE02\"}"],
  ["surrogate-straddle-flag", "{\"\\uD83C\"}{\"\\uDFF4\"}"],
  ["surrogate-lone-high", "{\"\\uD83D\"}"],
  ["surrogate-text-between", "{\"\\uD83D\"}x{\"\\uDE02\"}"],
  ["surrogate-literal-then-text", "{\"\\uD83D\"} end"],
  ["surrogate-text-then-literal", "start {\"\\uDE02\"}"],
  ["surrogate-var-between", "{\"\\uD83D\"}{$x}{\"\\uDE02\"}"],
  ["surrogate-select-after-literal", "{\"\\uD83D\"}{$x -> [a] A *[other] O}"],
  # cases that PARSE: the rendered value is the contract
  ["message-reference", "{ foo }"],
  ["term-reference", "{ -t }"],
  ["message-attribute-missing", "{ foo.attr }"],
  ["term-attribute-missing", "{ -t.foo }"],
  ["bare-term-sign", "{ - }"],
  ["selector-newline-arm", "{ $x ->\n *[one] a }"],
  ["nested-select", "{ $x -> [one] { $y -> *[other] inner } *[other] outer }"],
].freeze

parse_errors = PARSE_CASES.to_h do |case_id, pattern|
  vars = PARSE_VARS
  messages = PARSE_MESSAGES
  entry = { "pattern" => pattern, "vars" => vars, "messages" => messages }
  begin
    entry["expected"] = Rhoella.format(pattern, vars, messages)
  rescue Rhoella::ParseError => e
    entry["error"] = e.message
  end
  [case_id, entry]
end
File.write("testsuite/semantics/expected/parse-errors.json",
           StableJson.pretty(parse_errors) + "\n")

# ---- The punctuation family (rhoella#93) --------------------------------
# Two artifacts, both generated from the sealed profiles (the arbiter is
# the AUTHORED YAML; the loader is the reference reader):
#
#   testsuite/semantics/resources/punctuation/<locale>.json + manifest.json
#     the profiles as canonical JSON (keys sorted, 2-space indent) — the
#     ports bundle these and verify the family manifest's sha256 on load;
#   testsuite/semantics/expected/punctuation.json
#     the lookup vectors: (locale, variant) → the digest of the RESOLVED
#     profile's canonical JSON (compact, keys sorted) or a named reason.
#     A port reproduces the digest from its own loaded profile, so the
#     alias ladder and the deep-frozen data are both exercised.
def deep_sort(obj)
  case obj
  when Hash then obj.keys.sort.to_h { |k| [k, deep_sort(obj[k])] }
  when Array then obj.map { |v| deep_sort(v) }
  else obj
  end
end

def canonical_digest(obj)
  require "digest"
  Digest::SHA256.hexdigest(JSON.generate(deep_sort(obj)))
end

PUNCT_DIR = "testsuite/semantics/resources/punctuation"
Dir.mkdir(PUNCT_DIR) unless Dir.exist?(PUNCT_DIR)
# The family is the profiles' own projection: sweep the stale locale files
# first (a renamed profile must not linger as an unsealed orphan).
Dir.children(PUNCT_DIR).grep_v(/\Amanifest\.json\z/).each do |stale|
  File.delete(File.join(PUNCT_DIR, stale))
end
# The family manifest PROJECTS the seal's legacy map — the ports'
# loaders read it from here (the Ruby loader reads the seal directly).
# The projection was silently lost in the #105 squash once: the guard
# below fails the generation loudly instead.
seal_manifest = JSON.parse(File.read("profiles/punctuation/manifest.json"))
family = {
  "schema" => "rhoella.punctuation/v1",
  "profiles" => {},
  "legacy" => seal_manifest["legacy"] || {},
}
raise "the legacy projection is empty — the seal carries no legacy rows?" if family["legacy"].empty?
Dir.glob("profiles/punctuation/*.yml").sort.each do |path|
  data = YAML.safe_load(File.binread(path))
  locale = data["locale"]
  file = "#{locale}.json"
  File.write(File.join(PUNCT_DIR, file),
             StableJson.pretty(deep_sort(data)) + "\n")
  family["profiles"][locale] = {
    "file" => file,
    "sha256" => Digest::SHA256.hexdigest(File.binread(File.join(PUNCT_DIR, file))),
  }
end
File.write(File.join(PUNCT_DIR, "manifest.json"), StableJson.pretty(family) + "\n")

# The lookup cases exercise every resolution lane (rhoella#102): exact
# written-language codes, the seal's legacy conversions, the structured
# component match (language alias + script EXACT + country refinement),
# and the named misses (a bare language, a bare script, a
# script-crossing request, an ambiguous region). `variant` nil spells
# the default.
PUNCT_LOOKUPS = {
  "jpn-exact" => ["jpn-Jpan", nil], "jpn-jis" => ["jpn-Jpan", "jis"],
  "jpn-koumbun" => ["jpn-Jpan", "koumbun"],
  "ja-legacy" => ["ja", nil], "ja-jp-legacy" => ["ja-JP", nil],
  "ja-u-extension" => ["ja-JP-u-ca-japanese", nil],
  "zho-hans-exact" => ["zho-Hans", nil],
  "zh-legacy" => ["zh", nil], "zh-cn-legacy" => ["zh-CN", nil],
  "zh-hans-cn-legacy" => ["zh-Hans-CN", nil], "zh-underscore-legacy" => ["zh_CN", nil],
  "zh-hans-sg-legacy" => ["zh-SG", nil],
  "zho-hant-tw-exact" => ["zho-Hant-TW", nil], "zh-tw-structured" => ["zh-TW", nil],
  "zho-hant-hk-exact" => ["zho-Hant-HK", nil], "zh-hk-structured" => ["zh-HK", nil],
  "en-latn-structured" => ["en-Latn", nil], "en-latn-us-structured" => ["en-Latn-US", nil],
  "jpn-jpan-structured" => ["ja-Jpan", nil],
  "zho-hant-ambiguous" => ["zh-Hant", nil],
  "zho-hant-cn-miss" => ["zh-Hant-CN", nil],
  "deu-exact" => ["deu-Latn", nil],
  "de-structured" => ["de", nil], "de-de-structured" => ["de-DE", nil],
  "de-at-structured" => ["de-AT", nil], "de-ch-structured" => ["de-CH", nil],
  "de-underscore-structured" => ["de_DE", nil],
  "unknown-variant-on-deu" => ["de-DE", "jis"],
  "fra-exact" => ["fra-Latn", nil], "fr-structured" => ["fr", nil],
  "fr-ca-structured" => ["fr-CA", nil], "fr-underscore-structured" => ["fr_FR", nil],
  "rus-exact" => ["rus-Cyrl", nil], "ru-structured" => ["ru", nil],
  "ru-underscore-structured" => ["ru_RU", nil],
  "spa-exact" => ["spa-Latn", nil], "es-structured" => ["es", nil],
  "es-mx-structured" => ["es-MX", nil],
  "ara-exact" => ["ara-Arab", nil], "ar-structured" => ["ar", nil],
  "ar-eg-structured" => ["ar-EG", nil],
  "est-exact" => ["est-Latn", nil], "et-structured" => ["et", nil],
  "et-ee-structured" => ["et-EE", nil],
  "bare-language" => ["zho", nil], "bare-script" => ["Hant", nil],
  "script-crossing" => ["zh-Hant-TW", "koumbun"],
  "ambiguous-region" => ["zho-Hant", nil],
  "unknown-locale" => ["xx", nil], "unknown-locale-us" => ["xx-YY", nil],
  "unknown-variant" => ["jpn-Jpan", "bogus"],
  "variant-on-zho-hans" => ["zho-Hans", "koumbun"],
}.freeze

lookups = PUNCT_LOOKUPS.to_h do |case_id, (locale, variant)|
  begin
    data = Rhoella::Punctuation.profile(locale, variant: variant)
    [case_id, { "locale" => locale, "variant" => variant, "profile" => canonical_digest(data) }]
  rescue Rhoella::Punctuation::Error => e
    reason = e.message.start_with?("no punctuation variant") ? "unknown-variant" : "unknown-locale"
    [case_id, { "locale" => locale, "variant" => variant, "error" => reason }]
  end
end

profiles = Rhoella::Punctuation.locales.to_h do |locale|
  [locale, { "variants" => Rhoella::Punctuation.variants(locale) }]
end
File.write("testsuite/semantics/expected/punctuation.json",
           StableJson.pretty("profiles" => profiles, "lookups" => lookups) + "\n")

# ---- The Fluent function oracle (rhoella/rhoella#441) -------------------
# The NUMBER option matrix and the DATETIME matrix, generated from the
# reference into testsuite/semantics/expected/fluent-functions.json
# (the self-contained cases: raw pattern, vars, expected value or error).
require_relative "fluent_functions_oracle"
File.write("testsuite/semantics/expected/fluent-functions.json",
           StableJson.pretty(FluentFunctionsOracle.generate) + "\n")

warn "vectors written"

