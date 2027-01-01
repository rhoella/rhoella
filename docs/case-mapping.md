# Locale-aware case mapping

`rhoella/rhoella#495`, `rhoella/rhoella#496` — Unicode 18.0.0 full case
mapping: the simple one-to-one mappings, the unconditional and
conditional special-casing entries, the titlecase algorithm over the
engine's UAX #29 word boundaries, and full case folding (including the
Turkic entries), read from the sealed `rhoella-cldr` `data/casing.json`
artifact (rhoella-cldr 0.2.58) and the Unicode properties of
`data/unicode-properties.json`.

No host upcase, lowercase or normalizer is consulted: the tables are the
data, identical on every Ruby in the matrix and on every Ractor.

## Surface

| Surface | Returns |
|---|---|
| `Rhoella.case_map(text, type, locale: nil)` | the mapped String |

`type` is `"upper"`, `"lower"`, `"title"` or `"fold"` (String or
Symbol). `locale` is optional: its language subtag selects the
language-specific special-casing entries (`tr`, `az`, `lt`); `nil` or any
other locale uses the root mappings. The CLDR locale ladder is not
consulted and there is no data-dependent fallback — an unknown `type`
raises `ArgumentError`:

```
unknown case_map type "swap" (types: upper, lower, title, fold)
```

`Rhoella::Cldr.casing` is the raw sealed artifact (the Data layer, deep
frozen and shareable across Ractors); the parsed integer-keyed lookup
tables are compiled once per `Rhoella::Context`.

## Data artifact (`rhoella-cldr` 0.2.58)

`data/casing.json` (`unicode_version: "18.0.0"`, `cldr_release: "49.1.0"`):

- `simple.upper` (1,525 entries) / `simple.lower` (1,508) /
  `simple.title` (1,529) — the UnicodeData.txt simple mappings as
  `"U+XXXX" → "U+XXXX"` (1,479 non-identity entries each way).
- `special` (120 entries) — the SpecialCasing.txt full mappings:
  `{code, language?, condition?, lower: [...], title: [...], upper: [...]}`
  with code point token arrays; an empty list is a deletion. 104 entries
  are the plain root unconditional entries, 7 are unconditional
  language entries (`tr`, `az`, `lt`) and 9 carry a condition
  (`Not_Before_Dot`, `More_Above`, `After_I`, `After_Soft_Dotted`,
  `Final_Sigma`; 8 of them beside a language tag, `Final_Sigma` alone).
- `folding.default` (1,606 entries) — CaseFolding.txt status C + F
  (`"U+XXXX" → ["U+XXXX", ...]`); `folding.turkic` (2 entries:
  `U+0049 → U+0131`, `U+0130 → U+0069`) — the status T entries.

Properties come from `data/unicode-properties.json`: `Cased`,
`Case_Ignorable`, `Soft_Dotted` (binary ranges) and the canonical
combining classes (`Canonical_Combining_Class`, by class).

## `upper` and `lower`

Each code point is mapped independently, in one pass over the original
text:

1. **Special entry** — the applicable `special` record for the code
   point: its `language` must be absent or equal the locale's language
   subtag, and its `condition` must be absent or hold at that code point.
   Records are tried most specific first (language-tagged before
   untagged, conditional before unconditional, then by language and
   condition token), so the Lithuanian `More_Above` `U+0049` lower
   (`i` + U+0307) wins over the root mapping; the selected record's
   `lower` / `upper` list is emitted whole (zero, one or several code
   points — `ß` upper → `SS`, `İ` lower → `i` + U+0307, the deletion
   lists emit nothing).
2. **Simple mapping** — the `simple.upper` / `simple.lower` entry.
3. **Identity** — the code point itself.

## Conditional rules (Unicode Standard §3.13)

| Condition | Holds when |
|---|---|
| `Final_Sigma` | `U+03A3` Σ is preceded by a cased character after skipping case-ignorable characters, and is not followed (after skipping case-ignorable characters) by a cased character |
| `After_Soft_Dotted` | the previous character with combining class 0 or 230 (skipping other combining marks) has the `Soft_Dotted` property |
| `After_I` | the previous character with combining class 0 or 230 is `U+0049` (`I`); the `U+0307` deletion in `tr`/`az` |
| `More_Above` | the next character with combining class 0 or 230 (skipping other combining marks) has combining class 230; the Lithuanian `I`/`J`/`Į` lower expansions |
| `Before_Dot` | that next character is `U+0307` |
| `Not_Before_Dot` | the negation of `Before_Dot`; the `tr`/`az` `I` → `ı` |

All scans read the original text; `Final_Sigma` uses the `Cased` and
`Case_Ignorable` properties, the others the combining classes.

## `title`

Titlecasing follows the Unicode titlecase algorithm over the engine's
word boundaries (`Rhoella.word_boundaries` — UAX #29
`Segmentation.boundaries(:word, text)`): in each word segment the **first
cased code point** (the `Cased` property) takes its title mapping —
the applicable special `title` list, else the simple title mapping, else
the simple upper mapping — and every other code point of the word takes
its `lower` mapping. Every code point belongs to one boundary-delimited
word segment (whitespace or punctuation forms a segment with no cased
code point, so it is simply lowercased): `3rd of MAY` titlecases to
`3Rd Of May` (the first cased code point of `3rd` is `r`), `ΟΔΟΣ` to
`Οδος`, `ﬃle` to `Ffile`. Conditional
rules read the original text, so a final sigma is still selected from the
whole word.

## `fold`

Full case folding over `folding.default` (CaseFolding.txt C + F): each
code point maps to its folding list or stays itself. For `tr` and `az`
the two Turkic entries override the default (`I` → `ı`, `İ` → `i`).
Folding is locale-independent otherwise (no Turkish `T` entries outside
`tr`/`az`) and performs no normalization.

## Oracle and gate

- `tools/case_oracle.rb` → `testsuite/fuzz/case-oracle.json` (**8,737
  cases**, sha256
  `d70f7c33df6d6fcd5feb26a255c620c27e006aa79acbf4e3a4530fcc0ef734e8`) —
  every result is a Unicode code point array pair
  (`{locale, type, input: [...], output: [...]}`) across the locales
  `und` (root), `tr`, `az`, `lt`, `el` and the four types: curated texts
  (expansions, digraphs, sigma contexts, the Turkic and Lithuanian
  entries, Cherokee/Deseret case pairs, Kelvin/Angstrom signs, long s,
  titlecased words with punctuation and digits), a systematic sweep of
  every non-identity simple entry and every folding entry (plus the
  Turkic folding overrides), and the condition batteries for every
  conditional and language-tagged entry. `ruby tools/case_oracle.rb
  --check` replays and byte-compares the committed oracle (CI).
- `tools/case_gate.rb` — the differential gate against Node's ICU
  (`toLocaleUpperCase` / `toLocaleLowerCase`, which implement the Unicode
  default full mappings; `Intl` has no title or fold operation, so those
  types are pinned by the oracle alone). The battery is every mapped code
  point of the sealed tables, the condition batteries and the curated
  texts across `en`, `tr`, `az`, `lt`, `el` for `upper` and `lower`:
  31,680 comparisons, 229 differences, all classified under one ruling
  and 0 unexplained.
  - **`el-uppercase-tailoring`** — ICU's Greek (`el`) uppercasing
    applies the CLDR tailoring that strips Greek diacritics (tonos,
    ypogegrammeni, …) and normalises the OHM SIGN `U+2126` to capital
    omega; `case_map` implements the Unicode default full mappings of
    SpecialCasing.txt (no CLDR locale casing rules are baked). Every
    difference is classified under this cause and must involve a Greek
    code point (`U+0370–U+03FF`, `U+1F00–U+1FFF` or `U+2126`); any other
    difference fails the gate (exit 1).

The gate skips when `node` is absent (`CASE_GATE_REQUIRE_NODE=1` makes
that a failure; `CASE_GATE_SKIP=1` skips unconditionally;
`CASE_GATE_NODE` selects the binary).
