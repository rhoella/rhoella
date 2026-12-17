# The number config, plural rules and the RBNF stack

`rhoella#35` (the number config), `rhoella-cldr#1` (the symbol bake), `rhoella#36`
(the renderer removal), `rhoella#73` (ruleset discovery), `rhoella#187` (plural
ranges). This document specifies: the per-locale number records and the derived
`number_format` shape, the `NUMBER` Fluent function, the CLDR plural-rule
engine, the plural-ranges table, and the RBNF evaluator behind
`spellout`/`ordinal`. Numbers themselves render in **plurimath** — everything
here is the config and the vocabulary a renderer consumes.

## The number boundary (normative)

rhoella#36, owner ruling 2026-12-03:

- rhoella owns: `number_symbols(locale)` (raw), `number_format(locale)`
  (derived), `plural_category`/`plural_rules`, `spellout`/`ordinal`/`rbnf_*`
  (vocabulary selection), and localized unit/currency/date vocabularies whose
  `{0}` placeholders stay the host's.
- plurimath owns: rendering a number to a localized string and substituting it
  into a pattern's `{0}`.
- FORBIDDEN: re-introducing `render_number`, `Rhoella::Profiles`, the
  `resolve*` family, or any napi/PyO3 equivalent. `rhoella-dictionaries` is
  deprecated (0.1.1 on all registries; the repo is archive-ready) — its
  number-profile renderer was removed at 0.3.0.

## `number_symbols(locale)` — the raw record

One artifact (`number-symbols.json`, 28,017 bytes at CLDR 49) keys locales to
records baked from `cldr-numbers-full`'s **latn** symbols plus the standard
patterns:

```json
"en": {
  "cldr_release": "49.0.0", "locale": "en",
  "default_numbering_system": "latn",
  "symbols": { "decimal": ".", "group": ",",
               "plusSign": "+", "minusSign": "-", "percentSign": "%" },
  "minimum_grouping_digits": "1",
  "decimal_pattern":  "#,##0.###",
  "percent_pattern":  "#,##0%",
  "currency_pattern": "¤#,##0.00"
}
```

- `symbols` are the locale's **latn** signs (fr: decimal `","`, group
  `" "`, minus `"‑"`; these are baked bytes — fr's group separator is U+202F
  narrow no-break space and must survive byte-exactly).
- `decimal_pattern` is the standard decimal format pattern; `percent_pattern`
  and `currency_pattern` arrived in the 0.2.7 bake (rhoella#77). `¤` (U+00A4)
  is the currency placeholder — **the host fills it** (or plurimath does); the
  package substitutes nothing.
- `minimum_grouping_digits` is CLDR's `minimumGroupingDigits` verbatim (a
  string; `number_format` coerces to Integer).
- Unknown locale → `nil` through the subtag ladder (`"no"` → `nil`).

## `number_format(locale)` — the derived record (the plurimath surface)

`number_format` is the one number surface the engine keeps (rhoella#35): the
raw record with the patterns restructured and the grouping sizes read off the
decimal pattern:

```ruby
def number_format(locale)
  record = number_symbols(locale) or return nil
  pattern = record["decimal_pattern"]
  record.reject { |key, _| key.end_with?("_pattern") }.merge(
    "minimum_grouping_digits" => record["minimum_grouping_digits"].to_i,
    "patterns" => { "decimal"  => pattern,
                    "percent"  => record["percent_pattern"],
                    "currency" => record["currency_pattern"] },
    "grouping" => grouping_sizes(pattern),
  )
end
```

```json
{ "cldr_release": "49.0.0", "locale": "en",
  "default_numbering_system": "latn",
  "symbols": { "decimal": ".", "group": ",", "plusSign": "+",
               "minusSign": "-", "percentSign": "%" },
  "minimum_grouping_digits": 1,
  "patterns": { "decimal": "#,##0.###", "percent": "#,##0%",
                "currency": "¤#,##0.00" },
  "grouping": { "primary": 3, "secondary": null } }
```

Grouping derivation (`grouping_sizes`): split the pattern at `"."`, take the
integer side, split at `","`, count the digits (`#`/`0`) per run. The LAST run
is `primary`; the run before it is `secondary` **only when it is a fixed size
greater than one**:

| pattern | primary | secondary |
|---|---|---|
| `#,##0.###` | 3 | `nil` |
| `#,##,##0.###` (hi, bn) | 3 | 2 |
| `#0.###` | 1 | `nil` (no group separator at all) |

A consumer renders grouping only when the integer part is long enough:
`int_digits >= primary + minimum_grouping_digits` (en: 4 digits group, 3 do
not — `minimumGroupingDigits: 1` means "don't group a number shorter than the
group width itself").

## Numbering systems — the registry and the per-locale defaults

`rhoella#218` — the CLDR **numbering systems** family: one global artifact
`numbering-systems.json` (19,281 bytes at CLDR 49) baked by
`tools/bake_numbering_systems.rb` from `cldr-core` supplemental
`numberingSystems.json` plus `cldr-numbers-full`'s per-locale `numbers.json`:

```json
{ "cldr_release": "49.0.0",
  "systems": {
    "latn":  { "type": "numeric", "digits": "0123456789" },
    "arab":  { "type": "numeric", "digits": "٠١٢٣٤٥٦٧٨٩" },
    "roman": { "type": "algorithmic", "rules": "roman-upper" },
    "hans":  { "type": "algorithmic", "rules": "zh/SpelloutRules/spellout-cardinal" },
    … 97 systems … },
  "locales": {
    "en": { "cldr_release": "49.0.0", "locale": "en",
            "default_numbering_system": "latn",
            "other_numbering_systems": { "native": "latn" } },
    "zh": { "locale": "zh", "default_numbering_system": "latn",
            "other_numbering_systems": { "native": "hanidec",
                                         "traditional": "hans",
                                         "finance": "hansfin" } },
    … 96 baked locales … } }
```

- **`systems`** — the 97-system registry: 78 numeric (the 10-character
  `digits` string, astral-plane digits included: `adlm`, `ahom`, `bhks`, …)
  and 19 algorithmic (the RBNF `rules` reference — a ruleset name like
  `roman-upper` or an explicit `locale/group/ruleset` path like
  `zh/SpelloutRules/spellout-cardinal`).
- **`locales`** — per baked locale the `default_numbering_system` id (from
  `numbers.json`'s `defaultNumberingSystem`: `en` → `latn`, `bn` → `beng`,
  `fa` → `arabext`, `mr` → `deva`, `my` → `mymr`) and the
  `other_numbering_systems` map (`native` on every locale; `traditional`
  for `ja`, `zh`, `zh-Hant`, `el`, `he`, `hy`, `ka`, `ta`; `finance` for
  `ja`, `zh`, `zh-Hant`). The subtag ladder applies (`en-US` → `en`,
  recorded in `inherited_from`).

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.numbering_system("arab")     # { "type" => "numeric", "digits" => "٠١٢٣٤٥٦٧٨٩" }
Rhoella.numbering_system("roman")    # { "type" => "algorithmic", "rules" => "roman-upper" }
Rhoella.numbering_system("nope")     # nil
Rhoella.numbering_systems            # the whole 97-code registry map
Rhoella.default_numbering_system("bn")   # "beng"
Rhoella.other_numbering_systems("zh")    # { "native" => "hanidec", "traditional" => "hans",
                                         #   "finance" => "hansfin" }
```

- `numbering_system(code)` — the registry record for a code; unknown code → nil.
- `numbering_systems` — the whole registry map (code → record).
- `default_numbering_system(locale = "en-US")` — the locale's default
  numbering-system id through the subtag ladder; unknown locale → nil.
- `other_numbering_systems(locale = "en-US")` — the `native`/`traditional`/
  `finance` map through the subtag ladder; unknown locale → nil.

**Oracle**: `tools/numbering_systems_oracle.rb` — **312 cases**: the 97
system records, 5 unknown codes, 96 locales × (default + other), 7 ladder
locales, 2 unknown locales — plus the whole registry map. Consumed as
`numbering-systems-oracle.json` by `rhoella-rs/tests/numbering_systems.rs`,
`rhoella-ts/test_numbering_systems.ts`, and
`rhoella-py/test_numbering_systems.py`; the port fixtures are all-from-tag
at rhoella-cldr **v0.2.28**.

## The `NUMBER` Fluent function

`Functions::DEFAULT["NUMBER"]` — Fluent NUMBER semantics over decimal-string
math (no Float artifacts):

```ftl
unread-emails = You have { NUMBER($count) } unread emails.
price       = { NUMBER($price, minimumFractionDigits: 2) }
de-price    = { NUMBER($price, locale: "de") }
```

Algorithm (the reference, `reference/ruby/rhoella.rb`):

1. Parse the value with `/\A(-?)(\d+)(?:\.(\d+))?\z/` against `value.to_s.strip`
   — anything else raises `FunctionError("NUMBER expects a number, got
   #{value.inspect}")` (rendered as the `NUMBER()` fallback).
2. Rounding: half-up at `maximumFractionDigits` (default 3) — concatenate
   `int + frac.ljust(max_frac, "0")`, look at the first dropped digit, `+= 1`
   when it is ≥ `"5"`. Then strip trailing zeros, pad to
   `minimumFractionDigits` (default 0), clamp `max_frac ≥ min_frac`, pad the
   integer side to `minimumIntegerDigits` (default 1).
3. Grouping: unless `useGrouping: "false"`, group the integer side every
   `group_width` digits (the decimal pattern's primary size) when
   `int_str.length >= width + minimum_grouping_digits`.
4. Signs: **without `locale:` the package is never touched** (`"."`, `","`,
   `"-"` hard defaults). **With `locale:`,** the decimal/group/minus signs
   come from the package's record and a locale the package lacks raises
   `CldrError` naming the carried set — inside a render there is no caller to
   hand a nil to (loud, never silently en-US).

The same decimal-string math is the RBNF evaluator's `=#,##0=` renderer
(three-digit grouping, half-up, integer magnitudes only).

## `plural_category` / `plural_rules` — the CLDR rule engine

`plural-rules.json` (15,906 bytes) carries both tables:

```json
{ "cldr_release": "49.0.0",
  "cardinal": { "en": { "one": "i = 1 and v = 0", "other": "" },
                "ar": { "zero": "n = 0", "one": "n = 1", "two": "n = 2",
                        "few": "n % 100 = 3..10", "many": "n % 100 = 11..99",
                        "other": "" } },
  "ordinal":  { … } }
```

Entries are the compact CLDR rule bodies with the `@integer`/`@decimal`
sample comments stripped, in CLDR canonical evaluation order (zero, one, two,
few, many, other). `"other"` is implicit — CLDR never lists a rule for it —
and is the fallback when no rule matches.

### Operands (TR35)

`operands_for(number)` parses `/\A-?(\d+)(?:\.(\d+))?\z/`:

| operand | meaning | `"1.20"` |
|---|---|---|
| `n` | absolute value (Rational) | `6/5` |
| `i` | integer digits, leading zeros stripped | `1` |
| `v` | visible fraction digits (trailing zeros KEPT) | `2` |
| `w` | fraction digits without trailing zeros | `1` |
| `f` | fraction digits as integer (with trailing zeros) | `20` |
| `t` | fraction digits without trailing zeros | `2` |
| `e` / `c` | exponent (Fluent numbers carry none) | `0` |

Non-numeric input yields `nil` operands → `rule_match?` is false → `"other"`.

### Rule grammar (the matching subset)

```
condition  := and_condition ('or' and_condition)*        # disjunction of conjunctions
and_condition := relation ('and' relation)*
relation   := operand ('%' mod_value)? ('=' | '!=') value
value      := range_list (',' range_list)*
range_list := (integer | decimal | integer '..' integer)
```

Implemented by `rule_match?` (split at `@`, then `or`/`and`) and
`relation_match?` (`/\A\s*([niwvftec])\s*(?:%\s*(\d+))?\s*(!?=)\s*(.+?)\s*\z/`,
value side through `range_list` with inclusive `Range`s over `Rational`).
This is the FULL compact grammar CLDR's tables use — `n % 100 = 3..10, 13`
and `i = 1 and v = 0` both parse.

### Evaluation

```ruby
def self.category(number, locale = "en", type = :cardinal)
  rules = RULES[language(locale)] || Cldr.plural_rules(language(locale), type: type)
  return "other" unless rules
  operands = operands_for(number)
  rules.each { |category, rule| return category if rule_match?(rule, operands) }
  "other"
end
```

- Locale collapse: `language(locale)` splits on `[-_]` and keeps the first
  subtag — CLDR plural rules are language-level, unlike the data families'
  full-ladder resolution.
- `PluralRules::RULES` is the pluggability contract: an entry wins over the
  package, letting a host pin or patch a locale without re-baking.
- The same engine is the SELECT arm for numeric selectors: `{ $count -> }`
  with a numeric selector resolves variant keys through
  `plural_category(count, bundle_locale)`; non-numeric selectors fall back to
  exact string matching on the rendered value.

`Rhoella.plural_category(number, locale, type)` and the ports'
`pluralCategory(...)` expose this directly.

## `plural_range` — the CLDR plural-ranges table

The TR35 plural-ranges rule for range phrasing (rhoella#187): when a phrase
covers a range ("1–2 days", "1–5 days", "3–5 days"), the plural form is
selected by a table keyed on the `<start, end>` pair — not by the endpoint
alone. `plural-ranges.json` (9,260 bytes at CLDR 49) carries the 92
language-level CLDR tables from `cldr-core` supplemental `pluralRanges.json`
(the CLDR keys `pluralRange-start-X-end-Y` folded to `X+Y`):

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": { "one+other": "other", "other+one": "other", "other+other": "other" },
    "ru": { "one+few": "few", "one+many": "many", "one+one": "one",
            "one+other": "other", "few+few": "few", … },
    "ja": { "other+other": "other" } } }
```

The table is sparse by design: a pair not listed falls to the TR35 default —
"If there is no value for a <start, end> pair, the default result is end" —
so the surface never returns `nil`.

```ruby
Rhoella.plural_range(1, 2, "en")          # "other"  (one+other)
Rhoella.plural_range(1, 2, "ru")          # "few"    (one+few)
Rhoella.plural_range(1, 5, "ru")          # "many"   (one+many)
Rhoella.plural_range(0, 1, "ar")          # "zero"   (zero+one)
Rhoella.plural_range("one", "one", "en")  # "one"    (one+one is absent → the default: the end category)
```

`plural_range(start, stop, locale = "en-US")` in Ruby (the second parameter
is the TR35 `end`; the ports name it `end`):

- `start` and `stop` are each a **number** (Numeric or a numeric string — the
  category derives through the plural rules for the locale) or a **category
  name** (Symbol or string). An unknown category name is loud:
  `unknown plural category "bogus"`.
- Locale resolution through the subtag ladder (`en-US` → `en`, `ru-RU` → `ru`).
- Locales the table lacks — the four baked locales with no CLDR table (`bo`,
  `eo`, `mt`, `xh`) and unknown locales — fall to the default: the end
  category (for a number, its plural category in the locale — Maltese
  `plural_range(1, 2, "mt")` is `"two"`, not `"other"`).
- The 4,932-case oracle (`tools/plural_ranges_oracle.rb`) pins all 96 baked
  locales × 36 category pairs + 12 numeric pairs, the ladder locales and the
  no-table edges.

## `spellout` / `ordinal` — the RBNF surfaces

```ruby
Rhoella.spellout(42)                        # "forty-two"        (en-US)
Rhoella.spellout(42, locale: "ja")          # "四十二"
Rhoella.ordinal(1)                          # "first"
Rhoella.spellout(2024, ruleset: "spellout-numbering-year")  # "twenty twenty-four"
```

- Inputs are integers or DECIMALS (rhoella#170, the fraction subset). A
  decimal is given as canonical decimal text (`"3.5"`, `"-0.25"`) or a
  finite float, and becomes a Decimal value: trailing zeros are stripped
  (`"3.50"` == `"3.5"`; `"1.0"` is the integer 1). A non-number raises
  `UnsupportedRuleError("not a number: #{number.inspect}")`, and a decimal
  in a ruleset with no applicable fraction rule raises `UnsupportedRuleError`
  (`no fraction rule for ... in <ruleset> (x.x, 0.x or x.0)`).
- Ruleset addressing: `"spellout-cardinal"` / `"spellout-ordinal"` map through
  the artifact's `roles` (the bake resolved each locale's CITATION ruleset —
  masculine where CLDR genders them, e.g. it "spellout-ordinal-masculine");
  any other baked ruleset is addressable by bare name (`%`/`%%` prefixes
  stripped), reached across `OrdinalRules` then `SpelloutRules`.
- Unknown ruleset → `CldrError("ruleset X not found for this locale (roles:
  …)")`; locale outside the rbnf family → `CldrError("no baked rbnf data for
  locale X (package carries: …; extend LOCALES in tools/bake_cldr.rb and
  re-bake)")`.

### `rbnf_rulesets(locale)` — discovery

```ruby
Rhoella.rbnf_rulesets("en")
# { "roles"    => { "cardinal" => "spellout-cardinal", "ordinal" => "spellout-ordinal" },
#   "rulesets" => ["spellout-cardinal", "spellout-number", "spellout-numbering",
#                  "spellout-numbering-year", "spellout-ordinal", "spellout-ordinal-verbose"] }
```

The rulesets list is the baked groups' single-`%` entries with prefixes
stripped, `OrdinalRules` then `SpelloutRules`, deduplicated. Private `%%`
rulesets are excluded: they are mid-word glue (`%%2d-year` renders "oh-" on
direct entry) — reachable through references in rule bodies, never listed.
A locale the rbnf family lacks is LOUD here (the family's law: discovery is
catalog-addressable data; silence would make a UI hide an entire locale).

### The evaluator subset (TR35 RBNF)

The artifact stores rule sets verbatim, keys = CLDR base values, bodies cut
at the first `;` (multi-variant rules like `"a; b; fem;gen"` render the
citation variant only). The evaluator implements:

| feature | syntax | semantics |
|---|---|---|
| base selection | `"0"`, `"1000"`, `"11000/1000"` | highest base ≤ value; `/radix` sets the rule's radix |
| special keys | `-x`, `x.x`, `0.x`, `x.0`, `Inf`, `NaN` | `-x` selected for negatives; the fraction keys select decimals (see the fraction subset below); `Inf`/`NaN` never selected |
| `<<` | quotient substitution | `value / divisor` re-rendered (divisor = highest radix power ≤ base, ICU float math verbatim) |
| `>>` | remainder substitution | `value % divisor` re-rendered; under `-x`, the magnitude |
| `=%set=` | by-reference | re-render the whole value through `set` (or a decimal format `=#,##0=`) |
| `[optional]` | brackets | included unless the value is an even multiple of the divisor |
| `[left\|right]` | TR35 alternative | the pipe's RIGHT side renders when the bracket is omitted |
| `$(cardinal,one{…}few{…}other{…})$` | plural substitution | category of `value / divisor` through `PluralRules` |

Worked example — en `%spellout-cardinal`, 2024 → rule base 2000
`"two thousand[ >>]"`: not an even multiple of 1000, so the bracket renders;
`>>` renders `24` through the same set → `"twenty thousand"` … resolved as
`"two thousand twenty-four"`. The booster-pair rule: a rule with exactly two
substitutions whose base is NOT a multiple of its divisor hands an
even-multiple value to the PREVIOUS rule (en `%%2d-year`-style pairs).

### The fraction subset (rhoella#170)

A DECIMAL value (one with a nonzero fraction part) selects, in order:
`-x` when negative; the PROPER fraction rule `0.x` when 0 < value < 1; the
IMPROPER fraction rule `x.x` (any fractional value — ICU's selection picks
the improper rule for 0 < value < 1 too when no `0.x` exists); the default
rule `x.0`; otherwise the loud `UnsupportedRuleError` above. Everything else
(integer selection) is unchanged.

Inside a fraction rule:

| token | fraction meaning |
|---|---|
| `<<` (or `<%set<`) | the INTEGRAL part, re-rendered through the (referenced) set — `en "3.5"` → "three" |
| `>>` without a reference | the fraction DIGITS one at a time through the same set, space-joined — `en "123.456"` → "four five six" |
| `>%set>` | that set becomes a FRACTION RULE SET: the rule whose base value is the closest denominator for the fraction (the ICU LCM distance search; two consecutive same-base rules give the numerator-1 form the first, the rest the second) is rendered with the numerator = fraction × base — `uk "0.5"` → "пʼять десятих" |
| `=%set=` | re-render the whole Decimal through the referenced set |
| `=pattern=` | the decimal pattern with its fraction width (the `0`s the minimum, `0`/`#` the maximum; digits are taken left to right) — `hy` `=0.0=` renders "3.5" |
| `$(…)…$` | the plural category of the decimal literal (in a fraction rule set, of the numerator) |
| `[optional]` | a fraction number is never an even multiple of the divisor — the left branch renders |

A fraction rule set rule's `<<` is the numerator (fraction × the rule's
base); its plural substitution is the category of the numerator.

**Unsupported raises.** `<<`/brackets/`=X=` inside `-x`, nested brackets, an
unclosed `[`, an unknown ruleset reference, and a decimal in a ruleset
carrying no fraction rule → `UnsupportedRuleError < Rhoella::Error` — never
silently wrong (the normative-output law). The evaluator parses bodies into
`[:text]/[:sub]/[:optional]` trees with a single regex tokenizer; a bare
decimal pattern outside `=` is plaintext (ICU's spellout rules never rely on
it).

## The `SPELLOUT` / `ORDINAL` / `LIST` registered functions

The default registry carries the locale-aware builtins alongside `NUMBER`;
each takes the rendered positional argument plus named string options:

```ftl
invoice-total = Total: { SPELLOUT($amount, locale: "de") } Euro.
step          = The { ORDINAL($n) } step.
winners       = { LIST($names, conj: "and") }
```

| function | argument law | options | failure surface |
|---|---|---|---|
| `NUMBER` | decimal string | `locale`, `minimumFractionDigits`, `maximumFractionDigits`, `minimumIntegerDigits`, `useGrouping` | `FunctionError` → `NUMBER()` fallback; `CldrError` when `locale:` names a locale the package lacks |
| `SPELLOUT` | integer (string or numeric) | `locale` (default `"en-US"`), `ruleset` (default `"spellout-cardinal"`) | `FunctionError` for non-numbers; `CldrError` for unknown locale/ruleset/unsupported rule syntax |
| `ORDINAL` | integer | `locale`, `ruleset` (default `"spellout-ordinal"`) | same as SPELLOUT |
| `LIST` | array variable (or a literal string of the `", "`-joined shape) | `locale`, `conj` (`and`/`or`/`unit`), `style` (`"standard"`) | `FunctionError` never; `CldrError` for an unknown conj/style; missing locale → the bare `", "` join |

The function receives ALREADY-RENDERED arguments: an array variable arrives as
its `", "`-joined string (fluent.js semantics) and `LIST` splits it back apart
— that join convention IS the interface, so a literal `"a, b, c"` behaves
identically to a list variable. `SPELLOUT`/`ORDINAL` run `integer!` (a
`"1.5"` argument is `FunctionError("expects an integer, got \"1.5\"")`), which
keeps the Fluent-function failure shape (`FN()` fallback) distinct from the
direct-API failure shape (raise) — a catalog typo degrades to a visible
placeholder, it does not abort the render.

Worked `NUMBER` trace — `{ NUMBER("1234.567", locale: "de",
minimumFractionDigits: 2) }`: parse → sign `""`, int `"1234"`, frac `"567"`;
rounding at `maximumFractionDigits` 3 keeps `1234.567` (first dropped digit
absent); strip trailing zeros → `"567"`; pad to `min_frac` 2 → `"567"`;
grouping with de symbols (group `"."`, width 3, `minimum_grouping_digits` 1)
transforms `int_str` `"1234"` → `"1.234"`; decimal sign `","` joins `frac_str`
`"567"` → `"1.234,567"`.

## Ports

- **rs**: `rhoella::spellout(number: i128, locale, ruleset)`,
  `ordinal`, `rbnf_rulesets`, `plural_category`, `plural_range`,
  `number_format`, `number_symbols` — `Result<Option<_>, FluentError>` for
  the quiet tier, `Result<_, FluentError>` for loud; the evaluator mirrors
  the reference's message set byte-for-byte.
- **ts**: `spellout`, `ordinal`, `rbnfRulesets`, `numberSymbols`,
  `numberFormat`, `pluralCategory`, `pluralRange` — `null` for the quiet
  tier; the napi routing table (`NATIVE_CLDR_METHODS`) asserts each surface
  routes to its `cldr*` addon export (the guard-by-name defect is structural
  now).
- **py**: `spellout`, `ordinal`, `rbnf_rulesets`, `number_symbols`,
  `number_format`, `plural_category`, `plural_range` — `None` quiet;
  `_native_call` prefers the PyO3 addon, falls back to pure Python.
- **Parity**: `tools/number_format_oracle.rb` (25 derived-record cases),
  the RBNF oracle (14,920 cases, zero unsupported rows), the RBNF-fractions
  oracle (`tools/rbnf_fractions_oracle.rb`: 5,360 cases over 90 locales ×
  public rulesets × 4 fractional samples — 3,028 rendered, 2,332
  UnsupportedRuleError rows for rulesets with no fraction rule), the
  plural-ranges oracle (`tools/plural_ranges_oracle.rb`: 4,932 cases), and
  the shared parse-error vectors pin all of it per leg.

## Acceptance

1. `number_format` matches the oracle across all 25 records per leg, including
   the hi/bn secondary grouping and the `no`→`null` row.
2. Plural categories: `plural_category(1,"en")=="one"`,
   `plural_category(0,"en")=="other"`, `plural_category("1.20","en")=="other"`
   (v≠0 defeats `i = 1 and v = 0`), `plural_category(3,"ar")=="few"`,
   `plural_category(100,"ar")=="other"` (`100 % 100 = 0` matches no ar rule),
   `plural_category(11,"ar")=="many"` — the oracle pins the full set.
3. spellout goldens per locale incl. ja 四十二, the ordinal roles (it→
   masculine), ruleset-year addressing, the fraction subset (`en 1.5` →
   "one point five", `uk 0.5` → "пʼять десятих", `ja 3.5` → "三・五") and the
   loud `no fraction rule for …` message.
4. `rbnf_rulesets` excludes `%%`, includes roles, for all 90 rbnf locales.
5. Plural ranges: `plural_range(1,2,"ru")=="few"`, `plural_range(1,5,"ru")=="many"`,
   `plural_range(0,1,"ar")=="zero"`, `plural_range("one","one","en")=="one"`
   (the TR35 end-category default), `plural_range(1,2,"xx")=="other"` — the
   4,932-case oracle pins the full set.
6. `NUMBER` grouping honors `minimum_grouping_digits` with localized symbols
   (fr `1 234,5` with U+202F group).

## Not in scope

- Rendering numbers (plurimath — the boundary above).
- CLDR `DurationRules` and per-numbering-system spellout variants — CLDR 49
  carries neither (verified: no DurationRules file in the RBNF package, no
  numbering-system-qualified spellout rulesets); the root
  `NumberingSystemRules` group (algorithmic numerals) is not baked.
- Currency/units amount composition — see `units-and-currencies.md`; the
  patterns are vocabulary, the renderer fills `{0}`.
