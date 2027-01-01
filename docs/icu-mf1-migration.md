# Migrating ICU MessageFormat 1 → MessageFormat 2 / Fluent

`rhoella/rhoella#465`. `Rhoella::Migrate.icu_mf1` parses an ICU
MessageFormat 1 (MF1) message and converts it to a **MessageFormat 2**
(MF2, the primary target) or **Fluent** (FTL) message, with an explicit
loss report: every construct that cannot be carried over exactly is
recorded as a `Rhoella::Migrate::Loss` — never silently dropped. The
converted messages format through the same engines the rest of the fleet
runs (`Rhoella.mf2_format`, `Rhoella::Bundle`), so the output is checked
against the pinned corpus (`testsuite/fuzz/icu-mf1-corpus.json`, 59
cases; the ICU semantics of 49 cases are cross-checked against FormatJS
`intl-messageformat` when it is available at generation time).

The adoption guide — what MF2 is, where the ecosystem stands, and the
narrative migration tables — is [mf2-migration.md](mf2-migration.md);
this page is the converter's contract.

## API

```ruby
Rhoella::Migrate.icu_mf1(source, format: :mf2, id: "m", locale: nil)
# => Rhoella::Migrate::Result
```

| argument | meaning |
|---|---|
| `source` | the ICU MessageFormat 1 message (a pattern string) |
| `format` | `:mf2` (default — a MessageFormat 2 message source) or `:ftl` (one Fluent message `id = pattern`) |
| `id` | the FTL message id (default `"m"`; must match `[A-Za-z][A-Za-z0-9_-]*`); ignored for MF2 |
| `locale` | optional locale emitted as the `locale:` option of the FTL `NUMBER` / `DATETIME` calls (Fluent functions do not read the bundle locale — the option is how a non-`en-US` locale reaches them: `{ NUMBER($n, locale: "de") }`). MF2 takes the locale at format time, so the option is ignored for `:mf2` |

`Result`:

| member | meaning |
|---|---|
| `text` | the converted message source (MF2 or FTL) |
| `format` | `:mf2` or `:ftl` |
| `id` | the FTL message id (`nil` for MF2) |
| `arguments` | ICU argument name → converted variable name (`"0" => "arg0"`, `"first.name" => "first_name"`, `"count" => "count"`) |
| `losses` | an array of `Loss` records: `severity` (`:loss` semantic difference, `:fuzzy` approximation, `:note` informational), `category`, `message` |
| `losses?` | `true` when any loss is recorded |
| `to_h` | the JSON-able hash (`format`, `id`, `text`, `arguments`, `losses`) |

Errors: `Rhoella::Migrate::SyntaxError` (the ICU MF1 source is
malformed), `Rhoella::Migrate::ConversionError` (the conversion is
refused — the select expansion exceeds the 256-variant limit),
`ArgumentError` (bad `format` or FTL `id`).

Atoms of a converted message format to the same strings ICU MF1 would
produce for the same parameters — modulo the recorded losses. Format
MF2 with `bidi_isolation: :none` when comparing against ICU output
(MF2's Default Bidi Strategy otherwise wraps values in isolates):

```ruby
result = Rhoella::Migrate.icu_mf1(
  "{count, plural, one {# item} other {# items}}"
)
# => ".input {$count :number}\n.match $count\none {{{$count} item}}\n* {{{$count} items}}"
result.arguments                     # => {"count" => "count"}
Rhoella.mf2_format(result.text, { "count" => 2 }, bidi_isolation: :none)
# => "2 items"
```

## CLI

```
rhoella migrate icu-mf1 FILE... [--format mf2|ftl] [--id ID] [--locale LOCALE] [--out FILE] [--json]
```

Each `FILE` is one ICU MF1 message. With `--format ftl` the message id
defaults to the file's basename (sanitized: non-`[A-Za-z0-9_-]` runs
become `_`, a leading non-letter is dropped, empty becomes `message`);
`--id` overrides it for every file.

- **Standard output**: the converted text (one message per file; with
  more than one file each is preceded by a `# <file>` line). `--out
  FILE` writes the text to `FILE` instead.
- **Standard error**: one line per loss (`FILE: severity
  [category]: message`), then the summary `migrate: N file(s), M
  loss(es), K error(s)`.
- `--json` prints one JSON document on standard output instead of the
  text:

  ```json
  {
    "files": [
      { "path": "count.txt", "format": "mf2", "id": null,
        "text": ".input {$count :number}\n.match $count\none {{{$count} item}}\n* {{{$count} items}}",
        "arguments": { "count": "count" },
        "losses": [] }
    ],
    "summary": { "files": 1, "errors": 0, "losses": 0 }
  }
  ```

- **Exit codes**: `0` every file converted (losses are reported, not
  failures); `1` a file's message could not be parsed or converted (the
  error is printed as `FILE: message`, the other files still convert);
  `2` a usage error or a missing file.

`migrate` ships in the Ruby gem's executable (`exe/rhoella`) and, from
rhoella-rs 0.3.80, in the standalone Rust binary (`rhoella migrate icu-mf1`,
with the same output lines and exit codes).

## ICU MessageFormat 1 grammar supported

- **Arguments**: `{name}`, `{0}` (numeric or identifier names;
  surrounding whitespace trimmed); typed `{name, type}` and
  `{name, type, style}`.
- **Types**: `number` (styles `integer`, `percent`, `currency`, `::`
  skeletons), `date`, `time` (styles `short|medium|long|full`, `::`
  skeletons), `plural`, `selectordinal`, `select`, `spellout`,
  `ordinal`. Any other type (`duration`, `choice`, …) is kept as a
  plain placeholder with an `unsupported-type` loss.
- **`plural` / `selectordinal`**: `offset:N`, exact arms `=N`
  (numeric literals, `=0`, `=1.5`, …), plural keyword arms (`zero`,
  `one`, `two`, `few`, `many`), `other`, nested messages and nested
  selects, `#` (the enclosing plural's number, offset-adjusted, through
  nested selects; a nested plural rebinds `#`).
- **`select`**: identifier or numeric arms plus `other`.
- **Apostrophe quoting** (ICU rules): `''` is a literal apostrophe; a
  single `'` before `{`, `}`, or (inside a plural) `#` opens a quoted
  literal that ends at the next single quote (an unterminated quote
  runs to the end of the pattern and is noted); any other apostrophe is
  a literal character. A stray `}` at pattern level is kept as literal
  text with a note.
- **Tolerated**: whitespace inside `{ name, number, percent }` and
  around `offset:N`; `#` outside a plural is literal text; an unknown
  arm key or a malformed `=N` key drops the arm with a loss; a missing
  `other` arm gets an empty catch-all with a loss; duplicate arms keep
  the first with a loss.

## MessageFormat 2 mapping

A message without a plural/select converts to an MF2 simple pattern
(`Hello, {$name}!`), escaped for pattern syntax (`\`, `{`, `}`); a
pattern that would read as a complex message (it begins with `.input`,
`.local`, or `.match`) is wrapped in a quoted pattern (`{{...}}`).
Literal text is otherwise unchanged; a message with any select compiles
to a complex message:

```text
{count, plural, offset:1 =0 {No one} one {# item} other {# items}}
→
.input {$count :number}
.local $count_off = {$count :offset subtract=1}
.match $count $count_off
0 * {{No one}}
* one {{{$count_off} item}}
* * {{{$count_off} items}}
```

| ICU MF1 | MessageFormat 2 |
|---|---|
| `{name}` | `{$name}` (numeric arguments become `arg0`, `arg1`, …) |
| `{n, number}` | `{$n :number}` |
| `{n, number, integer}` | `{$n :integer}` |
| `{n, number, percent}` | `{$n :percent}` |
| `{n, number, ::currency/USD}` | `{$n :currency currency=USD}` |
| `{n, number, ::.00}` | `{$n :number minimumFractionDigits=2 maximumFractionDigits=2}` |
| `{n, number, ::.##}` | `{$n :number maximumFractionDigits=2}` |
| `{n, number, ::sign-always group-off}` | `{$n :number signDisplay=always useGrouping=false}` |
| `{n, number, ::compact-short}` | `{$n :number}` — **`notation-unsupported` loss** (MF2 `:number` has no notation option) |
| `{n, number, currency}` | `{$n :number}` — **`currency-without-code` loss** (MF2 `:currency` needs `currency=XXX`) |
| `{n, number, #,##0.00}` | `{$n :number}` — **`custom-number-pattern` loss** |
| `{d, date}` | `{$d :date length=short}` — **`date-default` note** (FormatJS's numeric default; ICU4J's DEFAULT is medium) |
| `{d, date, short}` | `{$d :date length=short}` — **`date-short-year` fuzzy loss** (ICU short has a two-digit year; the CLDR short skeleton is four-digit in `en`) |
| `{d, date, medium}` / `long` | `{$d :date length=medium}` / `length=long` |
| `{d, date, full}` | `{$d :date fields=year-month-day-weekday length=long}` — **`date-full-weekday` fuzzy loss** (the long weekday field is not in the CLDR availableFormats table here; the date renders without the weekday — use `:ftl` for the exact full date) |
| `{d, date, ::yMMMEd}` | `{$d :date fields=year-month-day-weekday length=medium}` |
| `{d, date, ::yMd}` | `{$d :date length=short}` |
| `{t, time}` / `medium` | `{$t :time precision=second}` (ICU's default time is medium) |
| `{t, time, short}` | `{$t :time precision=minute}` |
| `{t, time, long}` / `full` | `{$t :time precision=second timeZoneStyle=short|long}` — **`time-zone-name` fuzzy loss** (MF2 `:time` renders no zone name) |
| `{t, time, ::Hm}` | `{$t :time precision=minute hour12=false}` (`::hm` → `hour12=true`, `::Hms`/`::hms` → `precision=second`) |
| `{n, spellout}` / `{n, ordinal}` | `{$n :spellout}` / `{$n :ordinal}` (rhoella's RBNF functions) |
| `{n, plural, …}` | `.input {$n :number}` + `.match $n` with keyword keys and `*` for `other`; `=N` → variant key `N`; `#` → `{$n}` |
| plural `offset:N` | `.local $n_off = {$n :offset subtract=N}`; `.match $n $n_off` — exact arms `N *`, keyword arms `* one`, `other` `* *`; `#` → `{$n_off}` (the exact selector keeps the original value; the offset selector selects and formats the shifted value) |
| `{n, selectordinal, …}` | `.input {$n :number select=ordinal}` + `.match $n`; `#` → `{$n}` |
| `{g, select, …}` | `.input {$g :string}` + `.match $g`; `other` → `*`; keys needing quoting use MF2 quoted literals (`\|a b\|`) |
| `#` outside a plural | literal `#` |

**Nested selects.** MF2 resolves one `.match` per message, so nested
plural/select arguments expand to a multi-selector match: the selectors
of every select along a path join one `.match`, and each variant carries
one key per selector (`*` where a selector does not constrain that
variant). A message with two independent selects — or a select inside a
plural arm — is a cartesian product of its arms; the expansion is capped
at **256 variants** (`ConversionError` beyond it). Two selects over the
same variable compile to one selector per occurrence (`$n $n`); the
combination is evaluated exactly.

**Arguments used as selectors** get a `.input` declaration of the kind
of their first selector use (`:number`, `:number select=ordinal`, or
`:string`); a second, conflicting kind for the same variable is a
`conflicting-selector-annotation` loss (the first annotation stays).

## Fluent (FTL) mapping

One message `id = pattern` per conversion. FTL selects nest directly,
so nested selects need no expansion.

| ICU MF1 | Fluent |
|---|---|
| `{name}` | `{$name}` |
| `{n, number}` | `{ NUMBER($n) }` |
| `{n, number, integer}` | `{ NUMBER($n, maximumFractionDigits: 0) }` |
| `{n, number, percent}` | `{ NUMBER($n, style: "percent") }` |
| `{n, number, ::currency/USD}` | `{ NUMBER($n, style: "currency", currency: "USD") }` |
| `{n, number, ::.00}` | `{ NUMBER($n, minimumFractionDigits: 2, maximumFractionDigits: 2) }` |
| `{n, number, ::compact-short}` | `{ NUMBER($n, notation: "compact", compactDisplay: "short") }` (FTL has `notation`) |
| `{n, number, ::scientific}` / `engineering` | `{ NUMBER($n, notation: "scientific" \| "engineering") }` |
| `{d, date}` | `{ DATETIME($d) }` (the numeric short date, FormatJS's default) |
| `{d, date, short\|medium\|long\|full}` | `{ DATETIME($d, dateStyle: "short"\|"medium"\|"long"\|"full") }` |
| `{t, time}` / `medium` | `{ DATETIME($t, timeStyle: "medium") }` |
| `{t, time, short\|long\|full}` | `{ DATETIME($t, timeStyle: "short"\|"long"\|"full") }` (long/full include the UTC zone name) |
| `{d, date, ::yMMMEd}` | `{ DATETIME($d, year: "numeric", month: "short", day: "numeric", weekday: "short") }` |
| `{t, time, ::Hm}` | `{ DATETIME($t, hour: "numeric", minute: "numeric", hour12: "false") }` |
| `{n, spellout}` / `{n, ordinal}` | `{ SPELLOUT($n) }` / `{ ORDINAL($n) }` |
| `{n, plural, …}` | `{ $n ->` … `[one] …` … `*[other] …` `}` (multiline; `=N` → `[N]`; `#` → `{ NUMBER($n) }`) |
| `{g, select, …}` | `{ $g ->` … `[male] …` … `*[other] …` `}` |
| `{n, selectordinal, …}` | a select — **`selectordinal-ftl` loss** (Fluent selects match cardinal categories only) |
| plural `offset:N` | a select on `$n` — **`plural-offset` loss** (no Fluent arithmetic: arm selection and `#` use the unadjusted number) |
| literal `{` `}` and newlines in text | FTL string-literal placeables: `{"{"}`, `{"}"}`, `{"\u000A"}`, `{"\u000D"}` |
| leading whitespace | `{" "}` placeables (Fluent strips whitespace after `=` and after a variant key) |

FTL text escaping keeps the value exact: braces become string-literal
placeables, newlines become `{"\u000A"}` so the value stays one line
whose indentation semantics cannot alter the text, and leading
whitespace is protected with `{" "}`. A select key that is not an FTL
identifier or number is emitted as a quoted string literal with a
`variant-key-quoting` loss (the rhoella Fluent engine matches identifier
and number variant keys only).

## Loss categories

| severity | category | formats | meaning |
|---|---|---|---|
| `:loss` | `currency-without-code` | mf2, ftl | `{n, number, currency}` carries no code; converted to plain `:number` / `NUMBER` |
| `:loss` | `custom-number-pattern` | mf2, ftl | an ICU numeric pattern (`#,##0.00`) cannot be expressed as options; converted to `:number` / `NUMBER` |
| `:loss` | `notation-unsupported` | mf2 | an ICU compact/scientific/engineering skeleton token — MF2 `:number` has no notation option (FTL converts them) |
| `:loss` | `selectordinal-ftl` | ftl | Fluent select matches cardinal categories; ordinal arms will not match |
| `:loss` | `plural-offset` | ftl | ICU `offset:N` has no Fluent equivalent |
| `:loss` | `selectordinal-offset` | mf2 | `selectordinal` with `offset:N`: ordinal categories are selected on the unadjusted value; `#` is offset-adjusted |
| `:loss` | `offset-too-large` | mf2 | `offset:N` beyond the `:offset` 0–99 range — the offset is dropped |
| `:loss` | `unsupported-type` | mf2, ftl | an ICU argument type with no equivalent (`duration`, `choice`, …) → plain placeholder |
| `:fuzzy` | `date-short-year` | mf2 | ICU date `short` two-digit year vs the CLDR short skeleton |
| `:fuzzy` | `date-full-weekday` | mf2 | ICU date `full` long weekday not rendered (MF2 `:date` long weekday gap) |
| `:fuzzy` | `time-zone-name` | mf2 | ICU time `long`/`full` zone name not rendered by MF2 `:time` |
| `:fuzzy` | `skeleton-token-unsupported` | mf2, ftl | an ICU skeleton token with no equivalent (ignored) |
| `:fuzzy` | `unknown-date-style`, `unknown-time-style` | mf2, ftl | an unrecognized date/time style keyword → the function default |
| `:fuzzy` | `date-skeleton-weekday-long` | mf2 | a long weekday in a date skeleton renders without the weekday |
| `:fuzzy` | `variant-key-quoting` | ftl | a select key with non-identifier characters is emitted as a quoted string key |
| `:fuzzy` | `stray-brace`, `unterminated-quote` | mf2, ftl | tolerated ICU syntax quirks kept as literal text |
| `:loss` | `unknown-plural-category`, `bad-exact-key`, `duplicate-arm-key`, `missing-other-arm`, `conflicting-selector-annotation` | mf2; `unknown-plural-category`, `bad-exact-key`, `duplicate-arm-key`, `missing-other-arm` | arm/selector normalization |
| `:note` | `date-default` | mf2 | ICU date with no style maps to the CLDR numeric short date (FormatJS's default; ICU4J's DEFAULT is medium) |

## Corpus and verification

- `testsuite/fuzz/icu-mf1-corpus.json` — 59 cases across the whole
  matrix (plain arguments, quoting, number styles and skeletons, date
  and time styles and skeletons, plural/exact/offset/nested, select,
  selectordinal, select+plural nesting, two selects, spellout/ordinal,
  whitespace and newline text, `pl` and `de` locales, and the deliberate
  loss cases). Each case pins `expect.mf2` (the `Rhoella.mf2_format`
  output with `bidi_isolation: :none`) and `expect.ftl` (the
  `Rhoella::Bundle` output), plus the loss categories of both formats.
- `tools/icu_mf1_oracle.rb` — `--check` replays the committed corpus
  (a CI step); without `--check` it regenerates the corpus and
  cross-checks every `oracle: "icu"` case against FormatJS
  `intl-messageformat` (when a `node_modules` tree carrying it is
  available — `INTL_MESSAGEFORMAT_DIR` or the sibling rhoella-rs
  four-way harness directory). The cross-check normalizes the CLDR 49.1
  narrow no-break space (`U+202F`) before the day period against ICU 78's
  `U+0020`. Spellout/ordinal expectations come from rhoella's own CLDR
  RBNF data (`oracle: "rhoella"`); deliberate loss cases are
  `oracle: "none"`.
- `spec/migrate_spec.rb` replays the corpus and pins the parser,
  converter and loss contracts; `spec/cli_spec.rb` pins the CLI.

## Deferred / limits

- **Nested message references**: ICU MF1 has none; a host composes
  messages (in MF2 a referenced value is a variable).
- **Arbitrary ICU date/number pattern styles** (`{d, date, MM/dd/yyyy}`)
  and `duration`/`choice` types are not converted (loss reported).
- **`timeZone`**: ICU MF1 has no time-zone argument option; the MF2
  `:time` zone-name gap is the `time-zone-name` loss above.
- The standalone Rust binary carries `migrate icu-mf1` from rhoella-rs
  0.3.80; earlier 0.3.x binaries did not carry the command (the gem
  executable is the reference).
