# The Node `Intl` differential gates — ICU as the oracle

`rhoella/rhoella-rs#126` (the differential-oracle half). The collation
gate already drives ICU (`tools/collation_gate_tailored.rb`); the
number, date and plural surfaces had no ICU differential. This document
specifies the three gates, the corpora, the rulings, and the observed
evidence.

| gate | subject (rhoella config) | oracle (Node `Intl`, full ICU) |
|---|---|---|
| plural | `Rhoella.plural_category`, `Rhoella::Cldr.plural_rules` | `Intl.PluralRules` (cardinal + ordinal) |
| number | `number_symbols_for(locale, default ns)`, `number_format`, `numbering_system(s)`, `currency_symbol` (standard + narrow), `currency_name`, `currency_fraction` | `Intl.NumberFormat` (`format`/`formatToParts`/`resolvedOptions`), `Intl.DisplayNames(type: currency)` |
| date | `date_pattern` (date/time/datetime × 4 widths), `date_skeleton` (12 skeletons), `calendar_symbols` (gregorian: months, days, dayPeriods, eras), `day_period` / `day_period_rules`, `date_field_name`, `time_zone_name(Etc/UTC)` | `Intl.DateTimeFormat` (`dateStyle`/`timeStyle`/`dateStyle+timeStyle`, option-derived skeletons, `era`, `dayPeriod: "long"`), `Intl.DisplayNames(type: dateTimeField)` |

Files: `tools/intl_oracle_icu.mjs` (the Node oracle — reads one job on
stdin, returns `{meta, result}`), `tools/intl_differential_gate.rb`
(the Ruby driver: corpora, config renderers, comparison, ruling
classification), `tools/intl_differential_rulings.json` (the ruling
data — the documented known-difference ledger).

## Running

```sh
ruby tools/intl_differential_gate.rb                  # all three gates
ruby tools/intl_differential_gate.rb plural           # or number / date
INTL_GATE_LOCALES=en,de,ja ruby tools/intl_differential_gate.rb
INTL_GATE_STRICT=1 ruby tools/intl_differential_gate.rb   # findings fail too
INTL_GATE_SKIP=1 ruby tools/intl_differential_gate.rb     # skip (exit 0)
ruby tools/intl_differential_gate.rb --dump-diffs     # every diff record as JSON
```

- Requires Node ≥ 18 with **full ICU** (the gate checks
  `process.versions.icu`, `Intl.PluralRules.supportedLocalesOf` and a
  non-ASCII `Intl.NumberFormat('ja')` output). Where no such Node is
  found the gate prints `SKIP` and exits 0; `INTL_GATE_REQUIRE_NODE=1`
  turns that into exit 1. `INTL_GATE_SKIP=1` skips unconditionally
  (the collation oracle's `COLLATION_ORACLE_NO_ICU=1` convention).
- `INTL_GATE_NODE` selects the node binary. `RHOELLA_CLDR_DATA` the
  sealed package (default `vendor/cldr`). The gate pins the Ruby
  reference engine (`RHOELLA_ENGINE=ruby`).
- Exit: 0 when every diff is matched by a ruling; 1 when any diff is
  **UNDOCUMENTED** (`INTL_GATE_STRICT=1`: also when a documented
  `finding` fired); 2 on a usage error.
- The gate is a local gate like the collation gate (not wired into
  CI — the host Node's ICU/CLDR release decides the drift classes).
  A run takes about a minute.

## Evidence (this run)

Node **v24.24.0**, ICU **78.3**, bundled CLDR **48.0**, Unicode 17.0;
pinned bake CLDR **49.1.0** (rhoella-cldr 0.2.49, `vendor/cldr`);
96 baked locales; run 2026-12-31.

```
intl-differential gate: Node v24.24.0 ICU 78.3 CLDR 48.0 (pinned bake CLDR 49.1.0); 96 locales

== plural gate: 58560 cases over 96 locales — pass 57859, diff 701 (drift 483, boundary 0, finding 218, UNDOCUMENTED 0)
== number gate: 9984 cases over 96 locales — pass 9747, diff 237 (drift 237, boundary 0, finding 0, UNDOCUMENTED 0)
== date gate: 6058 cases over 96 locales (97 lookup misses) — pass 5201, diff 857 (drift 723, boundary 134, finding 0, UNDOCUMENTED 0)
GATE[intl-differential]: PASS
```

The oracle is ICU 78's bundled **CLDR 48.0**; the pinned bake is CLDR
49.1.0. Most differences are that one-release drift (CLDR 49 changed
plural rules, date/time patterns, whitespace, names); every drift
entry records the CLDR 49.1 raw value on our side and what ICU 78
answers. The ruling `kind`s:

- **drift** — pinned CLDR 49.1.0 vs the oracle ICU's bundled CLDR 48.0.
- **boundary** — rhoella's boundary: config, not a formatter (the
  package carries wide-only day periods and format-context names, a
  nil lookup miss, TR35 rule selection).
- **finding** — a documented divergence of the Ruby reference engine
  from TR35/ICU. Real, observed, and recorded — open for the owner
  (a semantic change lands in all four legs at once, so this PR does
  not change the engine).

## What the gates compare

### The comparison rule

rhoella renders no numbers (the number boundary, rhoella#36) and no
dates. So the gate renders each surface through a small pattern
interpreter **from the package's own tables** — number symbols +
patterns (`NumberStyle`), LDML date patterns + `calendar_symbols`
(`DateStyle`) — and compares the resulting string byte-for-byte with
`Intl`'s. The interpreters are the gate's only assumptions:

- **Number** (`NumberStyle.render`): CLDR number pattern (positive
  subpattern before `;`), `#`/`0`/`,`/`.` placeholders, `¤` filled with
  `currency_symbol(code, locale)` (standard) and `%` with the
  `percentSign` symbol; percent scales by 100; half-expand rounding at
  the pattern's maximum fraction digits; grouping from the pattern's
  primary/secondary sizes applied when `int_digits >= primary +
  minimum_grouping_digits` (docs/number-format.md); currency fraction
  digits from `currency_fraction(code)["digits"]`; the locale's
  `currency_spacing` record inserts its `insert_between` (NBSP) where a
  letter-like symbol touches a digit; digits localised through
  `numbering_system(default_ns)["digits"]`.
- **Date** (`DateStyle.render`): LDML tokens `y yy d dd M MM MMM MMMM
  L LL LLL LLLL E EEE EEEE c cc ccc cccc cccccc h hh H HH K mm m ss s
  a B G Q q z zzzz`, quoted literals `'…'`, digits through the default
  numbering system; `a` reads `calendar_symbols(locale)` dayPeriods
  `format → wide` `am`/`pm`; `B` calls `day_period` and maps the rule
  name through the same wide table; `G` uses the abbreviated era
  (wide for `GGGG`, narrow for `GGGGG`); `z`/`zzzz` read
  `time_zone_name("Etc/UTC", locale, width: short/long, kind:
  standard)`; `L*`/`c*` (stand-alone context) read the format-context
  month/day tables (the only context `calendar_symbols` bakes —
  docs/dates.md).
- `datetime`: `date_pattern(kind: "datetime")` composes the Intl
  `dateStyle` and `timeStyle` strings through `{1}` (date) and `{0}`
  (time); the gate compares the composition with Intl's
  `dateStyle+timeStyle` output by removing the two parts and comparing
  glue (so the date and time content is judged by their own aspects).

### Corpora

- **plural** — 304 canonical decimal strings (no trailing zeros:
  `Intl.PluralRules.select` takes a Number): 0–200, magnitudes to 10¹²,
  decimals to v=3, negatives (`-1 -2 -5 -11 -21 -100 -0.5 -1.5 -2.25
  -10`); cardinal and ordinal; 96 locales. `Intl.PluralRules` is
  called with `maximumFractionDigits: 20` so no rounding interferes
  with the rule operands. Also compared: the resolved category set
  (`resolvedOptions().pluralCategories` vs the package table's keys +
  implicit `other`).
- **number** — decimal `1234567.891 0 0.5 1`; grouping `1234567890
  1234 12345` (minimum-grouping-digits: 1234 grouped iff mgd = 1);
  percent `0.25 1234.25 123456.5 0.0123`; negative `-5` (minusSign) and
  `signDisplay: "always"` `+5` (plusSign); fraction digits from the
  decimal and percent patterns vs `resolvedOptions()`; currency
  `1234.4 12345678.4` × the 14 codes every locale carries (`USD EUR
  JPY GBP CHF CNY INR RUB BRL KRW TRY XXX CAD AUD`), the standard and
  narrow (`currencyDisplay: "narrowSymbol"`) symbol parts, the
  `Intl.DisplayNames` name, and the currency fraction digits
  (`resolvedOptions` for `… KWD BHD TND CLF`, 0-, 2- and 3-digit
  currencies) vs `currency_fraction(code)["digits"]`; the numbering
  system id vs `resolvedOptions().numberingSystem`.
- **date** — two fixed instants, 2026-06-14T15:45:30Z (Sunday) and
  2026-01-05T09:05:07Z (Monday), UTC, `calendar: "gregory"`; date,
  time and datetime × full/long/medium/short; the 12 skeletons of
  `tools/date_formats_oracle.rb` ECMA-402 can express (`yMd yMMMd
  yMMMMd yMMMEd Eh EH hms Hms GyMMM yM d E` — `Eh` pinned to
  `hourCycle: "h12"`, `EH`/`Hms` to `h23`; `yQ` is excluded: ECMA-402
  has no quarter option); eras long/short/narrow; `dayPeriod: "long"`
  (`hourCycle: "h12"`) at 14 times over the 90 locales that carry a
  day-period rule table; the 9 `date_field_name` fields vs
  `Intl.DisplayNames(type: "dateTimeField")` (`week` ↔ `weekOfYear`).
  A skeleton a locale lacks in the package is a lookup miss (97).

### Boundaries and conventions (what the gate does NOT claim)

- **Gregorian only**: the date patterns and `calendar_symbols` default
  are CLDR's gregorian calendar; Intl is given `calendar: "gregory"`.
  A locale's *default* calendar may differ (fa is persian, th is
  buddhist in CLDR) — a separate surface (`calendar_preference`).
- **Default numbering system**: the number gate's subject is
  `number_symbols_for(locale, default_numbering_system(locale))`. For
  94 locales (latn) this equals `number_format(locale)`; for **bn**
  (beng) and **fa** (arabext) it differs from the latn
  `number_format` record, and the numbering-system record is the one
  ICU agrees with (bn beng percent `#,##0%` vs latn `#,##,##0%`; fa
  arabext currency `‎¤#,##0.00` without a space vs latn `‎¤ #,##0.00`).
  Alternate numbering systems (`number_symbols_for(locale, "arab")`,
  `zh` hanidec, …) are not swept.
- **`a` is rendered from the wide dayPeriods table** because the bake
  carries `format → wide` only (docs/dates.md). Where CLDR 49.1's
  abbreviated am/pm equals wide (most locales) this is exact; where it
  differs (14 locales) the gate's rendering differs from ICU's
  abbreviated token — the `date-boundary-dayperiod-width` ruling.
- **Stand-alone tokens `L*`/`c*`** read the format-context tables
  (the package bakes one context). Where CLDR 49.1's stand-alone names
  equal the format names this is exact; where they differ
  (`date-boundary-standalone-context`).
- **Short weekdays (`cccccc`)** are not baked; the renderer falls back
  to the abbreviated row (no observed diff on this run).
- **Positive amounts** are compared for percent and currency; the
  negative sign is compared through the decimal pattern's
  minusSign + amount, and the plus sign through `signDisplay:
  "always"`. Negative currency/percent patterns (the `;` subpattern)
  are not swept.
- **Time zone names** are only `Etc/UTC` standard (z / zzzz) in the
  time patterns; other zones are a separate surface (`time_zone_name`,
  `metazone_name`).
- **Not covered by these gates** (no ECMA-402 counterpart or a
  separate surface): `number_patterns` (scientific / rational / misc),
  `compact_decimal_formats`, `currency_spacing` beyond the rendered
  insertion, `display_name` (languages / scripts / territories),
  quarters, `plural_range`, RBNF (`spellout`/`ordinal`), list
  patterns, units, punctuation, collation (the collation gates).

## Rulings

`tools/intl_differential_rulings.json` is the machine-readable table;
the gate matches each diff against the rulings **in file order** and
the first match classifies it. Fields: `gate`, `kind`, `aspects`,
`locales` (list or `"*"`), `keys`, `subs`, `causes` (structural cause
names the gate computes), or `ledger` (exact `aspect / locale / key /
sub / ours / theirs` entries — the observed drift pairs), plus
`summary`, `evidence`, `example(s)`.

Observed counts, Node v24.24.0 / ICU 78.3 (CLDR 48.0), 2026-12-31:

| ruling | kind | gate | diffs | scope |
|---|---|---|---:|---|
| `plural-drift-es-ordinal` | drift | plural | 276 | es + 5 regional variants, ordinal: CLDR 49 adds the `one` category (`n % 10 = 1,3`) |
| `plural-drift-af-ordinal` | drift | plural | 64 | af ordinal: CLDR 49 adds `few` (`i % 100 = 2..19`) |
| `plural-drift-bg-ordinal` | drift | plural | 114 | bg ordinal: CLDR 49 adds `one`/`two`/`few` |
| `plural-drift-gl-cardinal-many` | drift | plural | 8 | gl cardinal: CLDR 49 adds `many` |
| `plural-drift-vi-cardinal-one` | drift | plural | 21 | vi cardinal: CLDR 49 adds `one` (`i = 0 or n = 1`) |
| `plural-finding-signed-n-operand` | finding | plural | 134 | negative numbers: our operand `n` keeps its sign; TR35 n = \|value\| |
| `plural-finding-integer-ranges` | finding | plural | 47 | decimal samples (be lt ar mt ga lv): our `a..b` ranges match continuously over rationals |
| `plural-finding-pt-pt-locale-collapse` | finding | plural | 37 | pt-PT: the engine collapses to the `pt` table, discarding the package's pt-PT table |
| `number-drift-cldr49-chf-narrow` | drift | number | 96 | every locale, CHF narrow symbol `Fr.` vs ICU `CHF` |
| `number-drift-icu-sr-cyrl-me-names` | drift | number | 14 | sr-Cyrl-ME currency names: ICU answers Latin (`sr-Latn-ME`) names |
| `number-drift-icu-en-150-eur-position` | drift | number | 2 | en-150 EUR prefix in ICU, CLDR 49.1 pattern is suffix |
| `number-drift-icu-fr-ch-currency-decimal` | drift | number | 24 | fr-CH currency amount formatted with `.` by ICU; CLDR 49.1 symbols are `,` |
| `number-drift-icu-de-at-currency-group` | drift | number | 28 | de-AT currency grouped with `.` by ICU; CLDR 49.1 group is U+00A0 |
| `number-drift-cldr49-bn-eo-currency-names` | drift | number | 3 | bn CNY/AUD, eo XXX display names |
| `number-drift-cldr49-da-currency-symbols` | drift | number | 6 | da USD/CAD symbols `USD`/`CAD` vs ICU `US$`/`CA$` |
| `number-drift-cldr49-gl-group` | drift | number | 34 | gl group U+00A0 vs ICU `.` (decimal, grouping, percent, currency) |
| `number-drift-he-cny-bidi-symbol` | drift | number | 1 | he CNY symbol carries LRM marks inside the symbol; ICU splits them into literals |
| `number-drift-cldr49-ta-currency` | drift | number | 25 | ta currency pattern `¤ #,##0.00` (space, 3-digit) vs ICU `$1,234.40` (Indian grouping) |
| `number-drift-cldr49-ur-percent-sign` | drift | number | 4 | ur percentSign U+066A vs ICU `%` |
| `date-drift-cldr49-whitespace` | drift | date | 433 | U+202F NNBSP / U+00A0 vs ICU's ASCII space (dates, times, skeletons) |
| `date-drift-cldr49-datetime-glue` | drift | date | 171 | CLDR 49 dateTimeFormats `{1}, {0}` vs ICU's `at`/`um`/`à`/`klo`/`को … बजे` glue |
| `date-drift-patterns` | drift | date | 86 | ledger: pattern / token / name drift (az eo hy id my zu, es-AR 24h, th short, fr/ga/ar/bn short zone names, en-IN/en-AU/is/ka/kn/ko/bs/et/ga/hi/mk/ta/tr/vi skeletons) |
| `date-drift-names` | drift | date | 9 | ledger: fa January `ژانویه`, en-AU `Jun` vs `June`, sr yMMMMd `MMM` vs wide |
| `date-drift-en-in-dayperiod` | drift | date | 8 | ledger: en-IN `AM`/`PM` vs ICU `am`/`pm` |
| `date-drift-eras` | drift | date | 7 | ledger: az / bn / my era names |
| `date-drift-date-field-names` | drift | date | 9 | ledger: az date-field display names (lowercase vs capitalised) |
| `date-boundary-tr35-midnight-at-point` | boundary | date | 77 | day_period('00:00') is the TR35 `at` rule `midnight`; ECMA-402 `dayPeriod: "long"` renders the flexible covering period |
| `date-boundary-dayperiod-width` | boundary | date | 34 | `a` rendered from the wide-only dayPeriods table (14 CLDR 49.1 wide≠abbreviated locales) |
| `date-boundary-standalone-context` | boundary | date | 21 | ledger: `L*`/`c*` tokens read the format-context names (de lv el ru ca cs sk bo az fi) |
| `date-boundary-zone-name-missing` | boundary | date | 2 | ledger: bo, mt carry no Etc/UTC long name (nil); ICU falls back to `GMT+00:00` |

### Findings (open engine divergences)

The three `finding` rulings are real divergences of the Ruby reference
(`reference/ruby/rhoella/plural_rules.rb`) from TR35 and ICU. Each
finding's gate predicate is exact: the gate re-evaluates the rule with
only that one semantic flipped and requires it to equal ICU's answer —
so the 218 diffs are explained by these three mechanisms and nothing
else. They are documented here; fixing them changes the reference
semantics and therefore all four legs and the testsuite vectors
together, which is out of scope for this gate PR.

1. **`operands_for` keeps the sign in `n`.** `Rational(match[0])` keeps
   the leading `-`, so `n` is negative for a negative input while
   docs/number-format.md's operand table defines `n` as the *absolute
   value* (TR35). Rules on `n` (`en` ordinal `n % 10 = 1 …`, `es`
   cardinal `n = 1`, `ar`, `vi`, `mt`, …) then misclassify negatives:
   `Rhoella.plural_category("-1", "en", :ordinal)` is `"other"` while
   `Intl.PluralRules("en", {type: "ordinal"}).select(-1)` is `"one"`
   and `Rhoella.plural_category("1", "en", :ordinal)` is `"one"`.
2. **`a..b` ranges match continuously over Rationals.**
   `relation_match?` tests `value >= bound.begin && value <= bound.end`
   on the operand Rational, so `n % 100 = 3..10` matches `n = 3.5`.
   TR35's value lists are integers / integer ranges and ICU treats
   `3.5` as outside `3..10`: `Rhoella.plural_category("2.1", "be")` is
   `"few"` (`few: n % 10 = 2..4`) while `Intl.PluralRules("be").select(2.1)`
   is `"other"`.
3. **The locale collapses to its language subtag.**
   `PluralRules.category` looks the table up with `language(locale)`
   (`"pt-PT"` → `"pt"`), discarding the package's own `pt-PT` record
   (`one: i = 1 and v = 0`) in favour of `pt`'s (`one: i = 0..1`):
   `Rhoella.plural_category("0", "pt-PT")` is `"one"` while
   `Rhoella::Cldr.plural_rules("pt-PT")["one"]` is `"i = 1 and v = 0"`
   and `Intl.PluralRules("pt-PT").select(0)` is `"other"`.

`INTL_GATE_STRICT=1` makes the gate exit 1 while any finding is
unfixed.

### Drift and boundary notes

- **Whitespace (433)**: CLDR 49 moved to U+202F NARROW NO-BREAK SPACE
  before the day period / year marker (`"h:mm:ss\u202Fa"`,
  `"y\u202F'г'."`) and U+00A0 inside names (`es` `"p.\u00A0m."`);
  docs/dates.md pins that byte fidelity. ICU 78 (CLDR 48) emits ASCII
  spaces. Ours is the byte-exact pinned pattern/symbol.
- **DateTime glue (171)**: CLDR 49's `dateTimeFormats` standard
  patterns are the neutral `{1}, {0}` / `{1} {0}`; the locale-worded
  composition moved to new `dateTimeFormat type="atTime"` /
  `"relative"` variants (`en` `"{1} 'at' {0}"`). ICU 78 composes
  `dateStyle+timeStyle` with the CLDR 48 glow: `at` (en), `um` (de),
  `à` (fr), `klo` (fi nb), `को … बजे` (hi, split around the time),
  `lúc` (vi). The gate's datetime aspect compares only the glue —
  every diff is a glue word.
- **Skeleton drift**: ICU's option-derived patterns differ from the
  pinned CLDR 49.1 `availableFormats` for several locales (az ordering,
  ko `y. M. d.`, kn month-first, hy, eo, et `14. juuni`, ga, hi, ta,
  vi, tr `dd.MM.y`, id `dd/MM/yy`, sr `d. MMM y.`, bs `yM`, mk `г`,
  is `M. y`, ka era-last, my separators, en-AU `June`). Every entry in
  the `date-drift-patterns` ledger has `ours` equal to the raw
  cldr-json 49.1.0 value: an authoring-time check compared the baked
  `date_pattern` / `date_skeleton` outputs for all 96 locales (date,
  time, datetime × 4 widths + 13 skeletons = 2,400 values) with the
  raw `ca-gregorian.json` `dateFormats`/`timeFormats`/`dateTimeFormats`
  and `availableFormats` (0 mismatches).
- **ICU-side inconsistencies** (still drift, still ledgered): ICU 78
  formats `fr-CH` currency with `.` while its own decimal format uses
  `,`; `de-AT` currency with `.` while its decimal uses U+00A0;
  `en-150` puts EUR before the number and every other code after;
  `sr-Cyrl-ME` `DisplayNames` currency names and the long zone name
  come out Latin while its own `sr-Cyrl` data is Cyrillic.
- **Boundary — day periods**: `calendar_symbols(locale)` dayPeriods
  is `format → wide` only. The LDML `a` token is the abbreviated
  am/pm; where CLDR 49.1's abbreviated differs from wide (es
  sr-Cyrl-ME sr-Latn-ME en-IE pt-PT es-AR es-CO bs ca cy fa lv sq th)
  a host rendering `a` from the wide table gets the wide form
  (`e pasdites` for sq, `da tarde` for pt-PT, `بعدازظهر` for fa)
  where ICU prints the abbreviation (`m.d.`, `p.m.`, `ب.ظ.`). The
  boundary is the missing abbreviated width; the same rows appear for
  `time` patterns and the `Eh`/`hms` skeletons.
- **Boundary — stand-alone context**: `calendar_symbols` bakes the
  CLDR *format* context; LDML's `L*` (stand-alone months) and `c*`
  (stand-alone weekdays) expect the stand-alone tables, which differ
  in de (`So` vs `So.`), fi (`sunnuntai` vs `sunnuntaina`), cs/sk
  (`červen` vs `června`), ru/el/ca (`июнь` vs `июн.`), bo
  (`…པ་` vs `…པ`), lv (`Svētd.` vs `svētd.`), az (`B.E.` vs `B.e.`).
- **Boundary — TR35 midnight**: `day_period` follows the TR35
  selection (fixed `at` points first): `day_period("00:00", "en")` is
  `midnight`. ECMA-402's `dayPeriod: "long"` renders the flexible `B`
  period, which ICU selects from the day-period intervals and never
  from the `at: 00:00` midnight rule (noon *is* honoured: no diff at
  12:00). 77 locales × 00:00.
- **Boundary — nil zone name**: `time_zone_name("Etc/UTC", "bo" |
  "mt", width: "long", kind: "standard")` is nil (the package's zones
  table carries `short` only for those locales); ICU falls back to
  `GMT+00:00`.

### Adding or changing a ruling

1. Run `INTL_GATE_DUMP=/tmp/diffs.json ruby tools/intl_differential_gate.rb --dump-diffs`.
2. For a new drift/boundary class, add a ruling (with `evidence` — the
   raw CLDR value or the CLDR/ICU behaviour you observed) or extend a
   `ledger` with the exact observed `ours`/`theirs` pair from the dump.
3. Re-run: no `UNDOCUMENTED` diff remains, and the docs table above
   records the counts for the new observed environment. When the host
   Node/ICU changes, re-triage: a ledger entry that no longer matches
   surfaces as an undocumented diff (or disappears as a pass), and the
   ruling data is updated.
