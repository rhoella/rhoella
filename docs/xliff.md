# XLIFF 2.2 round-trip — Core and the Plural, Gender, and Select module (`pgs:1.0`)

`rhoella#464`. This document specifies the `Rhoella::Xliff` surface — the
export of Fluent (FTL) and MessageFormat 2 messages to an OASIS XLIFF 2.2
document and the import back to message source — the mapping to the
Plural, Gender, and Select module, the loss report, the supported subset
and its limits, and the `rhoella xliff` CLI.

## The standards

| Part | Standard | What is used |
|---|---|---|
| Core | OASIS XLIFF Core Version 2.2, Committee Specification 01, 2025-03-13 (`docs.oasis-open.org/xliff/xliff-core/v2.2/cs01/xliff-core-v2.2-cs01-part1.html`), namespace `urn:oasis:names:tc:xliff:document:2.2` | `<xliff version="2.2" srcLang trgLang>`, `<file id original>`, `<unit id>`, `<notes><note appliesTo>`, `<segment id><source><target>`, inline `<ph id disp>`, `<originalData><data id>`, `<group>` |
| Module | XLIFF 2.2 Part 2 (Extended), §4.9 Plural, Gender, and Select Module, namespace `urn:oasis:names:tc:xliff:pgs:1.0` | the module attributes `pgs:switch` on `<unit>` (`<selector>:<variable>`, selector ∈ `plural`, `ordinal`, `gender`, `select`, space-separated for a tuple) and `pgs:case` on `<segment>` (space-separated tuple of values; plural and ordinal: numeric value or plural keyword; gender: `feminine`, `masculine`, `neuter`, `other` or another grammatical gender; select: any value or `other`) |

The exporter also writes one extension attribute in the namespace
`urn:rhoella:xliff:1.0`: `rh:format="ftl|mf2"` on each `<unit>` — the
expression syntax the `<ph disp>` values use (XLIFF allows attributes from
other namespaces on core elements). A foreign XLIFF without `rh:format`
is read with the `format:` passed to `import`.

## API

```ruby
xml    = Rhoella::Xliff.export(source, format: :ftl, ...).text   # an XLIFF 2.2 document
source = Rhoella::Xliff.import(xml, format: :ftl).text           # message source again
```

### `Rhoella::Xliff.export(source, format: :ftl, id: nil, source_language: "en", target_language: nil, original: nil, kinds: nil)`

- `format` — `:ftl` (default): the source holds any number of Fluent entries
  (messages, terms, attributes); unit ids are the message ids, `msg.attr` for
  attributes and `-term` / `-term.attr` for terms. `:mf2`: the source is one
  MessageFormat 2 message; the unit id is `id || "m"`.
- `id` — the `<file id>` for FTL (default `"f1"`); the unit id for MF2.
- `source_language` — `srcLang` (default `"en"`); `target_language` — `trgLang`
  when given; `original` — the optional `<file original>`.
- `kinds` — an optional `{ variable => :plural | :ordinal | :gender | :select }`
  override of the pgs selector-kind classification (see below).

Returns a `Rhoella::Xliff::Result` with the same shape as
`Rhoella::Migrate::Result`: `text` (the XML), `format` (`:xliff`), `id` (the
file id), `arguments` (`{}`), `losses` (`Loss(severity, category, message)`),
`losses?`, `to_h`.

### `Rhoella::Xliff.import(xliff, format: :ftl, translation: :target)`

- `format` — `:ftl` (default) or `:mf2`: the source syntax to emit; it must
  equal the `rh:format` the exporter recorded (`UnsupportedError` for a
  cross-format import of a rhoella-exported document).
- `translation` — `:target` (default): a segment's `<target>` is used when it
  carries one (a returned translation), else its `<source>`; `:source` always
  reads `<source>`.

Returns a `Result` with `text` (the FTL / MF2 source), `format`, `id` (`nil`),
`losses`, `losses?`, `to_h`.

### Errors

| Error | Raised for |
|---|---|
| `Rhoella::Xliff::ParseError` | malformed XML (unterminated tags/attributes, mismatched closing tags, unbound namespace prefixes, unknown entities), a root that is not XLIFF 2.x, a missing `<unit id>`, a duplicate unit id, a `<segment>` without `<source>`, `pgs:case` without `pgs:switch` on the unit, a case/switch length mismatch, a malformed `pgs:switch` item, duplicate `pgs:case` tuples, a missing `<data>` for a `dataRefStart` |
| `Rhoella::Xliff::UnsupportedError` | a well-formed construct outside the subset — XLIFF version other than 2.0/2.1/2.2, a DOCTYPE, inline `<pc>` / `<mrk>` / `<cp>` / `<ec>` / `<sc>`, `<ignorable>`, a cross-format import, an MF2 message with `.input`/`.local` declarations, an MF2 selector that uses both an explicit `"other"` key and a `*` catch-all, an FTL source with duplicate message ids, an XML-unrepresentable control character, a `pgs:case` value that cannot be a target-format variant key |
| `Rhoella::Xliff::SyntaxError` | the FTL / MF2 source does not parse for export |
| `ArgumentError` | an invalid `format`, `translation` or `kinds` value |

## The exported document

```xml
<?xml version="1.0" encoding="UTF-8"?>
<xliff xmlns="urn:oasis:names:tc:xliff:document:2.2" xmlns:pgs="urn:oasis:names:tc:xliff:pgs:1.0" xmlns:rh="urn:rhoella:xliff:1.0" version="2.2" srcLang="en">
  <file id="f1">
    <unit id="greeting" rh:format="ftl" pgs:switch="plural:count">
      <notes>
        <note appliesTo="source">Greeting</note>
      </notes>
      <segment id="greeting-1" pgs:case="one">
        <source>Hello, <ph id="1" disp="$who"/>! You have one item</source>
      </segment>
      <segment id="greeting-2" pgs:case="other">
        <source>Hello, <ph id="1" disp="$who"/>! You have <ph id="2" disp="$count"/> items</source>
      </segment>
    </unit>
  </file>
</xliff>
```

- **Units**: one `<unit>` per message value, per message attribute
  (`id="msg.attr"`) and per term (`id="-term"`, `-term.attr`). An
  attribute-only message exports its attribute units only.
- **Notes**: the contiguous `#` doc-comment lines directly above an entry
  become one `<note appliesTo="source">` (the leading `#` markers and one
  space are stripped). A comment not attached to an entry is dropped with a
  `comment-dropped` `:note` loss.
- **Inline codes**: every placeable / placeholder / markup becomes
  `<ph id="N" disp="…"/>`. `disp` is the expression source: in FTL the inside
  of the placeable (`$who`, `NUMBER($n, minimumFractionDigits: 2)`, `-brand`,
  `other.attr`); in MF2 the placeholder source as written (`{ $who }`,
  `{ $n :number }`, `{#b}`). One id per distinct `disp` within the unit (the
  same placeholder keeps its id across segments).
- **Text and attribute escaping**: `&`, `<`, `>` and CR are character
  references in text; `&`, `<`, `>`, `"` and whitespace (LF, CR, TAB as
  `&#10;`, `&#13;`, `&#9;`) are escaped in attribute values so XML
  attribute-value normalization cannot collapse them. A C0 control character
  other than tab/LF/CR is refused (`UnsupportedError`).
- **Empty FTL sources** (empty or comment-only files) export a `<file>` with
  no units; importing it yields the empty source.

## Selects → `pgs:1.0`

### Fluent (`{ $sel -> [k] … *[k] … }`)

- A select is mapped when its selector is a **plain variable** (`$name`) and
  every variant key matches `[A-Za-z0-9][A-Za-z0-9_.-]*`; the keys decide the
  pgs selector **kind** unless a `kinds` hint is given:
  - all non-numeric keys ⊂ CLDR plural keywords `{zero, one, two, few, many,
    other}` (at least one keyword) → `plural` (numeric keys are allowed in the
    case values);
  - all non-numeric keys ⊂ `{feminine, masculine, neuter, other}` → `gender`;
  - otherwise (or numeric keys only) → `select`.
- The **default arm** (`*[key]`) is the pgs fallback: its case value is
  `other` — the pgs catch-all for `select` and the `other` category for
  `plural`/`gender`; the two select identically, so the literal default key is
  normalized to `other` (`*[fallback]` → `pgs:case="other"`). When an explicit
  `[other]` arm exists beside a non-`other` default the select is not
  representable (both would map to `other`) and stays opaque.
- **Text around a select** is duplicated into each arm's segment;
  `pgs:switch="<kind>:<var>"` on the unit, one `<segment pgs:case="<key>">`
  per arm.
- **Nested selects** on plain variables expand to the module's multi-selector
  tuple form: `pgs:switch="plural:n select:g"` and `pgs:case="one feminine"`
  — the cartesian product of the arms, up to `MAX_SEGMENTS = 64` segments.
- A nested select on the same variable twice is not representable
  (`select-repeated-variable`); a nested select whose tuple arity differs
  between arms is not representable (`select-tuple-mismatch`).

### MessageFormat 2 (`.input … .match $v …`)

- Only variable selectors are representable (`.match $a $b` — single or
  multiple selectors). The `.input` declaration's function decides the kind:
  `:number` → `plural`; `:number select=ordinal` → `ordinal`; `:string` (or no
  function) → `select`; a `kinds` hint overrides.
- Variant keys: a key is the case value; the `*` catch-all is `other`. A
  selector position that uses both an explicit `"other"` key and a `*`
  catch-all is refused (`UnsupportedError` — both would be `pgs:case="other"`).
- A message with `.input`/`.local` declarations, or a `:local` selector, is not
  representable (`UnsupportedError`): declarations other than the selectors'
  own `.input`s have no place in the pgs module and re-importing without them
  would change the message.
- Simple and quoted (`{{…}}`) patterns without declarations map as one
  segment; placeholders and markup are `<ph>` codes.

### Opaque selects (loss categories)

An FTL select the module cannot express exactly is kept as an opaque `<ph>`
code whose `disp` is the select expression source (re-serialized from the
AST; the default arm's key normalized to `other` unless it collides with an
explicit `[other]`), and the export records a `:note` loss:

| Category | Cause |
|---|---|
| `select-not-pgs` | selector is not a plain variable (function call, message/term/member reference, literal), a key is not a pgs:case value (e.g. contains a space), a default arm collides with an explicit `[other]` arm, or a nested select is not pgs-mappable |
| `pgs-expansion-cap` | the tuple expansion exceeds `MAX_SEGMENTS` (64) segments |
| `select-tuple-mismatch` | the tuple schema (selector variables) differs between arms after nested expansion |
| `select-repeated-variable` | the same selector variable appears twice in a tuple |

The opaque `<ph>` round-trips verbatim (import inserts `disp` as a placeable),
so the message still formats identically — the select is simply not
translatable as `pgs:1.0` cases. The import reconstructs a `select-default`
note when a pgs unit has no `other` arm for a selector (the last arm becomes
the Fluent default).

Other export losses: `comment-dropped` (`:note`), `empty-pattern` (`:loss`, an
empty pattern is not exported).

## Import

- **FTL**: `pgs:switch` / `pgs:case` rebuild the select expression —
  single-selector `pgs:switch="plural:n"` becomes `{ $n -> [one] … *[other]
  … }` (the `other` arm is the `*` default; absent `other`, the last arm is
  the default with a `select-default` note), multi-selector tuples rebuild
  nested selects (grouped by the first selector's value, the `other` group
  marked `*`). Units are reassembled into FTL entries in document order:
  `id` = value, `id.attr` = attribute (attribute-only messages are emitted as
  `id =\n    .attr = …`), `-term` = term; notes become `#` comment lines above
  the entry; `<ph disp>` becomes `{ disp }` (or a select source with braces
  emitted verbatim); text is re-escaped into FTL (braces, brackets and
  asterisks as `{"{"}` / `{"["}` / `{"*"}` string literals, literal line
  breaks as `{"\u000A"}`, leading/trailing whitespace runs wrapped in
  literals).
- **MF2**: a unit with `pgs:switch` becomes `.input {$var :number}` (plural),
  `.input {$var :number select=ordinal}` (ordinal) or `.input {$var :string}`
  (gender / select) declarations plus `.match $v1 $v2` with `{{…}}` quoted
  variant patterns; `other` values become `*` catch-alls and the all-catchall
  fallback variant is moved last. A unit without a switch becomes a quoted
  `{{…}}` message. MF2 import expects exactly one unit.
- **Cross-format import** of a rhoella-exported document is refused; a foreign
  XLIFF (no `rh:format`) is interpreted with the requested `format:`.
- **Foreign shapes** read soundly: `<originalData><data id>` +
  `<ph dataRefStart>`, `<ph>code</ph>` (the code text inside the element),
  units inside `<group>`, other-namespace module elements (e.g.
  `<mda:metadata>`) ignored, CDATA sections, XLIFF versions 2.0/2.1/2.2.
- **Equality**: the imported source **formats identically** to the original
  for every input; the pinned corpora compare the formatted outputs (and the
  canonical AST for the vendored FTL corpus). The round trip is semantic:
  tuple-expanded selects re-import as equivalent nested selects, and a
  default arm's literal key normalizes to `other`.

## Supported subset and limits

- XLIFF **2.0 / 2.1 / 2.2** Core + `pgs:1.0`. XLIFF 1.2 is refused.
- Inline codes: only `<ph>`; `<pc>`, `<mrk>`, `<cp>`, `<ec>`, `<sc>` and
  `<ignorable>` are refused (`UnsupportedError`).
- No DTDs (`<!DOCTYPE` is refused); the document's own entities (`&amp;`,
  `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&#N;`, `&#xH;`) and CDATA are read.
- Fluent: parse-clean resources only (any parser error refuses the export);
  duplicate message ids are refused (unit ids must be unique); terms,
  attributes and comments round-trip; literal string/number placeables
  (`{"…"}`, `{5}`) are exported as text (they render as text).
- MessageFormat 2: one message per document; messages with `.input`/`.local`
  declarations are refused at export; the `.input` declarations of the
  selectors are consumed into `pgs:switch`.
- Cross-format conversion (FTL XLIFF → MF2 source) is not supported.
- Only the `max_segments` tuple expansion (64) is applied; the pgs module's
  selector-type keyword for a Fluent select is a documented heuristic
  (`kinds:` overrides it).

## Corpus and verification

- `testsuite/fuzz/xliff-corpus.json` (26 cases: `ftl/*` and `mf2/*`) — the
  round-trip corpus. Each case pins the formatted outputs for its parameter
  sets (the imported source must reproduce them), the export loss categories,
  and the `pgs:switch` / `pgs:case` mapping. `ruby tools/xliff_oracle.rb`
  regenerates it; `ruby tools/xliff_oracle.rb --check` verifies it in CI;
  `spec/xliff_spec.rb` replays it.
- The vendored FTL corpus sweep (in `spec/xliff_spec.rb`): all 129 `*.ftl`
  files under `testsuite/` — 68 have parse errors (intentional junk fixtures,
  skipped), 55 round-trip with the canonical AST preserved, 6 are refused
  loudly (`UnsupportedError`: control characters, duplicate ids).
- `spec/xliff_spec.rb` also pins the document shape, the pgs mapping rules,
  the opaque fallbacks, the import shapes and the error contract;
  `spec/cli_spec.rb` pins the CLI.

## CLI (gem executable and standalone binary)

Both distributions carry `xliff export` and `xliff import` with the same
output lines and exit codes (the standalone Rust binary since rhoella-rs
0.3.79, `rhoella-rs` PR #155). `migrate icu-mf1` is gem-only.

```
rhoella xliff export FILE [--format ftl|mf2] [--source-locale L] [--target-locale L] [--out FILE] [--json]
rhoella xliff import FILE [--format ftl|mf2] [--out FILE] [--source] [--json]
```

`export` writes the XLIFF document — to standard output, or `--out FILE`
(default format `ftl`; `--source-locale` defaults to `en`, `--target-locale`
sets `trgLang`). `import` reads a document (preferring `<target>`, `--source`
forces `<source>`) and prints the message source. Loss records go to standard
error as `FILE: severity [category]: message`, followed by the summary
`xliff export: 1 file(s), M loss(es), K error(s)` (or `xliff import: …`).
Exit 0 on success (losses are reported, not failures), 1 when the source /
document could not be exported or imported, 2 on a usage error or a missing
file. `--json` prints the `{ files: [{ path, format, id, text, losses }],
summary: { files, errors, losses } }` document instead of the text.
