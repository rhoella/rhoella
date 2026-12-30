# frozen_string_literal: true

# The MessageFormat 2 oracle generator (rhoella/rhoella#269, #405): the
# full MF2 contract — patterns, literals, expressions, the default
# function registry (:string :number :integer :percent :offset
# :currency :date :time :datetime :spellout :ordinal), declarations,
# `.match` selection, markup, attributes, u: options, the Default Bidi
# Strategy, fallbacks, emitted errors and the structured parts — as
# the byte-exact expectations the four legs assert against.
#
#   ruby tools/mf2_oracle.rb [OUT | /tmp/mf2-oracle.json]

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

def mf2_case(name, source, params: {}, locale: "en-US", isolation: "none", parts: false)
  { name: name, source: source, params: params, locale: locale, isolation: isolation, parts: parts }
end

CASES = [
  # --- simple patterns & literals ------------------------------------------
  mf2_case("empty", ""),
  mf2_case("literal", "a"),
  mf2_case("hello", "hello"),
  mf2_case("whitespace-preserved", "\n hello\t"),
  mf2_case("escapes", "\\\\ \\{ \\| \\}"),
  mf2_case("literal-braces", "a \\{ b \\} c"),
  mf2_case("placeholder-variable", "hello {$place}", params: { "place" => "world" }),
  mf2_case("placeholder-spaces", "{ $name }", params: { "name" => "X" }),
  mf2_case("placeholder-quoted-literal", "hello {|world|}"),
  mf2_case("quoted-literal-escapes", "hello {|a\\|b \\\\ c|}"),
  mf2_case("unquoted-literal", "hello {world}"),
  mf2_case("unquoted-literal-symbols", "{+} {-} {·}"),
  mf2_case("unquoted-literal-emoji", "{🥔}"),
  mf2_case("number-looking-literal", "{0e1}"),
  mf2_case("two-string-variables", "{$one} and {$two}", params: { "one" => "1.3", "two" => "4.2" }),
  mf2_case("two-number-variables", "{$one} and {$two}", params: { "one" => 1.3, "two" => 4.2 }),
  mf2_case("two-number-variables-fr", "{$one} et {$two}", params: { "one" => 1.3, "two" => 4.2 }, locale: "fr"),
  mf2_case("unresolved-variable", "{$x}"),
  mf2_case("unresolved-annotated", "{$x :number}"),
  mf2_case("number-literal-plain", "{0.1}"),
  mf2_case("number-literal-negative", "{-4.2}"),
  mf2_case("unicode-text", "héllo 日本語 {$name}", params: { "name" => "世界" }),
  mf2_case("text-around-placeables", "a {$a} b {|c|} d", params: { "a" => "A" }),
  mf2_case("dollar-in-text", "price: $5"),
  mf2_case("nfc-variable-name", ".local $Ḍ̇ = {foo} {{{$Ḍ̇}}}"),
  mf2_case("nfc-variable-name-reverse", ".local $Ḍ̇ = {foo} {{{$Ḍ̇}}}"),
  mf2_case("attribute-unvalued", "{|bonjour| @translate=no}"),
  mf2_case("attribute-valued", "{42 @foo @bar=13}"),

  # --- :number --------------------------------------------------------------
  mf2_case("number-plain", "{4.2 :number}"),
  mf2_case("number-fr", "{4.2 :number}", locale: "fr"),
  mf2_case("number-negative", "{-4.20 :number}"),
  mf2_case("number-fraction", "{0.42 :number}"),
  mf2_case("number-grouping", "{1234.5 :number}"),
  mf2_case("number-grouping-fr", "{1234.5 :number}", locale: "fr"),
  mf2_case("number-min-fraction", "{1234.5 :number minimumFractionDigits=2}"),
  mf2_case("number-max-fraction", "{1234.5 :number maximumFractionDigits=1}"),
  mf2_case("number-no-grouping", "{1234.5 :number useGrouping=false}"),
  mf2_case("number-use-grouping-never", "{1234.5 :number useGrouping=never}"),
  mf2_case("number-use-grouping-always", "{1234 :number useGrouping=always}"),
  mf2_case("number-option-variable", "{12.5 :number minimumFractionDigits=$digits}",
           params: { "digits" => "2" }),
  mf2_case("number-option-variable-number", "{12.5 :number minimumFractionDigits=$digits}",
           params: { "digits" => 2 }),
  mf2_case("number-min-integer-digits", "{5 :number minimumIntegerDigits=3}"),
  mf2_case("number-sign-always", "{42 :number signDisplay=always}"),
  mf2_case("number-sign-always-negative", "{-42 :number signDisplay=always}"),
  mf2_case("number-sign-never", "{-42 :number signDisplay=never}"),
  mf2_case("number-round-half-expand", "{2.5 :number maximumFractionDigits=0}"),
  mf2_case("number-round-half-even", "{2.5 :number maximumFractionDigits=0 roundingMode=halfEven}"),
  mf2_case("number-round-ceil", "{2.1 :number maximumFractionDigits=0 roundingMode=ceil}"),
  mf2_case("number-sig-digits", "{123456 :number maximumSignificantDigits=2}"),
  mf2_case("number-trailing-zero-strip", "{5.0 :number minimumFractionDigits=2 trailingZeroDisplay=stripIfInteger}"),
  mf2_case("number-exponent-literal", "{|0.42e+1| :number}"),
  mf2_case("number-bad-operand", "{|abc| :number}"),
  mf2_case("number-leading-zero-fallback", "{|00| :number}"),
  mf2_case("number-huge-exponent-fallback", "{|22200846463E11031248| :number}"),
  mf2_case("number-huge-unquoted-fallback", "{22200846463E11031248 :number}"),
  mf2_case("number-scale-bound-fallback", "{|1E-1001| :number}"),
  mf2_case("number-integer-from-number", ".local $x = {1.25 :number maximumFractionDigits=0} {{{$x :number}}}"),
  mf2_case("number-bad-option", "{4.2 :number minimumFractionDigits=foo}"),
  mf2_case("number-no-operand", "{:number}"),

  # --- :integer / :percent / :offset / :currency ----------------------------
  mf2_case("integer-round", "{4.2 :integer}"),
  mf2_case("integer-round-negative", "{-4.20 :integer}"),
  mf2_case("integer-round-zero", "{0.42 :integer}"),
  mf2_case("integer-exponent", "{|0.42e+1| :integer}"),
  mf2_case("integer-rounds-resolved-value", ".local $x = {1.25 :integer} .local $y = {$x :number} {{{$y}}}"),
  mf2_case("percent-default", "{0.1234 :percent}"),
  mf2_case("percent-one-fraction", "{0.1234 :percent maximumFractionDigits=1}"),
  mf2_case("percent-min-fraction", "{0.12 :percent minimumFractionDigits=1}"),
  mf2_case("offset-add", "{41 :offset add=1}"),
  mf2_case("offset-subtract", "{52 :offset subtract=10}"),
  mf2_case("offset-inherits-options", ".local $x = {41 :integer signDisplay=always} {{{$x :offset add=1}}}"),
  mf2_case("offset-no-option", "{42 :offset}"),
  mf2_case("offset-both-options", "{42 :offset add=13 subtract=13}"),
  mf2_case("offset-bad-option", "{42 :offset add=foo}"),
  mf2_case("offset-unknown-option", "{41 :offset add=1 foo=13}"),
  mf2_case("currency-eur", "{42 :currency currency=EUR}"),
  mf2_case("currency-eur-fr", "{42 :currency currency=EUR}", locale: "fr"),
  mf2_case("currency-usd-code", "{42 :currency currency=USD currencyDisplay=code}"),
  mf2_case("currency-no-option", "{42 :currency}"),
  mf2_case("currency-inherits", ".local $n = {42 :currency currency=EUR} {{{$n :currency}}}"),
  mf2_case("currency-fraction-digits", "{42 :currency currency=EUR fractionDigits=0}"),
  mf2_case("currency-bad-operand", "{foo :currency}"),

  # --- :string, :spellout, :ordinal, unknown functions ----------------------
  mf2_case("string-function", "{42 :string}"),
  mf2_case("string-function-variable", "{$x :string}", params: { "x" => "5" }),
  mf2_case("string-unresolved", "{missing :string}"),
  mf2_case("spellout-function", "{42 :spellout}"),
  mf2_case("spellout-function-fr", "{42 :spellout}", locale: "fr"),
  mf2_case("ordinal-function", "{3 :ordinal}"),
  mf2_case("unknown-function", "{4.2 :frobnicate}"),
  mf2_case("unknown-function-namespaced", "{$x :u:foo}", params: { "x" => "1" }),
  mf2_case("unknown-function-literal", "{a :f}"),

  # --- :date / :time / :datetime -------------------------------------------
  mf2_case("date-iso", "{|2006-01-02| :date}"),
  mf2_case("date-long", "{|2006-01-02| :date length=long}"),
  mf2_case("date-fr", "{|2006-01-02| :date length=long}", locale: "fr"),
  mf2_case("time-iso", "{|2006-01-02T15:04:06| :time precision=second}"),
  mf2_case("datetime-iso", "{|2006-01-02T15:04:06| :datetime}"),
  mf2_case("datetime-from-date-operand", ".local $d = {|2006-01-02| :date length=long} {{{$d :datetime dateLength=short timePrecision=hour}}}"),
  mf2_case("date-bad-operand", "{horse :date}"),
  mf2_case("date-no-operand", "{:date}"),

  # --- declarations ---------------------------------------------------------
  mf2_case("input", ".input {$x} {{value {$x}}}", params: { "x" => "ok" }),
  mf2_case("input-annotated", ".input {$x :number} {{{$x}}}", params: { "x" => "1234.5" }),
  mf2_case("input-no-spaces", ".input{$x}{{v {$x}}}", params: { "x" => "ok" }),
  mf2_case("input-multiple", ".input {$a}.input {$b}{{{$a}-{$b}}}", params: { "a" => "1", "b" => "2" }),
  mf2_case("input-bad-operand", ".input {$x :number} {{{$x}}}", params: { "x" => "foo" }),
  mf2_case("local-literal", ".local $a = {|bar|} {{bar {$a}}}"),
  mf2_case("local-number", ".local $x = {42} {{{$x} {$x}}}"),
  mf2_case("local-from-input", ".local $a = {$input} {{a {$a}}}", params: { "input" => "7" }),
  mf2_case("local-chain", ".local $a = {|x|} .local $b = {$a} {{{$a} {$b}}}"),
  mf2_case("local-shadow", ".local $x = {|inner|} {{{$x}}}", params: { "x" => "outer" }),
  mf2_case("local-unresolved", ".local $a = {$missing} {{x {$a}}}"),
  mf2_case("local-annotated", ".local $a = {$n :number} {{{$a}}}", params: { "n" => "1234.5" }),
  mf2_case("local-fallback-resourced", ".local $var = {a :f} {{{$var}}}"),
  mf2_case("complex-body-placeholders", ".local $n = {|Ada|} {{Hello, {$n}!}}"),
  mf2_case("complex-body-escape", ".local $x = {1} {{a \\{ b {$x} c \\} d}}"),
  mf2_case("complex-body-number", ".input {$n :number} {{v: {$n}}}", params: { "n" => "1234.5" }),
  mf2_case("complex-decl-local-after-input", ".input {$n :number} .local $d = {$n} {{in {$d}}}", params: { "n" => "4.2" }),

  # --- .match selection -----------------------------------------------------
  mf2_case("match-string", ".input {$x :string} .match $x a {{A}} * {{other}}", params: { "x" => "a" }),
  mf2_case("match-string-other", ".input {$x :string} .match $x a {{A}} * {{other}}", params: { "x" => "b" }),
  mf2_case("match-plural-one", ".input {$n :number} .match $n one {{one}} * {{other}}", params: { "n" => 1 }),
  mf2_case("match-plural-other", ".input {$n :number} .match $n one {{one}} * {{other}}", params: { "n" => 2 }),
  mf2_case("match-exact-beats-keyword", ".input {$n :integer} .match $n 1 {{exact}} one {{one}} * {{other}}",
           params: { "n" => 1.2 }),
  mf2_case("match-keyword", ".input {$n :integer} .match $n 1 {{exact}} one {{one}} * {{other}}",
           params: { "n" => 2 }),
  mf2_case("match-keyword-wins-over-catchall", ".local $n = {1 :number} .match $n 1 {{num}} one {{word}} * {{other}}"),
  mf2_case("match-select-exact", ".local $n = {1 :number select=exact} .match $n one {{one}} 1 {{exact}} * {{other}}"),
  mf2_case("match-select-ordinal", ".local $n = {2 :number select=ordinal} .match $n one {{one}} two {{two}} few {{few}} * {{other}}"),
  mf2_case("match-select-variable-bad-option", ".local $bad = {exact} .local $n = {1 :number select=$bad} .match $n 1 {{num}} * {{other}}"),
  mf2_case("match-select-literal-variable", ".local $bad = {exact} {{ {1 :number select=$bad} }}"),
  mf2_case("match-percent-plural", ".input {$n :percent} .match $n one {{one}} * {{other}}", params: { "n" => 0.01 }),
  mf2_case("match-percent-plural-other", ".input {$n :percent} .match $n one {{one}} * {{other}}", params: { "n" => 1 }),
  mf2_case("match-two-selectors", ".local $x = {1 :number} .local $y = {0 :number} .match $x $y 1 1 {{1,1}} 1 * {{1,*}} * 1 {{*,1}} * * {{*,*}}"),
  mf2_case("match-spaced-key", ".input {$x :string} .match $x | space key | {{spaced}} * {{other}}",
           params: { "x" => " space key " }),
  mf2_case("match-bad-selector", ".local $a = {a :f} .match $a a{{}}*{{}}"),
  mf2_case("match-unresolved-selector", ".input {$x :number} .match $x * {{other}}"),
  mf2_case("match-plural-fr", ".input {$n :number} .match $n one {{one}} other {{other}} * {{fallback}}",
           params: { "n" => 0 }, locale: "fr"),

  # --- markup ----------------------------------------------------------------
  mf2_case("markup-open-close", "{#tag}content{/tag}"),
  mf2_case("markup-standalone", "{#br/}"),
  mf2_case("markup-option", "{#a b=c}content{/a}"),
  mf2_case("markup-option-variable", "{#a b=$x}content{/a}", params: { "x" => "v" }),

  # --- bidi isolation (the Default Bidi Strategy) ---------------------------
  mf2_case("bidi-number-no-marks", "{1 :number}", isolation: "default"),
  mf2_case("bidi-literal-isolated", "hello {world}", isolation: "default"),
  mf2_case("bidi-variable-isolated", "hello {$place}", params: { "place" => "world" }, isolation: "default"),
  mf2_case("bidi-number-in-rtl", "{1 :number}", locale: "ar", isolation: "default"),
  mf2_case("bidi-string-in-rtl", "أهلاً {بالعالم :string}", locale: "ar", isolation: "default"),
  mf2_case("bidi-udir-ltr", "hello {world :string u:dir=ltr}", isolation: "default"),
  mf2_case("bidi-udir-rtl", "hello {world :string u:dir=rtl}", isolation: "default"),
  mf2_case("bidi-udir-auto", "hello {world :string u:dir=auto}", isolation: "default"),
  mf2_case("bidi-udir-inherit", "{1 :number u:dir=inherit}", isolation: "default"),
  mf2_case("bidi-udir-local", ".local $w = {world :string u:dir=ltr u:id=foo} {{hello {$w}}}", isolation: "default"),
  mf2_case("bidi-markup", "{#tag}content{/tag}", isolation: "default"),
  mf2_case("bidi-number-in-rtl-statement", "{42 :number}", locale: "fa", isolation: "default"),
  mf2_case("bidi-off", "hello {$place}", params: { "place" => "world" }, isolation: "none"),

  # --- parts -----------------------------------------------------------------
  mf2_case("parts-text-and-string", "hello {$name}", params: { "name" => "world" }, parts: true),
  mf2_case("parts-number", "{42 :number}", parts: true),
  mf2_case("parts-string-udir", "hello {world :string u:dir=ltr u:id=foo}", isolation: "default", parts: true),
  mf2_case("parts-markup", "{#tag foo=bar}content{/tag}", parts: true),
  mf2_case("parts-markup-id", "{#tag u:id=x}content{/ns:tag u:id=x}", isolation: "default", parts: true),
  mf2_case("parts-fallback", "{42 :number minimumFractionDigits=foo}", parts: true),
  mf2_case("parts-bidi", "hello {$place}", params: { "place" => "world" }, isolation: "default", parts: true),

  # --- data-model errors (the oracle records error: "data-model" + type) ----
  mf2_case("error-dm-duplicate-declaration", ".input {$x} .input {$x} {{}}"),
  mf2_case("error-dm-duplicate-declaration-self", ".local $x = {$x} {{}}"),
  mf2_case("error-dm-duplicate-declaration-forward", ".local $a = {$b} .local $b = {1} {{}}"),
  mf2_case("error-dm-duplicate-option-name", "{42 :number minimumFractionDigits=1 minimumFractionDigits=2}"),
  mf2_case("error-dm-duplicate-variant", ".input {$x :string} .match $x a {{1}} |a| {{2}} * {{3}}"),
  mf2_case("error-dm-missing-fallback-variant", ".input {$x :string} .match $x a {{1}}"),
  mf2_case("error-dm-missing-selector-annotation", ".input {$x} .match $x a {{1}} * {{2}}"),
  mf2_case("error-dm-variant-key-mismatch", ".input {$x :number} .match $x 1 2 {{1}} * {{2}}"),

  # --- syntax errors (the oracle records error: "syntax") -------------------
  mf2_case("error-unclosed-expression", "hello {"),
  mf2_case("error-unclosed-variable", "{ $x"),
  mf2_case("error-empty-placeholder", "{ }"),
  mf2_case("error-stray-close", "hello }"),
  mf2_case("error-missing-function-name", "{ $x : }"),
  mf2_case("error-option-missing-equals", "{ $x :number k }"),
  mf2_case("error-option-missing-value", "{ $x :number k= }"),
  mf2_case("error-unterminated-literal", "{|abc}"),
  mf2_case("error-invalid-escape", "\\q"),
  mf2_case("error-local-missing-equals", ".local $x {a} {{b}}"),
  mf2_case("error-local-missing-expression", ".local $x = "),
  mf2_case("error-input-not-variable", ".input {|x|} {{b}}"),
  mf2_case("error-declaration-without-body", ".local $x = {a}"),
  mf2_case("error-unclosed-quoted-pattern", "{{a}"),
  mf2_case("error-trailing-after-body", ".local $x = {a} {{b}} extra"),
  mf2_case("error-missing-space-before-function", "{42:func}"),
  mf2_case("error-missing-space-before-attribute", "{|foo|@bar}"),
  mf2_case("error-match-no-variant", ".input {$x :number} .match $x"),
  mf2_case("error-match-bad-selector", ".match {{foo}}"),
  mf2_case("error-after-quoted-pattern", "{{a}} b")
].freeze

def outcome(c)
  errors = []
  want = Rhoella.mf2_format(c[:source], c[:params], locale: c[:locale], errors: errors,
                                                     bidi_isolation: c[:isolation].to_sym)
  record = { "want" => want }
  record["errors"] = errors.map(&:type) unless errors.empty?
  if c[:parts]
    part_errors = []
    record["parts"] = Rhoella.mf2_format_parts(c[:source], c[:params], locale: c[:locale],
                                                                  errors: part_errors,
                                                                  bidi_isolation: c[:isolation].to_sym)
  end
  record
rescue Rhoella::MF2::DataModelError => e
  { "error" => "data-model", "error_type" => e.type }
rescue Rhoella::MF2::SyntaxError
  { "error" => "syntax" }
end

cases = CASES.map do |c|
  {
    "name" => c[:name],
    "source" => c[:source],
    "params" => c[:params],
    "locale" => c[:locale],
    "bidi_isolation" => c[:isolation]
  }.merge(outcome(c))
end

out = ARGV[0] || File.expand_path("../testsuite/fuzz/mf2-oracle.json", __dir__)
File.write(out, StableJson.pretty(
  {
    "generator" => "tools/mf2_oracle.rb",
    "version" => 2,
    "cldr_release" => Rhoella::Cldr.release,
    "cases" => cases
  }
) + "\n")
warn "mf2 oracle: #{cases.length} cases -> #{out}"
