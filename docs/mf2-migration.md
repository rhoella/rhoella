# MessageFormat 2 — what it is and how to migrate

`rhoella/rhoella#463`. A short adoption guide: what Unicode MessageFormat 2
(MF2) is, where the ecosystem stands, why a complete implementation in four
runtimes matters, and how to move an existing catalog from ICU MessageFormat
(MF1) or Fluent (FTL). The implementation contract is
[messageformat2.md](messageformat2.md); the score is
the [conformance report](https://github.com/rhoella/rhoella/blob/main/docs/messageformat2-conformance.md) and its
[machine-readable JSON](https://github.com/rhoella/rhoella/blob/main/docs/messageformat2-conformance.json).

## What MF2 is

MessageFormat 2 is the Unicode Consortium's replacement for ICU MessageFormat:
a message syntax with explicit, typed placeholders and a declarative
selection construct, designed so that translators edit whole message text and
implementations agree byte for byte on the result.

```text
.input {$count :number}
.match $count
one   {{One file}}
*     {{{$count} files}}
```

- **Declarations** — `.input {$count :number}` declares the variable and the
  function that resolves it; `.local $x = {...}` names an intermediate value.
- **Selection** — `.match $selector` with variant keys: exact numeric keys
  (`1`, `1.0`), CLDR plural/ordinal keywords (`one`, `few`, … through the
  `:number` selector) or NFC-equal string keys, and the required `*` default.
- **Functions** — `:number`, `:integer`, `:percent`, `:offset`, `:currency`,
  `:date`, `:time`, `:datetime`, `:string` (the specification's default
  registry; rhoella adds RBNF `:spellout` / `:ordinal`). Functions read the
  sealed CLDR data — never ICU.
- **Errors are recoverable** — a failing placeholder emits a typed error
  (`unresolved-variable`, `unknown-function`, `bad-operand`, `bad-option`,
  `bad-selector`, `bad-variant-key`) and formats its source fallback; a
  malformed message is `syntax-error`, an invalid structure a data-model
  error.
- **Direction** — the Default Bidi Strategy isolates values that differ from
  the message direction (or with a `u:dir` option other than `inherit`);
  hosts choose the strategy.

The full grammar (the specification's `message.abnf`), the function options,
the error list, the parts API and the Default Bidi Strategy are specified in
[messageformat2.md](messageformat2.md).

## Where the ecosystem stands (verified 2026-12-31)

The specification is stable; the implementations are fragmented.

| implementation | status | source |
|---|---|---|
| **rhoella** (Ruby, Rust, TypeScript, Python) | **full official suite: 462 / 462 in each of the four runtimes** | [messageformat2-conformance.json](https://github.com/rhoella/rhoella/blob/main/docs/messageformat2-conformance.json) · `tools/mf2_conformance.rb` |
| Unicode spec | MessageFormat 2 stable since CLDR 47 (2025-03-13), refined through CLDR 49 | [message-format-wg spec](https://github.com/unicode-org/message-format-wg/blob/f7de92a0593b2700e57bddc28233f17ea0876549/spec/README.md) · [CLDR 47](https://cldr.unicode.org/downloads/cldr-47) |
| ICU (C++ and Java) | `MessageFormat 2.0` implementations updated to CLDR 49; part of the API remains technology preview (ICU 79, 2026-10-22) | [ICU 79 release notes](https://unicode-org.github.io/icu/download/79.html) |
| ICU4X | `icu_experimental::messageformat` parser rebuild in progress: functions/options/attributes ([#8789](https://github.com/unicode-org/icu4x/pull/8789)), declarations and quoted patterns ([#9025](https://github.com/unicode-org/icu4x/pull/9025)), `.match` parsing ([#9066](https://github.com/unicode-org/icu4x/pull/9066), opened 2026-12-24) | [ICU4X PR #9066](https://github.com/unicode-org/icu4x/pull/9066) |
| JS `messageformat` 4.1 | the `Intl.MessageFormat` polyfill (Oct 2026); also compiles MF1 and Fluent | [Locize: MessageFormat 2 and i18next](https://www.locize.com/blog/messageformat-2-i18next) |
| FormatJS `intl-messageformat` 13.1 | MF1 only (2026-12-29) | [release](https://github.com/formatjs/formatjs/releases/tag/intl-messageformat%4013.1.0) |
| TC39 `Intl.MessageFormat` | proposal README records Stage 1; the tracking issue is “This proposal is stuck”; industry reporting notes roughly a dozen organisations using MF2 in production would likely be required to advance | [issue #49](https://github.com/tc39/proposal-intl-messageformat/issues/49) · [Locize](https://www.locize.com/blog/messageformat-2-i18next) |

Adoption is still early — the `i18next-mf2` plugin (on `messageformat` 4.1
since October 2026) was still far behind the MF1 `i18next-icu` plugin in npm
downloads in late 2026 ([Locize](https://www.locize.com/blog/messageformat-2-i18next)).
That is the opportunity: the field's blocker is evidence of a **complete,
working implementation**, and rhoella is the only implementation passing the
official conformance suite in four languages today.

## Why rhoella for MF2

- **One semantic, four runtimes.** The Ruby reference, the Rust core, the
  TypeScript port (Node and WebAssembly) and the Python port replay the same
  sealed suite and the same 185-case cross-leg oracle byte for byte.
- **The official score, reproducible.** Every case runs with the suite's own
  assertions (`exp`, `expParts`, `expErrors` in order). The report is
  committed as JSON — per-test pass/fail, per file, per leg — and CI
  regenerates it and requires it byte-identical.
- **No ICU at runtime.** The functions read the sealed, checksum-verified
  `rhoella-cldr` package: plural categories, number patterns and symbols,
  currency data, date skeletons and calendar symbols.

Verify it yourself:

```sh
ruby tools/mf2_conformance.rb --json      # the deterministic JSON report
ruby tools/mf2_conformance.rb --check     # regenerate and require the committed report unchanged
```

The suite is vendored at `testsuite/mf2/` (16 files, commit + sha256
manifest). The other legs run the same copy through their own runners:
`tests/mf2_suite.rs` (Rust), `test_mf2_suite.ts` (TypeScript),
`test_mf2_suite.py` (Python).

## Try it

```ruby
# Ruby reference
Rhoella.mf2_format(".input {$n :number} .match $n one {{one apple}} * {{{$n} apples}}",
                   { "n" => 3 }, bidi_isolation: :none)
#=> "3 apples"
Rhoella.mf2_format_parts("{#b}bold{/b}", bidi_isolation: :none)
```

The other legs expose the same calls under their own naming:
`rhoella::mf2_format` / `rhoella::mf2_format_parts` (Rust),
`mf2Format` / `mf2FormatParts` (TypeScript), `rhoella.mf2_format` /
`rhoella.mf2_format_parts` (Python) — see the entry-point table in
[messageformat2.md](messageformat2.md).

## Migrating from ICU MessageFormat (MF1)

MF1 is positional and nested (`{count, plural, one {# item} other {# items}}`);
MF2 is declarative (`.input` + `.match`) with typed functions.

| ICU MF1 | MessageFormat 2 |
|---|---|
| `{name}` | `{$name}` |
| `{count, plural, one {# file} other {# files}}` | `.input {$count :number}` `.match $count` `one {{One file}}` `* {{{$count} files}}` |
| `#` inside a plural arm | `{$count}` |
| `{count, selectordinal, one {#st} other {#th}}` | `.input {$count :number select=ordinal}` `.match $count` `one {{{$count}st}}` `* {{{$count}th}}` |
| `{gender, select, male {…} female {…} other {…}}` | `.input {$gender :string}` `.match $gender` `male {{…}}` `female {{…}}` `* {{…}}` |
| `{n, number}` | `{$n :number}` |
| `{n, percent}` | `{$n :percent}` |
| `{n, number, currency}` | `{$n :currency currency=EUR}` |
| `{d, date, medium}` | `{$d :date length=medium}` |
| `{d, time, short}` | `{$d :time length=short}` |

Points to remember:

- **Message references are variables.** MF1 messages do not reference other
  messages by name; an MF2 message receives values as variables
  (`$name`), so compose in the host.
- **Selection is per message.** MF2 resolves one `.match` per message;
  nested plural/select content becomes its own message or a `.local`
  value resolved by a function.
- **Quoted literals use pipes** (`{|...|}`); an unquoted literal cannot
  contain spaces — see the grammar in [messageformat2.md](messageformat2.md).
- **Unmatched values fall back visibly.** `{$missing :number}` formats its
  source text and reports `unresolved-variable` / `bad-operand` in the
  `errors` list; hosts log them rather than crashing.
- **A one-shot converter** (`rhoella migrate icu-mf1`) is on the roadmap;
  until it ships, the mapping above covers the common MF1 constructs.

## Migrating from Fluent (FTL)

rhoella keeps both engines side by side — MF2 has its own entry points and
does not change the Fluent parser, formatter or function registry — so a
catalog can migrate message by message.

| Fluent | MessageFormat 2 |
|---|---|
| `key = Hello, { $name }!` | `Hello, {$name}!` |
| `{ $count ->` with `[one]` … `*[other]` arms | `.input {$count :number}` `.match $count` `one {{…}}` `* {{…}}` |
| `{ NUMBER($n, minimumFractionDigits: 2) }` | `{$n :number minimumFractionDigits=2}` |
| `{ DATETIME($d, dateStyle: "medium") }` | `{$d :datetime …}` (see the `:date` / `:time` / `:datetime` options) |
| string literal `"text"` | quoted literal `{\|text\|}` |
| terms `-brand`, message references `{ other }`, attributes `key.sub` | not part of MF2 — pass values as variables (terms and attributes live in the Fluent engine) |
| `{ $x }` (placeable) | `{$x}` (placeholder) |

Note the default isolation difference: Fluent's `use_isolating` is off by
default in rhoella (the reference engine's normative choice); MF2's Default
Bidi Strategy isolates by default and is switched off with
`bidi_isolation: :none` (`"none"` in the legs, `Mf2BidiIsolation::None` in
Rust).

## Links

- [messageformat2.md](messageformat2.md) — the implementation contract (grammar, functions, options, errors, bidi, parts, custom functions).
- [messageformat2-conformance.md](https://github.com/rhoella/rhoella/blob/main/docs/messageformat2-conformance.md) and [messageformat2-conformance.json](https://github.com/rhoella/rhoella/blob/main/docs/messageformat2-conformance.json) — the official suite score, per file, per leg and per test.
- [comparison-board.md](https://github.com/rhoella/rhoella/blob/main/docs/comparison-board.md) — the conformance and differential evidence across the fleet.
- The site: <https://www.rhoella.org/conformance/mf2/> (the MF2 conformance leaderboard) and <https://www.rhoella.org/mf2/> (the five-minute lesson).
- The suite: [unicode-org/message-format-wg](https://github.com/unicode-org/message-format-wg) (`test/tests/*.json` at commit `f7de92a0593b`).
