# frozen_string_literal: true

# The MessageFormat 2 oracle generator (rhoella/rhoella#269): the v1
# core-subset cases — patterns, escapes, placeholders, `.input` /
# `.local` declarations and the mapped function registry — as the
# byte-exact expectations the four legs assert against.
#
#   ruby tools/mf2_oracle.rb [OUT | /tmp/mf2-oracle.json]

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# [name, source, params, locale]
CASES = [
  # --- simple patterns ------------------------------------------------------
  ["empty", "", {}, "en-US"],
  ["literal", "a", {}, "en-US"],
  ["hello", "hello", {}, "en-US"],
  ["whitespace-preserved", "\n hello\t", {}, "en-US"],
  ["escapes", "\\\\ \\{ \\| \\}", {}, "en-US"],
  ["literal-braces", "a \\{ b \\} c", {}, "en-US"],
  ["placeholder-variable", "hello {$place}", { "place" => "world" }, "en-US"],
  ["placeholder-spaces", "{ $name }", { "name" => "X" }, "en-US"],
  ["placeholder-quoted-literal", "hello {|world|}", {}, "en-US"],
  ["quoted-literal-escapes", "hello {|a\\|b \\\\ c|}", {}, "en-US"],
  ["two-variables", "{$one} and {$two}", { "one" => "1.3", "two" => "4.2" }, "en-US"],
  ["unresolved-variable", "{$x}", {}, "en-US"],
  ["unresolved-annotated", "{$x :number}", {}, "en-US"],
  ["number-literal-plain", "{0.1}", {}, "en-US"],
  ["number-literal-negative", "{-4.2}", {}, "en-US"],
  ["unicode-text", "héllo 日本語 {$name}", { "name" => "世界" }, "en-US"],
  ["text-around-placeables", "a {$a} b {|c|} d", { "a" => "A" }, "en-US"],
  ["dollar-in-text", "price: $5", {}, "en-US"],

  # --- functions ------------------------------------------------------------
  ["number-plain", "{4.2 :number}", {}, "en-US"],
  ["number-fr", "{4.2 :number}", {}, "fr"],
  ["number-negative", "{-4.20 :number}", {}, "en-US"],
  ["number-fraction", "{0.42 :number}", {}, "en-US"],
  ["number-grouping", "{1234.5 :number}", {}, "en-US"],
  ["number-grouping-fr", "{1234.5 :number}", {}, "fr"],
  ["number-min-fraction", "{1234.5 :number minimumFractionDigits=2}", {}, "en-US"],
  ["number-no-grouping", "{1234.5 :number useGrouping=false}", {}, "en-US"],
  ["number-max-fraction", "{1234.5 :number maximumFractionDigits=1}", {}, "en-US"],
  ["number-option-variable", "{12.5 :number minimumFractionDigits=$digits}",
   { "digits" => "2" }, "en-US"],
  ["number-bad-operand", "{|abc| :number}", {}, "en-US"],
  ["number-exponent-fallback", "{|0.42e+1| :number}", {}, "en-US"],
  ["unknown-function", "{4.2 :frobnicate}", {}, "en-US"],
  ["unknown-function-namespaced", "{$x :u:foo}", { "x" => "1" }, "en-US"],
  ["string-function", "{42 :string}", {}, "en-US"],
  ["string-function-variable", "{$x :string}", { "x" => "5" }, "en-US"],
  ["spellout-function", "{42 :spellout}", {}, "en-US"],
  ["spellout-function-fr", "{42 :spellout}", {}, "fr"],
  ["ordinal-function", "{3 :ordinal}", {}, "en-US"],

  # --- declarations ---------------------------------------------------------
  ["input", ".input {$x} {{value {$x}}}", { "x" => "ok" }, "en-US"],
  ["input-annotated", ".input {$x :number} {{{$x}}}", { "x" => "1234.5" }, "en-US"],
  ["input-no-spaces", ".input{$x}{{v {$x}}}", { "x" => "ok" }, "en-US"],
  ["input-multiple", ".input {$a}.input {$b}{{{$a}-{$b}}}",
   { "a" => "1", "b" => "2" }, "en-US"],
  ["local-literal", ".local $a = {|bar|} {{bar {$a}}}", {}, "en-US"],
  ["local-number", ".local $x = {42} {{{$x} {$x}}}", {}, "en-US"],
  ["local-from-input", ".local $a = {$input} {{a {$a}}}", { "input" => "7" }, "en-US"],
  ["local-chain", ".local $a = {|x|} .local $b = {$a} {{{$a} {$b}}}", {}, "en-US"],
  ["local-shadow", ".local $x = {|inner|} {{{$x}}}", { "x" => "outer" }, "en-US"],
  ["local-unresolved", ".local $a = {$missing} {{x {$a}}}", {}, "en-US"],
  ["local-annotated", ".local $a = {$n :number} {{{$a}}}", { "n" => "1234.5" }, "en-US"],
  ["complex-body-placeholders",
   ".local $n = {|Ada|} {{Hello, {$n}!}}", {}, "en-US"],
  ["complex-body-escape", ".local $x = {1} {{a \\{ b {$x} c \\} d}}", {}, "en-US"],
  ["complex-body-number", ".input {$n :number} {{v: {$n}}}", { "n" => "1234.5" }, "en-US"],
  ["complex-decl-local-after-input",
   ".input {$n :number} .local $d = {$n} {{in {$d}}}", { "n" => "4.2" }, "en-US"],

  # --- syntax errors (the oracle records `error: "syntax"`) -----------------
  ["error-unclosed-expression", "hello {", {}, "en-US"],
  ["error-unclosed-variable", "{ $x", {}, "en-US"],
  ["error-empty-placeholder", "{ }", {}, "en-US"],
  ["error-stray-close", "hello }", {}, "en-US"],
  ["error-missing-function-name", "{ $x : }", {}, "en-US"],
  ["error-option-missing-equals", "{ $x :number k }", {}, "en-US"],
  ["error-option-missing-value", "{ $x :number k= }", {}, "en-US"],
  ["error-unterminated-literal", "{|abc}", {}, "en-US"],
  ["error-invalid-escape", "\\q", {}, "en-US"],
  ["error-local-missing-equals", ".local $x {a} {{b}}", {}, "en-US"],
  ["error-local-missing-expression", ".local $x = ", {}, "en-US"],
  ["error-input-not-variable", ".input {|x|} {{b}}", {}, "en-US"],
  ["error-declaration-without-body", ".local $x = {a}", {}, "en-US"],
  ["error-unclosed-quoted-pattern", "{{a}", {}, "en-US"],
  ["error-trailing-after-body", ".local $x = {a} {{b}} extra", {}, "en-US"]
].freeze

def outcome(source, params, locale)
  ["want", Rhoella.mf2_format(source, params, locale: locale)]
rescue Rhoella::MF2::SyntaxError
  ["error", "syntax"]
end

cases = CASES.map do |name, source, params, locale|
  kind, value = outcome(source, params, locale)
  record = {
    "name" => name,
    "source" => source,
    "params" => params,
    "locale" => locale
  }
  if kind == "want"
    record["want"] = value
  else
    record["error"] = value
  end
  record
end

out = ARGV[0] || File.expand_path("../testsuite/fuzz/mf2-oracle.json", __dir__)
File.write(out, StableJson.pretty(
  {
    "generator" => "tools/mf2_oracle.rb",
    "cldr_release" => Rhoella::Cldr.release,
    "cases" => cases
  }
) + "\n")
warn "mf2 oracle: #{cases.length} cases -> #{out}"
