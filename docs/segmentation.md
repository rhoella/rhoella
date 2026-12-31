# Unicode text segmentation — grapheme, word, sentence and line breaks

`rhoella#442` (UAX #29 grapheme clusters and word boundaries, UAX #14 line-break
opportunities over the sealed CLDR segment rules). This document specifies the
segmentation data model, the rule interpreter, the public surfaces, the offset
convention, the oracle and the differential gates.

The Ruby implementation (`reference/ruby/rhoella/segmentation.rb`) is the
normative reference arbiter. It evaluates the **baked rules as data** — the
engine embeds no break-property tables and no ICU: the rules come from
rhoella-cldr's sealed `segmentation-rules.json` (the CLDR 49.1
`common/segments/*.xml` rulesets) and the property tables from the sealed
`unicode-properties.json` (UCD 18.0.0).

## Boundary and invariants

- **Code-only engine; sealed data.** The rules and the properties resolve
  through `Rhoella::Cldr` (`segmentation_rules`, `unicode_properties`) — the
  checksum-verified `Data` layer. A missing or corrupted package raises
  `Rhoella::CldrError`; an unknown `segment` kind raises `ArgumentError`.
- **Code point offsets.** Boundary offsets are Unicode scalar-value indices
  into the text — the character index of Ruby and Python, so `text[0...offset]`
  slices at a boundary and an astral character (an emoji, a CJK extension-B
  ideograph) counts as one. The oracle records `offset_unit: "code_point"`.
- **Boundary-list shapes.**
  - UAX #29 kinds (grapheme, word, sentence): the list always starts with `0`
    and ends with the text length; the empty text yields `[0]`.
  - UAX #14 line-break opportunities: UAX #14 LB2 never breaks at the start of
    text and LB3 always breaks at the end — the list has no `0`, every break
    position in `(0, n]` including mandatory breaks (after BK, CR, LF, NL),
    ending with `n`; the empty text yields `[]`.
- **Locale inheritance.** A `locale:` selects a baked CLDR locale override
  through the subtag ladder (`ja-JP` → `ja`, `zh-Hant-TW` → `zh-Hant`,
  `el-GR` → `el`, `zh-Hans` → `zh`); a locale with no override section (or
  `nil`) evaluates the root chain unchanged — never another locale's rules.
- **Deterministic.** The same text, kind and locale always produce the same
  offsets; the ruleset is compiled once per Context and reused.

## Public surfaces

| Surface | Returns | Notes |
|---|---|---|
| `Rhoella.grapheme_boundaries(text, locale: nil)` | Array<Integer> | UAX #29 extended grapheme-cluster boundaries (rules GB3–GB13: CRLF, controls, Hangul, Extend/ZWJ/SpacingMark/Prepend, the Indic conjunct rule GB9c, emoji ZWJ sequences, regional-indicator pairs) |
| `Rhoella.word_boundaries(text, locale: nil)` | Array<Integer> | UAX #29 default word boundaries (WB3–WB16: newlines, ZWJ × ExtPict, WSegSpace pairs, the ignore rule, AHLetter/MidLetter/Hebrew_Letter/quote joins, Numeric joins, Katakana, ExtendNumLet, RI pairs) |
| `Rhoella.sentence_boundaries(text, locale: nil)` | Array<Integer> | UAX #29 default sentence boundaries (SB3–SB11 + SB998: paragraph separators, the ignore rule, ATerm abbreviation guards, sentence terminators, closing punctuation and trailing spaces). The CLDR abbreviation suppressions (`Rhoella.sentence_suppressions`) are a separate vocabulary the caller applies |
| `Rhoella.line_break_opportunities(text, locale: nil)` | Array<Integer> | UAX #14 break opportunities (LB4–LB31 over the CLDR line ruleset: mandatory breaks, spaces and glue, quotes, numeric runs LB25, Hangul, the aksara rules LB28.11–LB28.14, regional indicators, emoji modifiers) |
| `Rhoella.segment(text, kind, locale: nil)` | Array<String> | the substrings between consecutive boundary offsets; `kind` is `:grapheme`, `:word`, `:sentence` or `:line` (strings and the aliases `graphemes`, `words`, `sentences`, `lines`, `grapheme_cluster(s)` are accepted) |
| `Rhoella::Segmentation.boundaries(kind, text, locale: nil)` / `.segments(...)` | the engine entry points the module functions call | |
| `Rhoella::Cldr.segmentation_rules` / `.unicode_properties` | Hash (deep-frozen) | the raw artifacts behind the engine |

Word-likeness classification (ICU's `isWordLike`) is **not** part of the
surface: the UAX #29 default word boundaries define no such classification
(ICU's flag is an implementation heuristic over dictionaries and scripts);
callers that need it inspect the segment text against the Unicode properties.
`segment(text, :word)` returns every segment, including whitespace and
punctuation segments.

Every surface accepts the explicit `context:` seam through the standard
`RecordReturns` wrapper and runs under `Rhoella::Context.current`; the compiled
rulesets live in the Context memo under `[:cldr, :segmentation, kind, locale]`,
so `Cldr.reset!` / `data_path=` drop them with the rest of the compiled CLDR
state, and worker Ractors compile their own copies.

## Artifacts (rhoella-cldr 0.2.51)

- **`data/segmentation-rules.json`** (CLDR 49.1.0, unicode_version 18.0.0) —
  the rule chains, verbatim from `common/segments/*.xml` in source order:
  - root rulesets: `grapheme` (18 variables, 13 rules), `word` (22, 22),
    `sentence` (18, 11), `line` (67, 84);
  - `locales` override sections: `el` (sentence `$STerm` += `;` and U+037E),
    `en-US-POSIX` (word `$MidNumLet` − `.`, `$MidNum` + `.`), `ja` (word
    `$Hiragana` / `$Ideographic` + rules 13.3, 13.4; line `$ID` += `$CJ`,
    `$NS`), `zh` and `zh-Hant` (line `$ID`, `$NS`);
  - `properties_artifact` (`unicode-properties.json`) and
    `suppressions_artifact` (`segmentations.json` — the sentence-break
    suppression lists already exposed as `segmentations` /
    `sentence_suppressions`).
- **`data/unicode-properties.json`** (UCD 18.0.0) — the 18 properties the rules
  match on as complete, sorted, disjoint inclusive `[lo, hi]` ranges (26,312
  ranges) with the UCD alias tables: `Grapheme_Cluster_Break`, `Word_Break`,
  `Sentence_Break`, `Line_Break`, `Indic_Conjunct_Break`,
  `Extended_Pictographic`, `General_Category`, `Script`, `East_Asian_Width`,
  `Ideographic`, `Block`, `Canonical_Combining_Class`, `Case_Ignorable`,
  `Cased`, `Lowercase`, `Uppercase`, `Soft_Dotted`,
  `Logical_Order_Exception`.

## The rule interpreter

### Notation (TR35 Part 5, Segmentations)

A ruleset is `$name = pattern` variable definitions plus ordered rules. A
boundary rule carries exactly one marker — `÷` (break allowed) or `×` (no
break): the pattern left of the marker must match a suffix of the text before
the boundary and the pattern right of it a prefix starting at the boundary.
Patterns support `|` alternation, `( )` grouping, `*` `+` `?` quantifiers,
`[ ... ]` UnicodeSet (union by juxtaposition, `&` intersection and `-`
difference left to right, leading `^` complement, nested sets, `$name`
references, `\p{...}` / `\P{...}` escapes, `\uXXXX` escapes, literal
characters), bare `\p{...}`, `.` (any character), the `^` start-of-text anchor
(`$sot`) and the `(?!.)` end-of-text lookahead (`$eot`).

**Rule order is numeric id order, as a decimal number** — `8 < 8.1 < 9 <
15.3 < 15.11 < 15.21 < 15.4` (the TR35 rule; the CLDR source order is already
in this order). The first rule whose left and right patterns both match
decides the boundary. Start-of-text and end-of-text are implicit (UAX #29:
`sot ÷`, `÷ eot`; UAX #14: LB2 `sot ×`, LB3 `÷ eot`); when no rule matches,
the implicit `Any ÷ Any` breaks. The comment id is kept only for diagnostics.

Examples from the baked chains:

```
grapheme  [3]    $CR × $LF
          [9]    × ($Extend | $ZWJ)
          [11]   $ExtPict $Extend* $ZWJ × $ExtPict
          [12]   ^ ($RI $RI)* $RI × $RI
          [13]   [^$RI] ($RI $RI)* $RI × $RI
word      [4]    (?<X>[^$CR $LF $Newline]) ($Extend | $Format | $ZWJ)* → ${X}
          [6]    $AHLetter × ($MidLetter | $MidNumLetQ) $AHLetter
          [7.1]  $Hebrew_Letter × $Single_Quote
line      [9]    (?<X>[^$BK $CR $LF $NL $SP $ZW]) ($CM | $ZWJ)* → ${X}
          [10]   ($CM | $ZWJ) → A
          [25.05] $NU ($SY | $IS)* × $PO
          [26.01] $JL × $JL | $JV | $H2 | $H3
```

### Variable resolution (CLDR inheritance as textual substitution)

A reference to `$X` resolves to the **final** definition of `$X` — the
locale's redefinition — so root variables that mention `$X` see the locale's
class: the el sentence override `$STerm = [[$STerm] [\u003B \u037E]]` reaches
the root `$SATerm = [$STerm $ATerm]` (Greek `;` breaks sentences), and the
en-US-POSIX word overrides reach the root `$MidNumLetQ = [$MidNumLet
$Single_Quote]` (`foo.bar` splits in POSIX). A **self-reference** inside a
definition resolves to the *previous* definition of the same variable (el's
`$STerm`, ja's `$Hiragana = ($Hiragana $FE*)`); a variable defined nowhere is
the **empty set** — CLDR 49.1's ja word rules reference an undefined `$FE`,
so `$FE*` matches empty and the ja rules reduce to their base classes. A
circular definition raises `CldrError`.

This matches ICU's behaviour (Node `Intl.Segmenter` with `el` / `en-US-POSIX`
— the gate compares them), which implements its own locale rule files with the
same effect.

### Transform rules (UAX #29 §6.2, UAX #14 LB9/LB10)

Two rules in each chain are not boundary rules — they transform how the
characters are classified for the rules around them:

- **The ignore rule** `(?<X>[^SEP]) (IGN)* → ${X}` (word 4: SEP = CR LF
  Newline, IGN = Extend | Format | ZWJ; sentence 5: SEP = ParaSep,
  IGN = Extend | Format; line 9: SEP = BK CR LF NL SP ZW, IGN = CM | ZWJ).
  A character is **attached** when it is an IGN character whose previous raw
  character matches the capture class `[^SEP]`. At the ignore rule's position
  the pair rule `(¬SEP) × IGN` marks a boundary before an attached character as
  no-break (and a boundary inside a run of ignore characters as no-break, since
  every ignore character is itself in `¬SEP`). Every later rule is evaluated on
  the **collapsed unit sequence**: one unit per base character with its
  attached ignore characters folded into it (UAX #29 §6.2's "treat X (IGN)* as
  X") — so `$RI $Extend` counts as one regional indicator, `$Close $Extend`
  as one close punctuation, and the rules never see the attached characters.
  Rules **before** the ignore rule read the raw character classes (UAX #29's
  WB3c `$ZWJ × $ExtPict` and WB3d `$WSegSpace × $WSegSpace`; UAX #14's LB8a
  `$ZWJ ×`; UAX #14's LB4–LB8).
- **The remap rule** `( $CM | $ZWJ ) → A` (line 10, LB10): an ignore character
  no base absorbed — at the start of the text or after a SEP character — is a
  unit of its own whose class is the remap target `A` = `$AL`. The engine
  classifies such a unit by the representative code point U+0061 (`a`:
  Line_Break=AL, gc=Ll, East_Asian_Width=Na — none of the extra properties the
  line rules test), so every rule atom sees an ordinary AL character.

### Engine shape

Per compiled ruleset: the class registry (every `CharClass` node has a bit in
the per-ruleset flag mask), a per-code-point flag cache (code point → the
bitmask of classes it belongs to, computed from the sealed property ranges),
and each rule side compiled into a small pattern (`CPat`): single-class atoms
are mask tests, single-class quantifiers are greedy run walks (`Star`,
`Plus`, `Maybe`), anchors are zero-width checks, sequences/alternations/
repetitions recurse. The boundary scan evaluates the steps in order at each
position with a greedy backtracking matcher (existence semantics — identical
to the anchored regular-expression reading of the rules).

The compiled rulesets live in the Context memo (`[:cldr, :segmentation, kind,
locale]`); the artifacts are read once through `Rhoella::Data`.

## Rulings (observed differences against the UCD 18.0.0 default tests)

The UCD default break tests and the baked CLDR 49.1 rules disagree in three
documented places; the engine follows the baked CLDR rules and the gates
record the rulings:

1. **GB9c revision (grapheme, 10 UCD 18.0 lines).** UCD 18.0 changed GB9c to
   `\p{InCB=Linker} \p{InCB=Extend}* × \p{InCB=Consonant}` (Change 187-C47);
   CLDR 49.1's rule 9.3 is the earlier form
   `$LinkingConsonant $ConjunctExtender* $ConjunctLinker $ConjunctExtender* ×
   $LinkingConsonant` (a leading consonant required). Lines with a linker
   directly before a consonant and no leading consonant (`094D × 0915`, …)
   break in the engine and join in UCD 18.
2. **LB12a and BA (line, 9 UCD 18.0 lines).** UAX #14 Table 4's test-rule
   mapping and CLDR 49.1 exclude BA: `[^SP BA HY HH] × GL`. The UCD 18.0
   `LineBreakTest` rules were generated from the body text `[^SP HY HH] × GL`,
   so lines with BA (or BA + attached CM/ZWJ) before GL differ — the engine
   breaks (the CLDR rule).
3. **Line_Break `@missing` defaults (line, 75 UCD 18.0 lines).** The baked
   unicode-properties.json fills the gaps of UCD `extracted/DerivedLineBreak.txt`
   with XX, but that file assigns defaults to unassigned code points through
   `@missing` directives (`1FC00..1FFFD`, `1F000..1F7FF`, `1F900..1FAFF`,
   `3400..4DBF`, `4E00..9FFF`, `F900..FAFF`, `20000..2FFFD`, `30000..3FFFD` →
   Ideographic; `20A0..20CF` → Prefix_Numeric). Lines pairing U+1FFFD
   (reserved, Extended_Pictographic, ID in UCD 18.0) with its neighbours
   differ because the bake says XX (resolved to AL). This is a rhoella-cldr
   bake defect (the bake must honor `@missing`); the engine follows the baked
   table until the re-bake lands.

Rulings 1–2 are CLDR-data vs UCD-test revisions; ruling 3 is a data-bake gap.

## Oracle and gates

- **`tools/segmentation_oracle.rb`** — the cross-leg oracle: **281 cases**
  (55 grapheme, 92 word, 41 sentence, 85 line, 8 `segment` cases) over a
  multilingual corpus (Latin, Greek, Cyrillic, CJK, Hangul, Arabic, Hebrew,
  Devanagari and Indic conjuncts, Thai, emoji ZWJ sequences / flags /
  modifiers / keycaps, combining marks, newline forms) and the locale
  override matrix (el, en-US-POSIX, ja, zh, zh-Hant and their ladders). Each
  case: `kind`, `locale` (null = root), `text`, `want` (code point offsets —
  or the segments for the `*_segments` kinds); the payload carries
  `cldr_release`, `unicode_version` and `offset_unit: "code_point"`. The Rust,
  TypeScript and Python legs replay the oracle byte-identically.
- **`tools/segmentation_gate.rb`** — the ICU differential gate: Node
  `Intl.Segmenter` (grapheme, word, sentence) vs the engine over the oracle
  corpus, a 20-samples-per-class pair/triple matrix and multilingual prose
  (**3,248 cases** at Node 24.24.0 / ICU 78.3 / CLDR 48.0 / Unicode 17.0):
  grapheme 1,141 agree, sentence 560 agree, word 1,537 agree, 10 ruled
  `icu-dictionary-word` (ICU's dictionary break engines segment Japanese,
  Chinese and Thai words where the rule-based UAX #29 default rules the CLDR
  chains implement break at class boundaries). Exit 1 on undocumented
  differences; `SEGMENTATION_GATE_SKIP=1` skips.
- **`tools/line_break_gate.rb`** — the UCD 18.0.0 default break-test gate
  (files fetched once from unicode.org, sha256-pinned, cached under
  `~/.cache/rhoella/ucd-18.0.0`; `UCD_CACHE` overrides): **22,655 cases** —
  GraphemeBreakTest 853 (843 pass, 10 ruled gb9c-revision), WordBreakTest
  1,944 pass, SentenceBreakTest 512 pass, LineBreakTest 19,346 (19,262 pass,
  75 ruled property-default + 9 ruled lb12a-ba-gl). `LINE_BREAK_GATE_SKIP=1`
  skips.

## Cross-leg contract

The four legs export the same five surfaces: `grapheme_boundaries`,
`word_boundaries`, `sentence_boundaries`, `line_break_opportunities`,
`segment` (snake_case id in `surfaces.json`; the ports' idiomatic names on
their modules). Each leg replays the 281-case oracle byte-identically; the
gates are local development gates the ports may also run against their
engine. The Ruby reference is the arbiter; the Rust core implements the same
interpreter for its native surface.
