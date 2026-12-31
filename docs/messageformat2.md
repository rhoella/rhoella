# MessageFormat 2 (`Rhoella::MF2`)

`rhoella/rhoella#269`, `rhoella/rhoella#405`. Unicode MessageFormat 2
(MF2) sits **beside** the Fluent engine: separate entry points, its own
parse/evaluate path, no change to the Fluent parser, formatter or
function registry. This page is the implementation's contract — the
grammar, the data model, the default functions and their options,
pattern selection, the Default Bidi Strategy, the fallback shapes, the
errors — and its score on the official Unicode conformance suite: the
specification at `unicode-org/message-format-wg` commit
`f7de92a0593b`, **462 of 462 cases** (`docs/messageformat2-conformance.md`).

The boundary is the same shape as the Fluent engine's: rhoella owns the
resolver, the number and date config and the vocabulary; number
**rendering** belongs to plurimath (the number-boundary ruling), so the
`{0}` vocabulary rule stands — the MF2 number functions render the
number themselves from the sealed CLDR number symbols, patterns and
currency data (intl-NumberFormat semantics over decimal-string math,
never ICU), the date functions from the sealed calendar symbols and date
patterns.

## Entry points (the four legs)

| leg | format | parts | syntax / data-model error |
|---|---|---|---|
| Ruby reference | `Rhoella.mf2_format(source, params = {}, locale: "en-US", functions: nil, errors: nil, bidi_isolation: :default)` | `Rhoella.mf2_format_parts(...)` | `Rhoella::MF2::SyntaxError` / `Rhoella::MF2::DataModelError` |
| Rust core | `rhoella::mf2_format(source, &params, locale)` | `rhoella::mf2_format_parts(...)` | the leg's MF2 error type (`error` / `error_type`) |
| TypeScript | `mf2Format(source, params = {}, locale = "en-US", ...)` | `mf2FormatParts(...)` | `Mf2SyntaxError` (extends `FluentError`) |
| Python | `rhoella.mf2_format(source, params=None, locale="en-US", ...)` | `rhoella.mf2_format_parts(...)` | `rhoella.Mf2SyntaxError` |

Every leg replays the same oracle — `testsuite/fuzz/mf2-oracle.json`
(`tools/mf2_oracle.rb`, 185 cases, `version: 2`): the formatted string
(`want`), the emitted error types in order (`errors`), the structured
parts where the oracle asks for them (`parts`), the raised syntax error
(`error: "syntax"`) and the data-model error with its type
(`error: "data-model"`, `error_type`).

## Syntax

The grammar is the specification's ABNF (`message.abnf`): messages are a
simple pattern or a complex message (declarations, then a quoted pattern
`{{ … }}` or a matcher); placeholders are expressions (`{ $var }`,
`{ |quoted literal| }`, `{ unquoted-literal }`, `{ $var :fn opt=val }`,
`{:fn opt=val }`) or markup (`{#tag}`, `{#tag/}`, `{/tag}`); expressions
and markup take `@attributes`, `:namespace:` identifiers and options;
names are the full Unicode name-start/name-char ranges with optional
edge bidi marks, compared canonically (NFC).

- **Literals**: quoted `|…|` (escapes `\\ \{ \| \}` only) and unquoted
  `1*name-char` (`{world}`, `{+}`, `{🥔}`, `{0e1}`). A literal with no
  function is always a string; a number is a literal matching
  `number-literal` passed to a number function.
- **Whitespace**: `s` (required) and `o` (optional) per the ABNF — SP,
  HTAB, CR, LF, U+3000, with the bidi marks/isolates allowed around them.
  A simple message's whitespace is content; a complex message's leading
  and trailing whitespace is not.
- **Declarations**: `.input {$x}`, `.input {$x :fn opt=val}` (variable
  expressions only), `.local $x = {expr}` (whitespace required after
  `.local`). A placeholder may reference a param that has no `.input`
  declaration (an implicit input).
- **Matcher**: `.match $sel …` with one or more variable selectors and
  variants `key … {{pattern}}` (`*` is the catch-all; literal keys,
  quoted or unquoted, compare by NFC string value).

## The data model (validation)

A message that is not well-formed raises the leg's **syntax error**. A
well-formed message that violates the specification's data model raises
the **data-model error**, whose `type` names the specification's error:

- `duplicate-declaration` — a variable declared twice, a declaration
  binding a variable that appeared in a previous declaration, or a
  declaration referring to its own variable (in the function of an
  `.input` expression, or anywhere in a `.local` expression);
- `duplicate-option-name` — the same option identifier twice in one
  expression's or markup's options;
- `duplicate-variant` — two variants with canonically equal key lists;
- `missing-fallback-variant` — no variant with only catch-all keys;
- `missing-selector-annotation` — a selector not annotated (directly or
  through its declaration's operand) by a function;
- `variant-key-mismatch` — a variant whose key count differs from the
  selector count.

## Expression resolution, options, fallbacks

Resolution is call-by-need (each declaration and expression evaluates at
most once); the scope is the params plus the message's declarations. An
option value resolves to a literal or a variable's unwrapped value;
several functions require literal option values (`select`, the date
options). `u:` options (`u:dir`, `u:id`) are processed before a function
handler sees the options and are not passed to it.

The **fallback shapes** (a recoverable failure's formatted text):

| failure | fallback | example |
|---|---|---|
| unresolved variable | `{$name}` | `{$x}` |
| expression, literal operand | `{|literal|}` (with `\` and `\|` escaped) | `{|42|}` |
| expression, variable operand | `{$name}` | `{$x :number}` |
| expression, no operand | `{:fn}` | `{:number}` |

Errors emitted while selecting or formatting are **recoverable**: they
are collected as `Rhoella::MF2::Issue` values (`type`, `message`) in the
`errors:` array a caller passes (the legs expose the same list), and the
formatting continues with the fallback value. The emitted types are the
specification's: `unresolved-variable`, `unknown-function`,
`bad-operand`, `bad-option`, `bad-selector`, `bad-variant-key`.

## Default functions

| function | operand | summary |
|---|---|---|
| `:number` | numeric | intl-NumberFormat semantics over the sealed CLDR number symbols/patterns of the locale; options `select`, `signDisplay`, `useGrouping`, `minimumIntegerDigits`, `minimumFractionDigits`, `maximumFractionDigits`, `minimumSignificantDigits`, `maximumSignificantDigits`, `trailingZeroDisplay`, `roundingPriority`, `roundingIncrement`, `roundingMode` |
| `:integer` | numeric | `:number` rounded to an integer (its resolved value *is* the integer); discards the operand's fraction options |
| `:percent` | numeric | value × 100 for formatting and selection, the locale percent pattern; selection is always `plural` |
| `:offset` | numeric | `add=…` or `subtract=…` (exactly one digit-size option); inherits the operand's formatting options |
| `:currency` | numeric + `currency=XXX` (or a currency operand) | the locale currency pattern; `currencyDisplay` symbol/narrowSymbol/code/name/never, `currencySign`, `fractionDigits` (default: the currency's CLDR digits), the number options; not a selector |
| `:date`, `:time`, `:datetime` | an ISO date/time literal (or a date operand) | `fields`/`length`, `precision`, `dateFields`/`dateLength`/`timePrecision`, `timeZoneStyle`, `hour12`; the locale's CLDR date skeletons and calendar symbols |
| `:string` | any | the operand as a string; an unresolved operand is the empty string |
| `:spellout`, `:ordinal` | integer | rhoella's RBNF functions over the sealed CLDR package |

A numeric operand is a number literal (`number-literal`), a numeric
param, or the numeric resolved value of another number function; anything
else is a **bad-operand**. Options are validated (enum values, digit-size
options `0`–`99`, the rounding increments) — an invalid value is a
**bad-option** and the option is ignored; `select` set by a variable, or
carried by an operand, is a bad-option and the resolved value does not
support selection.

**Number selection** (`.match` on a `:number`/`:integer`/`:offset`/
`:percent` selector): exact match against the serialized value first
(`1` matches the key `1`, and the `one` keyword for `plural` — the
default — or `ordinal` selection); a numeric key beats a keyword key,
a keyword beats `*`; any other key is a **bad-variant-key**. `:string`
selects by NFC string equality. A selector whose resolved value is not
selectable (a fallback, `:currency`, a `select=$var` value, …) is a
**bad-selector** and matches only `*`.

## The Default Bidi Strategy

`bidi_isolation: :default` (the default for a string result) wraps the
placeholder values that need isolation per the specification's Default
Bidi Strategy: LRI/RLI around LTR/RTL values that differ from the message
direction (or carry a `u:dir` other than `inherit`), FSI around values of
unknown direction. The message direction is the locale's CLDR layout data
(`character_order`; `und` maximizes to the likely subtags); values are
LTR for numbers, unknown for strings and literals unless `u:dir` says
otherwise (`ltr`, `rtl`, `auto`, `inherit` — `inherit` does not isolate).
`bidi_isolation: :none` disables the marks. Markup formats as the empty
string in a string result.

## Parts

`mf2_format_parts` returns the structured result: `text` parts, `markup`
parts (`kind` `open`/`standalone`/`close`, `name`, `options`, `id`),
`bidiIsolation` parts and one value part per expression — a `string`
part (`value`, `locale`, `dir`, `id`), a `number` part (`locale`, `parts`
— the intl formatToParts list), a `datetime` part, or a `fallback` part
(`source`).

## Custom functions

A `functions:` registry extends the default registry (a host entry
overrides a default of the same name). A host callable is
`call(value, **options)` with the `locale` option always supplied — its
String result formats the placeholder; or an object responding to
`resolve(operand, options, ctx)` returning a `Rhoella::MF2::Value`
(`StringValue`, `NumberValue`, `FallbackValue`, …) when selection or
directionality matters.

## Conformance

- **The official suite** — `tools/mf2_conformance.rb` runs every case of
  `unicode-org/message-format-wg`'s `test/tests/*.json` at the pinned
  commit with the suite's own assertions (`exp`, `expParts`, `expErrors`
  in order — and none when the suite expects none; the test-only
  functions `:test:function`/`:test:select`/`:test:format` are provided
  by the runner): **462 / 462 cases** (259 string assertions, 20 parts
  assertions, 462 error assertions). The report is
  `docs/messageformat2-conformance.md`, and its machine-readable form is
  `docs/messageformat2-conformance.json` (schema
  `rhoella-mf2-conformance/1`: per-test pass/fail, per file, per leg and
  the totals — deterministic; `ruby tools/mf2_conformance.rb --json`
  prints it and `--check` regenerates it and requires the committed file
  byte-identical, a CI gate). `docs/mf2-migration.md` is the adoption
  and migration guide (what MF2 is, where the ecosystem stands, ICU MF1
  and Fluent mappings). The suite is vendored at
  `testsuite/mf2/` (the 16 files byte for byte with a commit+sha256
  manifest, `tools/vendor_mf2_suite.rb` re-vendors and `--check`
  verifies; the rhoella-testsuite snapshot v0.1.18 carries the same copy
  for the three runtime legs), and `tools/mf2_upstream_watch.rb` (the
  `upstream watch` workflow) reports drift against
  `message-format-wg` main and the next `cldr-json` release without
  gating.
- **The oracle** — `tools/mf2_oracle.rb` →
  `testsuite/fuzz/mf2-oracle.json` (`version: 2`, 185 cases) is the
  fleet's shared expectation: every leg replays it with identical results
  (`spec/mf2_spec.rb`, `tests/mf2.rs`, `test_mf2.ts`, `test_mf2.py`).
