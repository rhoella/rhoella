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
characters (a single quote is a literal in a set), `\uXXXX` / `\UXXXXXXXX` / `\x{...}` / `\xHH` / `\cX` escapes,
`[:name:]` / `\p{...}` / `\P{...}` property sets (resolved against the
sealed tables, including the bare General_Category and Script value
names like `[:L:]` / `[:Latin:]`), `$` = U+FFFF, `$var` variable
sets, and the UnicodeSet string elements `{abc}`: a sequence of code
points matched as one alternative — the longest matching string
element first, else one code point from the single-character ranges.

**Matching and replacement** (ICU semantics): rules are tried in order
at the current position; the before context is matched right to left,
the key and the after context left to right; repetitions are possessive
(greedy, no backtracking); after a replacement the cursor moves to the
`|` mark (or the end of the result), clamped to the matched context;
the scan runs over each maximal run of characters matching the global
filter while contexts see the whole text. The predefined operations are
the Unicode operations (`NFC`/`NFD`/`NFKC`/`NFKD` normalization and case
mapping, evaluated over the baked UCD 18.0.0 tables on every Ractor —
see the Ractor note below) plus `Fullwidth-Halfwidth` / `Halfwidth-Fullwidth`,
derived from the Unicode Halfwidth and Fullwidth Forms compatibility
decompositions and verified against ICU 78 over the whole BMP
(halfwidth kana + voiced mark composes to the canonical fullwidth
form).

## Scope — supported and deferred

A transform is **supported** when its rule text compiles in every
direction the transform declares (`forward`; also the inverse for a
`both` transform) and every transform it invokes is supported.

- **Supported**: 285 of the 380 baked transforms — the common script
  transforms (`Cyrillic-Latin` / `Latin-Cyrillic`, `Greek-Latin` /
  `Latin-Greek` and `Greek-Latin/UNGEGN`, `Georgian-Latin`,
  `Hiragana-Latin` / `Latin-Hiragana`, `Katakana-Latin` /
  `Latin-Katakana`, `Han-Latin`, `Hangul-Latin`, `Devanagari-Latin`,
  `Arabic-Latin`, `Hebrew-Latin`, the BGN/PCGN Cyrillic language
  variants, the Indic and Ethiopic Latin transforms, the ICU width
  transforms, `Armenian-Latin/BGN`, `Ethiopic-Latin/ES3842`,
  `Han-Spacedhan`, `IPA-XSampa`, `und-t-und-latn-d0-ascii`, the
  `*-fonipa-t-*` registers the package carries, the numeric pinyin
  transform, …) and every predefined operation among the transliterate
  ids: `NFC`, `NFD`, `NFKC`, `NFKD`, `Lower`, `Upper`, `Title`
  (`Any-Title`), `Null`, `Remove`, `Fullwidth-Halfwidth`,
  `Halfwidth-Fullwidth`.
- **Rule features** (rhoella/rhoella#470): UnicodeSet string elements
  (`{abc}` in a set — matched longest-first beside the single code
  points, in keys and contexts), ICU's `Any-Title` (the
  `TitlecaseTransliterator`: the first cased character of each word
  titlecased, the rest of the word lowercased, case-ignorable
  characters copied unchanged and keeping the mode, the preceding
  `cased case-ignorable*` context starting in lowercase mode), `\xHH`
  hex escapes, quoted backslashes (`'\'`), the
  `Fullwidth-Halfwidth` ↔ `Halfwidth-Fullwidth` special inverse pair
  and variable references inside parenthesised contexts.
- **Deferred** (`supported: false`, `UnsupportedTransformError`, 95
  transforms): only the transforms that invoke a transform the CLDR
  package does not carry — the `-t-` language transforms that chain to
  the FONIPA registers (`es-es_FONIPA`, `cs-cs_FONIPA`, `sk-sk_FONIPA`,
  …: `am-t-*`, `ar-t-*`, `chr-t-*`, `fa-t-*`, `ja-t-*`, `ko-t-*`,
  `zh-t-*`), `Any-BreakInternal` (`Thai-Latin`), `Latin-ASCII`
  (`de-t-de-d0-ascii`) and `Latin-NumericPinyin` (`Latin-Bopomofo`).
  The listing's `supported` flag and `transform_lookup` expose the
  exact scope.

## Oracle and gates

- **`tools/transforms_oracle.rb`** — the cross-leg oracle (writes JSON
  to a path argument; deterministic, `cldr_release` and
  `unicode_version` embedded): **137 transliterate cases** (38
  transforms, forward and inverse, over the flagship script texts —
  including the string-element transforms `Armenian-Latin/BGN`,
  `am-fonipa-t-am`, `cy-fonipa-t-cy`, `und-pinyin-t-d0-npinyin`,
  `Ethiopic-Latin/ES3842`, `Han-Spacedhan`, `IPA-XSampa`,
  `und-t-und-latn-d0-ascii` and the `Any-Title` chain
  `nl-t-d0-title`), **20 lookup cases** (CLDR ids, BCP 47 tokens,
  backward aliases, script short names, case-insensitive ids,
  predefined names including `Any-Title`, unknown), the sorted
  **285-id supported list** and 4 error cases (one unknown, three
  unsupported). sha256
  `ae3d728ef1ed636015b4067da3a962a9eae8614ee50fabe2a58866b3f304df38`.
  The Rust, TypeScript and Python legs replay it byte-identically.
**Ractor note**: the predefined `NFC`/`NFD`/`NFKC`/`NFKD` operations
evaluate the baked UCD 18.0.0 tables on **every** Ractor — main and
worker alike — and never call `String#unicode_normalize` (whose
pure-Ruby cache a worker Ractor cannot read (rhoella/rhoella#301) and
whose Unicode version follows the Ruby runtime, not the pinned data).
The tables are: the canonical decomposition table and the canonical
combining classes (`Rhoella::Collation::NFD_DECOMPOSITIONS` /
`CANONICAL_COMBINING_CLASSES`, regenerated from the UCD 18.0.0
`UnicodeData.txt` by `tools/gen_collation_nfd.rb`: 2,081 decompositions
and all 1,002 nonzero combining classes) plus the sealed
`normalization.json` artifact of rhoella-cldr 0.2.57 — the 3,901
compatibility decompositions (`UnicodeData.txt` field 5) and the 1,120
`Full_Composition_Exclusion` code points, read through
`Rhoella::Cldr.normalization` and parsed once per Context. NFKD expands
the compatibility table recursively (compatibility targets may re-enter
compatibility or canonical decompositions, and a canonical target can
carry a compatibility decomposition of its own — U+0385 → U+00A8
U+0301 → SPACE U+0308 U+0301) plus the canonical table and the Hangul
algorithm, then applies canonical ordering; NFC/NFKC add the canonical
composition (Hangul algorithmically), skipping the
`Full_Composition_Exclusion` composites — which also means an excluded
code point can no longer shadow a composable one sharing its
decomposition (U+212B ANGSTROM SIGN vs U+00C5 both expand to 0041
030A; only U+00C5 composes). The half/full-width builtins do not need
the normalizer. `tools/normalization_gate.rb` runs the UCD 18.0.0
`NormalizationTest.txt` (Parts 0–5, 20,171 cases, sha256-pinned, cached
like the break-test files) through the four operations in the main
Ractor and in a worker Ractor and requires both to pass every line and
agree exactly (rhoella/rhoella#470).

- **`tools/normalization_oracle.rb`** — the cross-leg normalization
  oracle (writes `testsuite/fuzz/normalization-oracle.json`; `--check`
  replays every case against the reference and, when the UCD file is
  cached or fetchable, requires the committed file to regenerate
  byte-identically — the CI step runs it): **1,259 cases** (sha256
  `28d984019d1d050e3e80b741464008a4546fc95011278cd1ee79860c1f95df5b`),
  each `{ "input": [...], "nfc": [...], "nfd": [...], "nfkc": [...],
  "nfkd": [...] }` in code points. The corpus is curated specials — the
  68 compatibility entries new in UCD 18.0.0, the 34 combining classes
  new in UCD 18.0.0 (each in both orders against a mark of another
  class), a sample of the `Full_Composition_Exclusion` code points and
  their canonical decompositions, singleton decompositions and the
  U+212B / U+00C5 composition shadow, Hangul syllables and jamo,
  multi-class reorderings, compatibility strings and astral forms —
  plus a systematic slice of UCD 18.0.0 `NormalizationTest.txt`
  (sha256 `25a50d81…`: Parts 0, 3 and 5 complete; Part 4 every 3rd
  line; Part 1 every 50th; Part 2 every 25th). The TypeScript and Python
  legs replay it byte-identically (their `fixtures/normalization-oracle.json`).
- **`tools/normalization_gate.rb`** — the UCD 18.0.0 `NormalizationTest.txt`
  conformance gate (Parts 0–5, 20,171 cases; main and worker Ractor
  must both pass and agree; `NORMALIZATION_GATE_SKIP=1` skips):
  **20,171 / 20,171 pass**.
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
