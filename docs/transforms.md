# CLDR transforms (transliteration)

`Rhoella/rhoella#445` — rule-driven transliteration over the sealed
CLDR 49 transform rules (`rhoella-cldr` `data/transforms.json`) and
the sealed Unicode property tables (`data/unicode-properties.json`,
UCD 18.0.0). No ICU: the rules and the properties are data.

## Surfaces

| Surface | Returns |
|---|---|
| `Rhoella.transforms` | the transform catalogue: one `Rhoella::Record` per baked CLDR transform (380), sorted by `id`, with `id`, `aliases`, `backward_aliases`, `source`, `target`, `direction` (`forward` / `both`), `visibility`, `variant`, `draft` and `supported` |
| `Rhoella.transform_lookup(id)` | the resolved entry `{ "transform", "direction", "supported" }`, or `nil` for an unknown id |
| `Rhoella.transliterate(text, id)` | the transliterated String |

`transform_lookup` resolves through the baked alias index: the CLDR
ids, the BCP 47-style aliases (`und-Latn-t-und-cyrl`), the backward
aliases (`Latin-Cyrillic` → `Cyrillic-Latin` backward; `Katakana-Latin`
→ `Latin-Katakana` backward), the CLDR script short names
(`Hira-Latin` → `Hiragana-Latin`, `Kana-Latin` → `Katakana-Latin`,
`Hani-Latn` → `Han-Latin`), case-insensitively, and the predefined
operations: `NFC`, `NFD`, `NFKC`, `NFKD`, `Lower`, `Upper`, `Title`,
`Null`, `Remove` (with or without the `Any-` prefix) and the two ICU
builtin width transforms `Fullwidth-Halfwidth`,
`Halfwidth-Fullwidth`.

`transliterate` raises `Rhoella::Transforms::UnknownTransformError` for
an id no alias names and `Rhoella::Transforms::UnsupportedTransformError`
for a known transform outside the engine's scope (`Title`).

## Data artifacts (`rhoella-cldr` 0.2.52)

- `data/transforms.json` — all 380 CLDR 49 transforms from
  `common/transforms/*.xml`: the metadata, the alias tokens, and the
  verbatim `tRule` text (CLDR does not project the rule text into
  cldr-json; the bake reads the release's `cldr-common` archive). A top
  level `aliases` index maps every alias token (629) to the transform
  and the direction it names.
- `data/unicode-properties.json` — the UCD 18.0.0 properties the rule
  sets match on (General_Category with its group unions, Script, Block,
  Canonical_Combining_Class, East_Asian_Width, the binary properties,
  the break properties) with the UCD alias tables.

## The rule engine

The engine follows ICU's `RuleBasedTransliterator` semantics (TR35
Part 2, Transform Rules Syntax).

**Statements** (`;`-terminated, `#` comments to end of line):

- `:: [set] ;` — a global filter: only characters in the set start a
  match (the contexts still see the whole text). Directional:
  `:: ([set]) ;` is the inverse filter.
- `:: Name ;` — invoke another transform over the whole text.
  `:: Name (Inverse) ;` names what the inverse direction runs;
  `:: (Name) ;` runs only in the inverse direction; `:: [filter] Name ;`
  filters that invocation. The invocations compile recursively; an
  unsupported target marks the caller unsupported.
- `$name = pattern ;` — a variable definition (a macro expanded at the
  point of use; variable names are Unicode identifiers).
- `before { key } after → completed | revisit ;` — a conversion rule.
  `→` is forward only, `←` backward only, `↔` both (dual: each side is
  the other direction's input form, with its context and `|` cursor).
  `{`/`}` mark the replaced span (the context is not consumed); `|` in
  the result places the cursor (the text after it is revisited);
  `(...)` captures, referenced as `$1`.. in the result; `?` `*` `+`
  are possessive quantifiers; `^` anchors the match at the start of the
  text and a trailing `$` at the end; `$` in a set (or a negated set)
  matches the start/end boundary (U+FFFF, ICU's "aether"); `&Name($1)`
  applies a transform to a captured text; `.` is any character except
  the line/paragraph separators.

**Sets** (`[ ... ]`): union by juxtaposition, `&` intersection, `-`
difference, ranges, nested sets, a leading `^` complement, literal
characters (a single quote is a literal in a set), `\uXXXX` / `\UXXXXXXXX` / `\x{...}` / `\cX` escapes,
`[:name:]` / `\p{...}` / `\P{...}` property sets (resolved against the
sealed tables, including the bare General_Category and Script value
names like `[:L:]` / `[:Latin:]`), `$` = U+FFFF, and `$var` variable
sets. A `{abc}` UnicodeSet string element is not supported.

**Matching and replacement** (ICU semantics): rules are tried in order
at the current position; the before context is matched right to left,
the key and the after context left to right; repetitions are possessive
(greedy, no backtracking); after a replacement the cursor moves to the
`|` mark (or the end of the result), clamped to the matched context;
the scan runs over each maximal run of characters matching the global
filter while contexts see the whole text. The predefined operations are
the Unicode operations (`String#unicode_normalize` NFC/NFD/NFKC/NFKD,
case mapping) plus `Fullwidth-Halfwidth` / `Halfwidth-Fullwidth`,
derived from the Unicode Halfwidth and Fullwidth Forms compatibility
decompositions and verified against ICU 78 over the whole BMP
(halfwidth kana + voiced mark composes to the canonical fullwidth
form).

## Scope — supported and deferred

A transform is **supported** when its rule text compiles in every
direction the transform declares (`forward`; also the inverse for a
`both` transform) and every transform it invokes is supported.

- **Supported**: 265 of the 380 baked transforms — the common script
  transforms (`Cyrillic-Latin` / `Latin-Cyrillic`, `Greek-Latin` /
  `Latin-Greek` and `Greek-Latin/UNGEGN`, `Georgian-Latin`,
  `Hiragana-Latin` / `Latin-Hiragana`, `Katakana-Latin` /
  `Latin-Katakana`, `Han-Latin`, `Hangul-Latin`, `Devanagari-Latin`,
  `Arabic-Latin`, `Hebrew-Latin`, the BGN/PCGN Cyrillic language
  variants, the Indic and Ethiopic Latin transforms, the ICU width
  transforms, …) and the 4 supported predefined operations among the
  transliterate ids (`Title` is not implemented).
- **Deferred** (`supported: false`, `UnsupportedTransformError`): the
  transforms whose rules use a feature outside the engine — the
  `&Any-Title` function (Unicode title-casing, one transform), the
  UnicodeSet string elements (`{abc}`, e.g. some Armenian BGN rules) —
  and the transforms that invoke a transform the package does not
  carry: the FONIPA / `-t-` language transforms (`und-FONIPA-…`),
  `Any-BreakInternal` (Thai-Latin), `Latin-ASCII` (de-t-de-d0-ascii),
  `Latin-NumericPinyin` (Latin-Bopomofo). The listing's `supported`
  flag and `transform_lookup` expose the exact scope.

## Oracle and gates

- **`tools/transforms_oracle.rb`** — the cross-leg oracle (writes JSON
  to a path argument; deterministic, `cldr_release` and
  `unicode_version` embedded): **119 transliterate cases** (29
  transforms, forward and inverse, over the flagship script texts),
  **19 lookup cases** (CLDR ids, BCP 47 tokens, backward aliases,
  script short names, case-insensitive ids, predefined names, unknown),
  the sorted **265-id supported list** and 4 error cases (one unknown,
  three unsupported). sha256
  `6b40a9867fa794a2e3e90daf966e105989ee319d3860d34a8870a30833cd5682`.
  The Rust, TypeScript and Python legs replay it byte-identically.
**Ractor note**: the predefined `NFC`/`NFD`/`NFKC`/`NFKD` operations
use `String#unicode_normalize` in the main Ractor; in a worker Ractor
(the normalizer's tables are not Ractor-shareable, rhoella#301) `NFD`
is composed from the baked collation decomposition tables, `NFC` adds
canonical composition from the same tables, and `NFKC`/`NFKD` raise
`UnsupportedTransformError`. The half/full-width builtins do not need
the normalizer.

- **`tools/transforms_gate.rb`** — the ICU differential gate
  (`uconv -x <id>`, `TRANSFORMS_GATE_UCONV` / PATH / Homebrew icu4c;
  skipped without ICU, `TRANSFORMS_GATE_REQUIRE_ICU=1` requires it,
  `TRANSFORMS_GATE_SKIP=1` skips): **108 cases** over 17 transforms at
  **ICU 78.3 (`uconv v2.1`, CLDR 48.0)**: **105 agree, 3 ruled, 0
  undocumented**. The three rulings are CLDR 48.0 → 49.1 data drift or
  ICU data quirks:
  - `katakana-latin-small-yo` — CLDR 49.1 rewrote the small-kana
    romanization (`k | '~' ← キ} $small_y` with the `'~yo' ↔ ョ`
    convention: キョ → k~yo; ICU 78.3 has the older ki + ~yo);
  - `hangul-latin-syllable-separator` — CLDR 49.1's
    `Latin-ConjoiningJamo` adds the `$sep` (-) rules that separate an
    ambiguous syllable boundary (한국어 → hangug-eo; ICU 78.3 has
    hangugeo);
  - `halfwidth-fullwidth-kana-composition` — ICU 78.3's
    Halfwidth-Fullwidth composes only some halfwidth kana + dakuten
    pairs (ｶﾞ → ガ, ｷﾞ → ギ) and leaves ｸﾞ decomposed (ク + U+3099);
    the engine composes every halfwidth kana + voiced mark to its
    canonical fullwidth form (NFC, as NFKC does).
