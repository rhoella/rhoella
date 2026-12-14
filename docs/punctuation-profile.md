# Punctuation profiles: a grammar over constructs

`rhoella#90`. Punctuation is not a set of glyphs; it is a set of
**constructs** — quote, parenthetical, list item, label and value,
clause terminal, range — each with its own marks, its own terminator
placement, its own nesting behaviour. Glyph substitution cannot express
that two traditions disagree about *where the period goes* when a
bracketed note ends a sentence, or that one of them reuses `（）` at
every nesting depth while the other climbs a ladder `（）→［］→〔〕`.

This document specifies the profile format, the construct grammar it
encodes, and the loader surface. The profiles themselves are data:
`profiles/punctuation/ja.yml` (two selectable traditions) and
`profiles/punctuation/zh-CN.yml`.

## Boundary

- **rhoella supplies l10n CONFIG only.** A profile is data a renderer
  reads. rhoella holds no punctuation algorithm: nothing here inserts a
  mark into text, rewrites prose, or decides that a sentence ends. The
  renderer owns generated text (labels, references, generated lists,
  citation elements); **author prose is never rewritten**.
- **Numbers stay in plurimath.** Grouping sizes, rounding and digit
  budgets are the number renderer's. The profile carries only the
  *boundary classes* around a numeral — which neighbour takes a space,
  which takes none — because that is a property of the locale's
  punctuation, not of the number.
- **CLDR has no such data.** The sealed `rhoella-cldr` package carries
  list patterns (`ja` is already `A、B、C`) and no delimiters, quotes or
  typography artifacts. Punctuation profiles are therefore a
  rhoella-owned artifact family — authored here, sealed here, shipped
  here — not a bake of CLDR.

## Why constructs, not glyph tables

A glyph table maps one character to another (`"` → `“`). It cannot
express:

- **terminator placement** — 公用文 puts the period *before* the closing
  bracket when a sentence ends inside it (`（以下「基本計画」という。）`)
  and *after* it when the bracket is a partial annotation
  (`…である（注記参照）。`); JIS omits the period entirely in list items
  that are bare noun phrases;
- **nesting by content** — JIS climbs a fixed depth ladder
  `（）→［］→〔〕`; 公用文 reuses `（）` at every depth; GB/T 15834 assigns
  bracket *forms* to *roles* (annotation, nationality, dateline, document
  number) and forbids nesting the same form;
- **boundary classes** — `72％` has no space, `25 mm` has one, and the
  gap in `図 2` is typeset アキ, not a character.

So the profile is a grammar: **span types** with **marks**,
**placement**, **nesting** and **scope**, each with its provenance.

## The construct grammar

Every profile carries the same construct inventory. A profile may leave a
construct `unused: true` (the tradition has no such construct) but may not
invent a new one; a construct the engine does not know is a profile error.

| Span type | What it delimits | Sub-keys the grammar defines |
|---|---|---|
| `sentence` | a sentence end | `marks` by mood: `declarative`, `interrogative`, `exclamatory`, `imperative`; `omitted_in` (constructs that take no terminator); `stacking` (repeated interrogative/exclamatory) |
| `pause` | a break inside a clause | `clause` (the reading comma), `word` (the enumeration mark between parallel words), `item` (between list items), `roles` (which mark serves which break) |
| `quote` | quoted or marked-off content | `levels` (ordered: outermost first), `terminator` (inside/outside), `paragraph_span` (multi-paragraph quoting) |
| `parenthetical` | an annotation, aside or inserted remark | `levels` (the nesting ladder, outermost first), `reuse_same_form` (reuse instead of climbing), `terminator` (inside/outside/by scope), `roles` (form per content type) |
| `label` | a label and its value | `colon`, and what the colon may not do (`no_nesting`) |
| `range` | a start and an end value | `mark`, `inclusive`, `unit_repeated` |
| `ellipsis` | omitted matter | `mark`, `doubled` |
| `dash` | a break in the flow | `mark`, `doubled` |
| `repetition` | a repeated character | `mark` |
| `separator` | the interpunct between names/parts | `mark` |
| `slash` | alternatives, or/and | `mark` |
| `title` | a work's title | `marks` (outer/inner pair) |
| `list_marker` | enumeration markers | `levels` (ordered by hierarchy depth), `unnumbered` |
| `reference` | a citation or cross-reference | `in_document` (the citation word forms), `page` (page references: allowed or forbidden), `bibliography` (the number brackets), `standard` (the number/year separator) |
| `boundary_spacing` | the gap between two character classes | `rules` (a list of `between: [a, b]`, `gap`, `authority`) |
| `forbidden` / `unused` | what this tradition never writes | `forbidden` is a normative prohibition with its clause; `unused` is census-attested zero |

## Terminator placement

Three placements, expressed per construct — never per glyph:

- `inside` — the terminator precedes the closing mark: `…という。）`
- `outside` — the terminator follows the closing mark: `…（注記参照）。`
- `none` — the construct takes no terminator.

Placement is chosen by **scope**, which is why it must be data and cannot
be a regex. 公用文's rule (解説 Ⅰ-5(1) オ) is the canonical example:

| The bracketed span is… | Placement |
|---|---|
| a partial annotation of the sentence | `outside` |
| two or more sentences, or an annotation of the whole text | `inside` (between the last sentence and the closing bracket) |

and, inside the brackets (Ⅰ-5(1) エ), a sentence end takes the period
*before* the closing bracket — **except** in a quotation, a non-sentence
(a noun, a word used as a word, emphasis, a date), or a sentence that
ends in a noun. The profile records these as `terminator.exceptions`.

JIS instead scopes the *sentence*: 細別, examples and lists of parallel
noun phrases take no 句点 at all (H.4.2.2) — `sentence.omitted_in`.

## Nesting by content

Two mechanisms, and a profile declares which it uses:

1. **A depth ladder** (`parenthetical.levels`, outermost first). JIS
   H.4.7: usually `（ ）`; to bracket a range that already contains `（ ）`
   use `［ ］`; to bracket a range that already contains `［ ］` use
   `〔 〕`.
2. **Reuse** (`parenthetical.reuse_same_form: true`). 公用文 Ⅰ-5(1) ウ:
   `（）や「」の中に、更に（）や「」を用いる場合にも、そのまま重ねて用いる`
   — `（平成 26（2014）年）`.

GB/T 15834 uses a third: **role assignment** (`parenthetical.roles`) plus
an explicit avoidance rule — nesting is to be avoided, and where
unavoidable *different* forms are combined (4.9.3.7: `〔茸（róng）毛〕`).

Quotes nest independently of brackets: GB/T 15834 puts double quotes
outside and single inside (4.8.3.4); 公用文 reuses `「」`, with `『』`
admitted for a quote inside a quote in explanatory/publicity text.

## Boundary-class spacing

`boundary_spacing.rules` is a list of `between: [left, right]` pairs with
a `gap`:

| `gap` | Meaning |
|---|---|
| `"space"` | a real U+0020 character is emitted |
| `"none"` | no character |
| `"aki"` | a typeset gap the typesetter produces; **no character is emitted and no separator string is baked** |
| `"unspecified"` | the source carries no rule; the renderer decides |

The `aki` value exists because the space in `図 2` extracted from a PDF
is rendered letter-spacing, not data — baking it into a separator string
produces a wrong profile and a wrong renderer.

## Two-phase realization

A renderer realizes a construct in two phases:

1. **Leaves first.** Each innermost span gets its own marks and its own
   terminator: the quoted run, the bracketed note, the enumerated items,
   the label and its value. Nothing outside a leaf is touched.
2. **Then wrappers and nesting.** The enclosing spans are wrapped around
   the already-realized leaves, from the inside out, using the nesting
   ladder or the reuse rule.

One phase cannot do both: the period of an inner sentence is decided
before the outer bracket exists, and the outer bracket's *form* is
decided only after the inner one is known.

## Provenance tiers

Every construct carries a tier, inherited from its variant unless it
overrides one:

- `prescribed` — the normative source mandates it. `authority` cites the
  clause where there is one; otherwise `evidence` records the attestation
  in the source's own text.
- `current-flavour` — what our present flavour does, carried deliberately
  so the profile can be diffed against it.
- `authored-default` — rhoella's own default where no source rules.

`forbidden` (a normative prohibition, with its clause) and `unused`
(census-attested zero) are kept apart on purpose: the first may never be
emitted, the second should not be emitted without an explicit host
override.

## Profile format

YAML, one file per locale, under `profiles/punctuation/`:

```yaml
schema: rhoella.punctuation/v1
locale: zho-Hant-TW
languageCode: zho        # ISO 639-2/3 — REQUIRED; a bare language is not a profile
scriptCode: Hant         # ISO 15924 — REQUIRED; a bare script is not a profile
countryCode: TW          # ISO 3166-1 — present when the tradition is region-bound
aliases: [zh-Hant-TW, zh-TW] # additional tags that resolve to this profile
default_variant: moe     # the variant a bare request returns
variants:
  moe:
    label: …
    provenance: prescribed
    source: …
    constructs:
      sentence:
        authority: "H.4.2.2"
        marks: { declarative: "。" }   # U+3002
        omitted_in: [list_item, heading, table_cell]
      …
```

The identity follows the ISO 24229 spelling-system shape: language and
script are separate REQUIRED components of the code, and a region-bound
tradition is its own code (`zho-Hant-TW`, `zho-Hant-HK`) — every written
language-script(-region) is a different code, never a variant of a bare
locale. Resolution matches the components: language exactly (or through a
language-level alias), script exactly — a script-crossing match is a
refusal by construction, so a Hant document can never receive the
Simplified profile. The pre-code keys (`ja`, `zh-CN`) remain as a sealed
legacy conversion until the consumers move.

`aliases` exists because a locale tag is not a tradition.

A locale with more than one tradition carries them all as variants — the
Japanese profile carries `jis` and `koumbun` because an engine needs
both, and because they disagree about the reading comma itself; Hong
Kong carries `chinese_traditional` and `english_influenced` because both
styles live in its government prose.

A construct whose authority offers alternative forms carries a `forms:`
map keyed by explicit names and a `default_form:` — the Taiwan
夾注號 is `{parens: 甲式, dash_pair: 乙式}` and its 連接號
`{em_dash: 甲式, welle: 乙式}` (the handbook: 「有甲、乙式者，可自由選
用」); the Hong Kong quote carries `{corner: …, curly: …}`. Alternatives
are never positional lists: a renderer, and a document style, NAME the
choice, and the census and provenance tier attach to the name.

## The pause role vocabulary (the consumer contract)

The `pause.roles` map is the contract a renderer binds to; the marks are
language data. A document style or an engine maps ITS keys — an
enumeration comma, a clause semicolon, a numeric-range dash — onto
**role names**, never onto glyphs: the same role is `،` in Arabic, `,`
in English and `、` in Chinese, and the binding survives a profile
adding a variant.

The mark keys inside `pause` (`clause`, `word`, `clause_separator`) are
internal binding names for the profile's own marks. They are not a
consumer surface: the zh profiles' `clause_separator` (`；`) is the mark
the `parallel_clauses` and `itemized_items` roles point at — the
canonical semicolon SLOT is the roles, not the mark key.

**The core set — every shipped profile's every variant carries all
five (rhoella#134):**

| role | definition | en | zh | ja |
|---|---|---|---|---|
| `clause_boundary` | the pause between clauses within one sentence | `;`* | `，` | `，`/`、` |
| `reading_comma` | the inline reading comma mark — consumers bind their comma key here without script switches | `,` | `，` | `，`/`、` |
| `parallel_clauses` | the pause between coordinate clauses — the semicolon family where the tradition has one | `;` | `；` | the reading comma |
| `word_boundary` | the pause between parallel words or short phrases | `,` | `、` | `・` |
| `enumerated_items` | the separator between items of a **running** (inline, word-level) enumeration | `,` | `、` | `・` |
| `itemized_items` | the separator between the items of an **itemized** (sub-divided) enumeration whose items may carry internal pauses | `;` | `；` | the reading comma |

\* The English profile names the semicolon as its clause-level mark and
the comma as its word-level mark; the roles sort the traditions'
differences so a consumer never has to.

The running/itemized split is the point of five roles: Chinese
distinguishes a 顿号 enumeration of words (GB/T 15834 4.5.3.1 并列词语)
from a 分号 enumeration of itemized clauses (4.6.3.3 分项列举的各项),
and English distinguishes its comma list from its semicolon list — one
`enumerated_items` role forced every consumer to guess which kind a
profile meant.

**The optional set — present where the tradition defines the construct,
absent where it does not:**

| role | definition | carried by |
|---|---|---|
| `ordinal_after` | the mark after an ordinal in a sequence (一、二、三) | zho-Hans, zho-Hant-TW |
| `list_item_open` | the mark opening a list item | jpn-Jpan (koumbun) |
| `foreign_name_separator` | the separator inside a foreign personal name | jpn-Jpan (koumbun) |

An optional role is part of the standard vocabulary — a renderer may
bind it wherever it is present — but no profile is required to carry
it: the tradition decides, and the census records the decision.

## The pack delegation vocabulary (the second mapping slice)

`rhoella#158`. An engine maps ITS keys — an enumeration comma, a range dash,
an ellipsis — onto **roles**, never onto glyphs. The #134 pause settlement
covered the enumeration separator; this section completes the vocabulary for
the remaining pack-carried keys (the metanorma/metanorma#1704 second mapping
slice), under one uniform law:

**Every role in every variant is bound explicitly. A role value dereferences
to a mark — the construct's mark key (`pause`) or a `forms:` entry (`range`,
`dash`, `ellipsis`) — or is `null`: the tradition genuinely has no such
construct. There is no third state: "not used here" is data; "not modelled
yet" is a profile error.**

| Construct | Canonical roles | Value dereferences to |
|---|---|---|
| `pause` | the five-role core + the optional set (`ordinal_after`, `list_item_open`, `foreign_name_separator`) | the pause mark keys (`clause` / `word` / `clause_separator`) |
| `range` | `numeric_range`, `related_item_span`, `compound_name`, `word_internal_join` (+ GB/T's `number_concatenation`, `compound_noun`, `product_model` where the tradition assigns them) | the range `forms:` keys |
| `dash` | `flow_break` | the dash mark |
| `ellipsis` | `omission` | the ellipsis mark |
| `boundary_spacing` | `cjk_latin_separator` | the gap between CJK and Latin runs — `space` + `space_character`, `none`, or `aki` (no character emitted) |

### The isodoc pack-key mapping (the table, not a judgement)

| pack key | rhoella source | en | ja (jis / koumbun) | zho-Hans | zho-Hant-TW (moe) |
|---|---|---|---|---|---|
| `enum-comma` | `pause.roles.enumerated_items` | `,` | `・` / `・` | `、` | `、` |
| `number-en-dash` | `range.roles.numeric_range` | `–` unspaced | `～` / `～` | `～` | `—` (乙式 `～` via the override tier) |
| `en-dash` | `range.roles.related_item_span` | `–` unspaced | `～` / `～` | `—` | `—` |
| `em-dash` | `dash.roles.flow_break` | `—` | **absent** (JIS: no dash construct) / `―` | `——` | `──` |
| `ellipse` | `ellipsis.roles.omission` | `…` | `…` / `…` | `……` | `……` |
| `cjk-latin-separator` | `boundary_spacing.roles.cjk_latin_separator` | `null` (non-CJK) | **aki** — a typeset gap, never a character | `none` | `none` |

The ja rows are the settlement the issue asked for. The pack's current
`enum-comma` `，` and `cjk-latin-separator` `U+2005` are the engines'
CURRENT bytes, not the traditions': JIS H.4.2.4 prescribes the 中点 `・`
between parallel items, and the inter-script gap is typeset アキ (the
rhoella#93 ruling: baking the 図 2 gap as a separator string produces a wrong
profile and a wrong renderer). Under the binding the packs delegate their
bytes wholesale and the marks follow one tradition whole — the precondition
for metanorma/metanorma#1704's second mapping slice.

The Latin profiles' retired `en_dash_no_spaces` / `hyphen` role values are
now uniform `forms:` references (`one_char` / `short`) with the unspaced rule
carried as `range.no_spaces: true` — role values dereference one way
everywhere.

## Loader surface

`Rhoella::Punctuation` — lazy, checksum-verified against
`profiles/punctuation/manifest.json` (the seal, `tools/seal_punctuation.rb`
recomputes it), deep-frozen, read-only:

```ruby
Rhoella.punctuation("ja")                      # the default variant (jis)
Rhoella.punctuation("ja", variant: :koumbun)   # the government-document tradition
Rhoella.punctuation("zho-Hant-HK", variant: :english_influenced)
Rhoella::Punctuation.resolve("zh", script: "Hant", region: "zh-HK") # => "zho-Hant-HK"
Rhoella::Punctuation.metadata("zh-TW")         # => {"locale"=>"zho-Hant-TW", "languageCode"=>"zho", "scriptCode"=>"Hant", "countryCode"=>"TW", "default_variant"=>"moe"}
Rhoella::Punctuation.variants("ja")            # ["jis", "koumbun"]
Rhoella::Punctuation.locales                   # ["ara-Arab", ..., "zho-Hant-TW"]
Rhoella::Punctuation.verify!                   # the seal (spec-run in CI)
```

The profiles directory resolves in a fixed order: the explicit path
(`Rhoella::Punctuation.data_path = dir`), the profiles shipped with this
gem, `ENV["RHOELLA_PUNCTUATION_DATA"]`; none found →
`Rhoella::Punctuation::Error` naming the remedy. A locale or variant the
profiles lack raises the same error, naming what is available — never a
silent fallback to another locale's punctuation.

The sibling runtimes mirror the surface in their own repositories: the
Rust core (rhoella-rs 0.3.23) carries `resolve`/`metadata` natively, and
rhoella-ts 0.3.22 / rhoella-py 0.3.21 mirror them over their pure
loaders (`punctuationResolve`/`punctuationMetadata`;
`rhoella.punctuation_resolve`/`rhoella.punctuation_metadata`).

## The profiles, byte-exactly

### `ja` — two traditions

| Construct | `jis` (JIS Z 8301:2019 附属書 H) | `koumbun` (公用文作成の考え方) |
|---|---|---|
| sentence end | `。` U+3002 | `。` U+3002 |
| reading comma | `，` U+FF0C (H.4.2.3) | `、` U+3001 in principle, `，` allowed in horizontal writing, one per document (Ⅰ-5(1) ア) |
| parallel words | `・` U+30FB | `・` U+30FB |
| quote | `“ ”` U+201C/U+201D; `「」` forbidden (H.4.3) | `「」` U+300C/U+300D; `『』` U+300E/U+300F nested |
| parenthetical | `（）`→`［］`→`〔〕` ladder (H.4.7) | `（）` reused at every depth; `【】` U+3010/U+3011 for items |
| terminator | omitted in 細別/examples/noun-phrase lists | inside / outside by scope |
| colon | `：` U+FF1A (H.4.2.5) | `：` U+FF1A |
| semicolon | forbidden (H.4.2.1) | unused (census 0) |
| range | `～` U+FF5E, inclusive, unit repeated (H.4.4) | `～` U+FF5E, inclusive (U+301C never) |
| page reference | forbidden (10.6) | `〔p.8～20 参照〕` |

Census evidence for the byte values is recorded in the profile itself.

### `zh-CN` — GB/T 15834—2011

| Construct | Mark |
|---|---|
| 句号 | `。` U+3002 |
| 逗号 | `，` U+FF0C |
| 顿号 | `、` U+3001 |
| 分号 / 冒号 | `；` U+FF1B / `：` U+FF1A |
| 问号 / 叹号 | `？` U+FF1F / `！` U+FF01 |
| quotes | `“ ”` U+201C/U+201D outer, `‘ ’` U+2018/U+2019 inner (4.8.3.4) |
| brackets | `（）` U+FF08/U+FF09; `［］` U+FF3B/U+FF3D; `〔〕` U+3014/U+3015; `【】` U+3010/U+3011 — by role (4.9.3) |
| 书名号 | `《 》` U+300A/U+300B outer, `〈 〉` U+3008/U+3009 inner |
| 破折号 | `——` U+2014 ×2 |
| 省略号 | `……` U+2026 ×2 |
| 间隔号 | `·` U+00B7 |
| 连接号 | `-` U+002D short, `—` U+2014 one-character, `～` U+FF5E wave |
| 着重号 | `．` U+FF0E (a positional mark, set under the text) |
| 分隔号 | `/` U+002F |

GB/T 15834 also prescribes **position and width** (clause 5): 句读 marks
sit at the lower left of their character cell and may not open a line; the
two halves of a quote, bracket or title mark each occupy one cell, the
opening half may not end a line, the closing half may not begin one;
破折号 and 省略号 occupy two cells and may not break across lines; a
full-width mark at a line end may be compressed to half width. The
profile records these as `position` data — typesetting hints the
typesetter consumes, never characters rhoella inserts.

### `zho-Hant-TW` — 教育部《重訂標點符號手冊》修訂版（民國97年12月）

| Construct | Mark |
|---|---|
| 句號 / 問號 / 驚嘆號 | `。` U+3002 / `？` U+FF1F / `！` U+FF01 — single-cell marks sit 居正中 |
| 逗號 / 頓號 / 分號 / 冒號 | `，` U+FF0C / `、` U+3001 / `；` U+FF1B / `：` U+FF1A |
| 引號 | `「」` U+300C/U+300D outer（單引號）, `『』` U+300E/U+300F inner（雙引號）— single OUTER, double INNER |
| 夾注號 | `forms: {parens: 甲式, dash_pair: 乙式}` — `（）` U+FF08/U+FF09 / `──` U+2500 ×2 per half |
| 破折號 | `──` U+2500 ×2, two cells — never U+2014 |
| 刪節號 | `……` U+2026 ×2, two cells |
| 書名號 | `forms: {positional: 甲式, angle_brackets: 乙式}` — `《》` book, `〈〉` article |
| 專名號 | positional (underline), 直行左旁/橫行之下 |
| 間隔號 | `．` U+FF0E — not U+00B7, not U+2027 |
| 連接號 | `forms: {em_dash: 甲式, welle: 乙式}` — `—` U+2014 / `～` U+FF5E |
| 省略 | 頓號 alternative: the small dot beside the ordinal (1. 2. 3.), zero cells |

Census (the handbook's own text, 7,290 chars): 「」 41 pairs, 『』 4,
“” 0; ．23; ── 20 pairs, —— 0; …… 27 pairs.

### `zho-Hant-HK` — 公務員事務局《政府公文寫作手冊》第三版總論（2019-05）

| Construct | `chinese_traditional` (default) | `english_influenced` |
|---|---|---|
| quotes | `「」` outer, `『』` inner — the Traditional style | `“”` outer, `‘’` inner — the manual's prose style |
| 破折號 | `──` U+2500 ×2, two cells, unbreakable — the manual states the form | same |
| 省略號 | `……` U+2026 ×2; same role as「等」, never with it | same |
| 逗號 / 頓號 / 分號 | CSB 附錄一 §2; enumeration items end with ；(以及 before the last) | same |
| 冒號 | no two in one sentence; scope reaches the sentence end (§8) | same |
| 書名號 | `《》` outer, `〈〉` inner, nested《〈…〉…》 | same |
| 間隔號 | `·` U+00B7 (GB/T by reference; official titles attest ‧ U+2027) | same |
| 連接號 | `-` / `—` / `～` by role (GB/T by reference) | same |
| line rules | 逗號和句號 not at line start; opening quotes/brackets not at line end (para 14) | same |

Census: the manual's prose — 101 “” pairs against one 「」 pair, ── 9
pairs, —— 0; the government press releases — 14 「」 pairs, no curly
pair. GB/T is the manual's stated REFERENCE (para 14 可參考), not an
adoption; the profile carries the manual's own bytes where they depart
from it.

## Acceptance

1. `ja` (both variants) and `zh-CN` reproduce their censuses
   byte-exactly — `spec/punctuation_spec.rb` asserts every mark's code
   points against the values above, read from real profile data.
2. Per-profile parity goldens for the quote, nesting, terminator and
   spacing constructs live in the same spec: each golden is a construct
   path plus the expected byte sequence.

## Not in scope

- Emitting punctuation into a document. That is the renderer's act; the
  profile only says which marks and which placement.
- Rewriting an author's prose.
- Number formatting (plurimath), list conjunction (CLDR list patterns),
  collation, citation style (the ISO 690 grammar in relaton-render).
