# The Fluent (FTL) Engine: Syntax, Parser, AST, Resolution, and Conformance

This document specifies the Rhoella Fluent engine (`reference/ruby/rhoella.rb`,
`rhoella-rs/src/lib.rs`, `rhoella-ts/src/index.ts`, `rhoella-py/rhoella/__init__.py`):
the supported FTL language subset, the v3 spec-shaped line-machine parser with
junk recovery, the intermediate representation (AST), UTF-16 surrogate-straddle
decoding (`rhoella-rs#38`), the `Bundle` construction and error model, the
`Formatter` resolution semantics (term isolation, cycle detection, placeable
budget, normative bidi-isolation default, and text-only transforms), native
lane dispatch, and the single-source conformance pipeline (`rhoella-testsuite`).

## Architectural invariants

- **Zero CLDR coupling in core resolution.** Pure Fluent parsing and resolution
  (messages, attributes, terms, variables, string/number literals, exact-key
  selectors, custom registered functions) never touch `rhoella-cldr`. Only
  numeric plural selector arms (`{ $n -> [one] ... *[other] ... }`) and the
  locale-aware builtins (`NUMBER` with `locale:` or a data-driven option,
  every `DATETIME` call, `SPELLOUT`, `ORDINAL`, `LIST`) trigger lazy package
  loading.
- **Normative publication default (`use_isolating: false`).** Upstream
  `fluent.js` and `fluent-rs` default `useIsolating` to `true` because they
  target interactive UI surfaces. Rhoella feeds normative standards publication
  (Metanorma documents, Kaleidl label catalogs), where Unicode bidi isolation
  marks (`U+2068` FSI / `U+2069` PDI) corrupt published artifacts and golden
  test vectors. `use_isolating` MUST default to `false` across all four legs;
  hosts targeting bidi UI surfaces opt in explicitly (`use_isolating: true`).
- **Four-leg byte identity.** Every valid and error output is verified against
  shared snapshots in `rhoella-testsuite` (Ruby reference arbiter → Rust core →
  TypeScript/napi → Python/PyO3), including exact `ParseError` and
  `ResolutionError` message text (`parse-errors.json`).

---

## Lexical grammar and supported FTL subset (EBNF)

Line terminators are `CRLF` (`\r\n`), `CR` (`\r`), or `LF` (`\n`).

```ebnf
Resource       ::= (Entry | Comment | BlankLine | Junk)*
Comment        ::= ("#" | "##" | "###") [^\r\n]*
Entry          ::= (Message | Term)
Message        ::= Identifier WS* "=" WS? Pattern? Attribute*
Term           ::= "-" Identifier WS* "=" WS? Pattern Attribute*
Attribute      ::= Indent "." Identifier WS* "=" WS? Pattern

Identifier     ::= [A-Za-z] [A-Za-z0-9_-]*
FunctionId     ::= [A-Z] [A-Z0-9_-]*
WS             ::= [ \t]
Indent         ::= [ \t]+

Pattern        ::= Element+
Element        ::= Text | Placeable
Placeable      ::= "{" PWS? Expression PWS? "}"
PWS            ::= ([ \t] | "\r\n" | "\r" | "\n")*

Expression     ::= InlineExpr | SelectExpr
InlineExpr     ::= StringLiteral
                 | NumberLiteral
                 | VariableRef
                 | MessageRef
                 | TermRef
                 | FunctionRef
                 | Placeable

VariableRef    ::= "$" Identifier
MessageRef     ::= Identifier ("." Identifier)?
TermRef        ::= "-" Identifier ("." Identifier)? CallArguments?
FunctionRef    ::= FunctionId CallArguments

CallArguments  ::= "(" PWS? (Argument (PWS? "," PWS? Argument)* (PWS? ",")?)? PWS? ")"
Argument       ::= NamedArgument | InlineExpr
NamedArgument  ::= Identifier PWS? ":" PWS? (StringLiteral | NumberLiteral)

SelectExpr     ::= Selector PWS? "->" PWS? Variant+
Selector       ::= VariableRef | StringLiteral | NumberLiteral
                 | FunctionRef | TermAttrRef | MessageAttrRef
Variant        ::= PWS? "*"? "[" PWS? VariantKey PWS? "]" WS? Pattern
VariantKey     ::= NumberLiteral | Identifier ([ \t]+ Identifier)*

StringLiteral  ::= '"' (StringChar | Escape)* '"'
Escape         ::= '\\"' | '\\\\' | '\\u' Hex{4} | '\\U' Hex{6}
NumberLiteral  ::= "-"? [0-9]+ ("." [0-9]+)?
```

Grammar constraints enforced as `ParseError` (turning the entry into Junk in
`Bundle#add_resource` / `parse_with_junk`):
1. **Text has NO escape sequences.** Backslashes in plain text are literal;
   escapes (`\"`, `\\`, `\uXXXX`, `\UXXXXXX`) exist ONLY inside quoted string
   literals.
2. **Lowercase callables are invalid.** `FunctionRef` requires
   `/\A[A-Z][A-Z0-9_-]*\z/`; calling a lowercase identifier (`{ foo() }`) raises
   `ParseError("message is not callable")` (or `"message attribute is not
   callable"` for `{ foo.bar() }`).
3. **Function references require parentheses.** A bare uppercase identifier
   without `(` is a `MessageRef` unless followed by call syntax; a parsed
   function ref without call arguments raises
   `ParseError("function reference requires call arguments")`.
4. **Term values may not be selectors.** `{ -term -> ... }` without an
   attribute raises `ParseError("term value may not be a selector")`;
   `{ -term.attr -> ... }` IS valid.
5. **Mandatory default arm.** Every `SelectExpr` MUST contain exactly one
   `*`-prefixed default variant; missing default raises
   `ParseError("selector without default arm")`.
6. **Variables are not callable.** `{ $var() }` is a `ParseError`.

---

## Parser v3: the line-machine state transition model

`Rhoella::Parser` (mirrored by `rhoella-rs`'s single-pass line machine —
~98 µs on the benchmark corpus, ~1.5× `fluent-rs`) operates in two phases:
**block segmentation** followed by **pattern/expression parsing with junk
recovery**.

### Phase 1: Line segmentation and block boundaries

Input is split on `/\r\n|\r|\n/` (stripping one trailing empty line when
`lines.size > 1`). The machine holds a current `Block(id, value_lines, attrs,
current_section)` or `nil`:

| Current line | Condition | Transition |
|---|---|---|
| Matches `ID_LINE` (`/^(-?[A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]?(.*)$/`) | Any | Close current block; open new `Block(id, value: [rest], attrs: {}, current: :value)`. |
| Matches `COMMENT` (`/^#{1,3}/`) | Any | Close current block; set `block = nil`. |
| Blank (`strip.empty?`) | `block == nil` | Ignore. |
| Blank (`strip.empty?`) | `block != nil` | Look ahead past consecutive blank lines to `nxt`: if `nxt` begins with `[ \t]` OR `unbalanced?(block)` is true, append `""` to `current_section`; otherwise close `block`. |
| Indented (`^[ \t]`) AND `strip` matches `ATTR_LINE` (`/^\.([A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]?(.*)$/`) | `block != nil` | Start attribute section `block.attrs[attr] = [rest]`; set `block.current = attr`. |
| Indented (`^[ \t]`) OR `unbalanced?(block)` | `block != nil` | Append raw line to `block.current_section` (unbalanced `{` keeps a placeable open across unindented lines!). |
| Any other unindented line | `block != nil` | Close current block; record `Error(type: "Parser", desc: "junk line ...")`; set `block = nil`. |
| Any other unindented line | `block == nil` | Consume as Junk; record `Parser` error; continue. |

### Multiline dedent rule

When closing a section (`value` or an attribute):
1. Strip leading/trailing blank-only lines according to Fluent multiline rules
   (the value line on the same line as `=` is never dedented; continuation
   lines share a common minimum indent computed over non-blank continuation
   lines, stripped from each continuation line).
2. Join lines with `"\n"`.
3. Parse the joined pattern with `parse_elements(stop: nil)`. If `ParseError`
   is raised, the entire block becomes a `JunkEntry`, a `Parser` error is
   recorded in `errors`, and parsing continues with the next block.

### Exact `ParseError` message contract (`parse-errors.json`)

All four legs pin these exact error strings:

| Trigger | Exact message |
|---|---|
| Invalid placeable starter | `unsupported placeable at <context>` |
| Term value as selector | `term value may not be a selector` |
| Missing `(` on function ref | `function reference requires call arguments` |
| Call syntax on message | `message is not callable` |
| Call syntax on message attribute | `message attribute is not callable` |
| Bad delimiter in call args | `expected , or ) in call arguments at <context>` |
| Invalid argument expression | `unsupported argument at <context>` |
| Unclosed `"` in string literal | `unterminated string literal` |
| Invalid `\uXXXX` / `\UXXXXXX` hex | `bad unicode escape` |
| Any other `\x` in string literal | `bad escape in string literal` |
| Missing `[key]` variant arm | `selector arm expected at <context>` |
| No `*[default]` variant | `selector without default arm` |
| Missing identifier | `identifier expected at <context>` |
| Missing expected delimiter `c` | `expected "<c>" at <context>` |

Where `<context>` is a 20-character window around `@pos` formatted via inspect
(`@raw[[@pos - 10, 0].max, 20].inspect`).

---

## Intermediate Representation (AST) and Surrogate-Straddle Pairing

Each parsed message is represented identically across all four legs:

```rust
// rhoella-rs canonical IR (mirrored in Ruby tuples, TS discriminated unions, Py tuples)
pub struct Message {
    pub id: String,
    pub pattern: Option<Vec<Element>>,
    pub attributes: HashMap<String, Vec<Element>>,
}

pub enum Element {
    Text(String, Option<Vec<(usize, usize, bool)>>), // text + optional literal-span map for transform
    Units(Vec<u32>),                                  // raw code units (for surrogate pairing)
    Var(String),
    MessageRef(String),
    MessageAttr(String, String),
    TermRef(String, Option<CallArgs>),
    TermAttr(String, String, Option<CallArgs>),
    FuncRef(String, CallArgs),
    Select {
        selector: Box<Element>,
        variants: Vec<(String, Vec<Element>)>,
        default: usize,
    },
}

pub struct CallArgs {
    pub positional: Vec<Element>,
    pub named: Vec<(String, Element)>,
}
```

### UTF-16 Surrogate-Straddle Pairing (`rhoella-rs#38`, core 0.3.14)

Fluent string literals permit `\uXXXX` escapes encoding UTF-16 surrogate halves
(`D800..DBFF` high, `DC00..DFFF` low). Upstream conformance fixtures test a
surrogate pair **straddling two adjacent literals or placeables** (e.g.
`{"\uD83D"}{"\uDE00"}` → `"😀"` `U+1F600`), as well as lone surrogates.

Normative rules:
1. During element merging (`merge_adjacent_text`), adjacent text and string-
   literal segments accumulate UTF-16 code units in `UnitsElement` / `:units`
   elements while recording `(start, length, is_literal)` spans so bundle
   transforms never mutate string-literal characters.
2. `decode_units(units)` scans sequentially:
   - A high surrogate (`0xD800..0xDBFF`) immediately followed by a low surrogate
     (`0xDC00..0xDFFF`) combines into the astral Unicode scalar value:
     `cp = 0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00)`.
   - An unpaired surrogate cannot be represented in Rust `&str` (UTF-8); in
     Ruby, raw CESU-8 lone surrogates stay on the Ruby reference lane
     (`native_format_data?` guards `valid_encoding?`), while ASCII `\uXXXX`
     escapes cross the native FFI boundary safely and pair inside Rust.

---

## `Bundle` API and Construction Errors

```ruby
bundle = Rhoella::Bundle.new(
  locales: ["en-US"],              # default ["en-US"]
  functions: Functions::DEFAULT.dup,
  use_isolating: false,            # normative default: FALSE
  transform: nil                   # optional Proc applied to text spans only
)
bundle.add_resource(ftl_source)    # -> self (collects Parser & Overriding errors)
bundle.register("UP", ->(s, **) { s.upcase }) # -> self
bundle.has_message?("hello")       # -> Boolean
bundle.format("hello", { "name" => "World" }) # -> String | nil
bundle.format("hello", {}, "tooltip")         # -> String | nil (attribute)
bundle.errors                      # -> Array<Bundle::Error(type:, desc:)>
```

### Construction-time error records (`Bundle::Error`)

Mirrors `fluent-rs`'s `FluentError` set (`allowOverrides = false` default):

| `type` | Trigger | Resolution behavior |
|---|---|---|
| `"Parser"` | Junk line or malformed entry in `add_resource` | Entry dropped; remaining entries in resource still added. |
| `"Overriding"` | Duplicate message/term id in `add_resource`, OR duplicate function name in `register` | **First definition wins**; duplicate is ignored and recorded in `@errors`. |

### `has_message?(id)` contract

Matches `fluent-rs`'s `has_message`:
1. Returns `false` for any term (`id.start_with?("-")`).
2. Returns `false` if `id` is absent from `@messages`.
3. Returns `true` if and only if the entry has a non-empty `pattern` OR at
   least one attribute with a non-empty pattern. Junk and degenerate no-value
   entries return `false`.

### Null-value ruling (`Bundle#format`)

- Unknown `id` → raises `ResolutionError("unknown message <id.inspect>")`.
- Unknown `attribute` on known `id` → raises
  `ResolutionError("unknown attribute <attr.inspect> on <id.inspect>")`.
- Known `id` with `attribute == nil` and `message.pattern == nil` (an
  attribute-only message) → **returns `nil` / `None` / `null`** (matching
  `fluent.js` and `fluent-rs`, without raising).

---

## `Formatter` Resolution Semantics

### Placeable budget (`Budget::LIMIT = 1000`)

Every placeable resolution (`format_var`, `format_ref`, `format_attr_ref`,
`format_term`, `format_term_attr`, `format_function`, `format_select`) calls
`@budget.spend`. Exceeding **1,000** placeable resolutions in a single top-level
`format` call raises `ResolutionError("too many placeables")` — defeating
billion-laughs expansion bombs (`bomb.ftl`). The budget object is shared across
nested message, attribute, and term evaluations.

### Fallback forms and cycle detection

Resolution tracks a call stack `stack` of active keys (`id` or `"id.attr"`):

| Placeable | Missing target or cycle | Output |
|---|---|---|
| `{ $var }` | `vars[name]` is `nil` | `{$var}` |
| `{ id }` | unknown `id`, `id` in `stack`, or `pattern == nil` | `{id}` |
| `{ id.attr }` | unknown `id`/`attr`, or `"id.attr"` in `stack` | `{id.attr}` |
| `{ -term(...) }` | unknown `-term`, `-term` in `stack`, or `pattern == nil` | `{-term}` |
| `{ -term.attr(...) }` | unknown `-term`/`attr`, or `"-term.attr"` in `stack` | `{-term.attr}` |
| `{ FN(...) }` | `FN` not in `@functions` | `{FN()}` (with braces) |
| `{ FN(...) }` | Registered `FN` raises `FunctionError` | `FN()` (NO braces — upstream argument-error shape) |
| `{ FN(...) }` | Registered `FN` raises any other error (incl. `CldrError`) | Propagates unrescued |

### Term parameter isolation (normative)

When resolving `{ -term(case: "genitive") }` or `{ -term.attr(style: "short") }`:
- Named arguments are evaluated in the **caller's** variable environment.
- A child `Formatter` is instantiated with **ONLY** the bound named arguments
  as `@vars` — outer external variables are NEVER inherited inside a term or
  term attribute.
- The child `Formatter` shares `@messages`, `@budget`, `@functions`, `@locale`,
  `@use_isolating`, and `@transform`.

### Selector resolution

```ruby
def format_select((_tag, selector, variants, default), stack)
  value = render_arg(selector, stack)
  arm = variants.find { |(key, _)| key == value }
  arm ||= plural_arm(variants, value)
  format_pattern(arm ? arm[1] : default, stack)
end

def plural_arm(variants, value)
  return unless value.match?(/\A-?\d+(?:\.\d+)?\z/)

  category = PluralRules.category(value, @locale)
  variants.find { |(key, _)| key == category }
end
```

1. Evaluate `selector` to string `val` (`render_arg`: variables render through
   `format_var`; inline references resolve recursively; literals render
   verbatim).
2. Scan variant keys in definition order — an exact string match
   (`key == val`) wins immediately.
3. Otherwise, when `val` is a decimal number (`/\A-?\d+(?:\.\d+)?\z/`), compute
   `category = PluralRules.category(val, @locale)` (lazy CLDR read) and match
   the variant whose key equals the category.
4. If still unmatched, select the `*`-marked default variant.
5. Format the selected variant's pattern with the current `stack`.

### Bidi isolation (`use_isolating`)

When `@use_isolating == true` AND `elements.length > 1`:
- Every element whose kind is NOT in `NOT_ISOLATED_ELEMENTS = [:text, :units,
  :message_ref, :term_ref]` is wrapped in `"\u{2068}#{rendered}\u{2069}"`.
- Single-element patterns (`elements.length == 1`) are NEVER isolated.
- Plain text, string literals (`:units`), bare message refs, and bare term refs
  are NEVER isolated (matching `fluent-rs/src/resolver/pattern.rs`).

### Bundle text transform (`transform`)

When `@transform` is provided, `apply_transform(text, spans)` applies the
callable ONLY to literal template text spans — NEVER to string literals inside
placeables (`{"text"}`), number literals, variable values, function return
values, or variant keys. When adjacent text and string literals are merged into
one `:text` element, the `(start, length, is_literal)` span list guarantees
literal slices pass through untransformed.

### External array variables

An array passed as a variable value renders as `value.map(&:to_s).join(", ")`
(matching `fluent.js`), which is the exact convention consumed by the `LIST`
builtin (`LIST($items, conj: "and")`).

---

## Native lane dispatch and cross-leg API

In Ruby, `Rhoella.format(pattern, vars = {}, messages = {}, options = {})`
routes to the Rust magnus extension (`Native.active?`) when:
1. `RHOELLA_ENGINE` is NOT `"ruby"`, AND
2. `options` contains only `:locale` and/or `:use_isolating` (custom
   `:transform` stays on Ruby), AND
3. `pattern` and all `messages` values are valid UTF-8 strings and all `vars`
   values are `String` or `Numeric` (arrays and raw CESU-8 lone surrogates stay
   on Ruby).

| Surface | Ruby (`rhoella`) | Rust (`rhoella`) | TypeScript (`rhoella`) | Python (`rhoella`) |
|---|---|---|---|---|
| Parse strict | `Parser.parse(src)` | `parse(src) -> Result<Vec<Message>, FluentError>` | `parse(src): Message[]` | `parse(src) -> list[Message]` |
| Parse w/ junk | `Parser.parse(src, errors: arr)` | `Bundle::add_resource` | `parseWithJunk(src): ParseResult` | `parse_with_junk(src) -> ParseResult` |
| One-shot format | `Rhoella.format(pat, vars, msgs, opts)` | `format` / `format_with_locale` / `format_with_options` | `format(pat, vars, msgs, opts)` | `format(pat, variables, messages, ...)` |
| Bundle | `Rhoella::Bundle.new(...)` | `rhoella::Bundle::new(...)` | `new Bundle(...)` | `Bundle(...)` |
| Builtins | `Functions::DEFAULT` | `default_functions()` | `DEFAULT_FUNCTIONS` | `Functions.DEFAULT` |

---

## Conformance testsuite (`rhoella-testsuite`)

Single source of truth pinned via `TESTSUITE_REF` in every repo's CI
(verified by `diff -r -x .git testsuite ../rhoella-testsuite`):

1. **`upstream/` parser corpus**: official Project Fluent syntax fixtures with
   `manifest.json` classifying every fixture (`conformant` vs documented
   `lenient` entries). Executed by `ruby tools/run_conformance.rb`.
2. **`upstream/` behavior fixtures (`fluent-rs` YAML suite)**: resolution
   behavior tests covering cycles, term isolation, bombs (`bomb.yaml`),
   isolation marks, overriding, `has_message`, and transforms. Executed by
   `ruby tools/run_behavior.rb` and `cargo test --test behavior`.
3. **`semantics/` resolution & error vectors**: `core.ftl`, `features.ftl`,
   `cldr.ftl`, `cycle.ftl`, `depth.ftl`, `bomb.ftl`, `select-no-default.ftl`,
   and `parse-errors.json`. Generated by `RHOELLA_ENGINE=ruby ruby
   tools/gen_vectors.rb`; CI runs `git diff --exit-code testsuite/semantics/expected`.

## The concrete syntax tree and the incremental parser (rhoella/rhoella#271)

The boundary was reopened at rhoella/rhoella#271: the engine exposes a
lossless, span-carrying CST beside the parser and an incremental parser —
the prerequisites for an FTL formatter and an editor LSP.

### `Rhoella::CST` — the nodes

`Rhoella::CST.parse(source)` returns a `Rhoella::CST::Document` — an
`entries` list of `Rhoella::CST::Entry` structs — contiguous and
covering the whole source (`entries[i+1].span[0] == entries[i].span[1]`;
the last ends at the source length). Spans are `[start, stop)`
**code-point** offsets; `line` and `column` are 1-based (columns in code
points).

An `Entry` has `kind`, `span`, `line` and `text`; `entry.message?` reads
the kind.

| kind | meaning |
|---|---|
| `comment` | a `#` comment line (trivia) |
| `blank` | a whitespace-only line outside a message block (trivia) |
| `message` | a message (or term) block: its id line, continuation lines, attribute lines and interior blank lines. Adds `id`, `id_span` and `attributes` (`Rhoella::CST::Attribute` structs: `name`, `name_span`, `span`) |
| `junk` | any line the parser does not take (an unindented non-id line, or a line outside any block) |

Every node carries `text` — its exact source slice; `Rhoella::CST.print`
concatenates them: the round-trip `parse → print → parse` is identical on
all 39 upstream parser fixtures (frozen in `testsuite/fuzz/cst-oracle.json`).

### `Rhoella::CST.diagnostics(source)` — the first consumer of the spans

The parser's error records with positions — `Rhoella::CST::Diagnostic`
structs (`type`, `message`, `line`, `column`, `span`): a junk line becomes
`junk line "..."` at its line and column 1; each message block is parsed
for its construction errors (`broken value on ...`) with the block's
line and span.

### `Rhoella::CST::Stream` — the incremental parser

`feed(chunk)` takes the next chunk of the resource and returns the nodes
that have become **stable**; `finish` returns the rest. A chunk boundary
never splits a node: the concatenated feeds + finish equal
`CST.parse(source)` of the whole input, whatever the chunking; junk
recovery crosses chunk boundaries. Stability: everything from the last
message node on is held back (a block may still grow; an interior blank
may still appear), and a trailing line without a newline is not a line
yet. The oracle (`testsuite/fuzz/cst-oracle.json`) pins the per-chunk
emit counts for 11 chunked runs.

### The legs

`rhoella::cst` — `parse`, `print`, `diagnostics`, `CstStream` (Rust);
`cstParse` / `cstPrint` / `cstDiagnostics` / `CstStream` (TypeScript);
`cst_parse` / `cst_print` / `cst_diagnostics` / `CstStream` (Python);
`tools/cst_oracle.rb` generates the fixture (`testsuite/fuzz/cst-oracle.json`);
replayed by `spec/cst_spec.rb`, `tests/cst.rs`, `test_cst.ts`, `test_cst.py`.

## Fluent 2.0 watch (rhoella/rhoella#467)

The engine implements the Fluent 1.x syntax (FTL), and the 1.x grammar is
frozen upstream: the specification's compatibility strategy
([`spec/compatibility.md`](https://github.com/projectfluent/fluent/blob/3dbb402ed5af6b64f5c09faeb067acff127a0f34/spec/compatibility.md))
states that no breaking change lands in 1.x, and that a future **Fluent 2.0**
may break backwards compatibility with 1.x in order to remove the deprecations
accrued during the 1.x lifetime ("## The 2.0 — a 2.0 version may be published
in the future, breaking the backward compatibility with 1.x"; no date).

This repository pins three upstream references, and the weekly `upstream watch`
workflow (`.github/workflows/mf2-suite-watch.yml`, report-only) reports any
movement against them:

| repository | pinned commit | meaning of the pin |
|---|---|---|
| `projectfluent/fluent` | `3dbb402e` | the Fluent spec repository at the parser-fixture import commit — its `syntax/` fixtures are vendored under `testsuite/upstream/`, and its `spec/compatibility.md` carries the Fluent 2.0 statement |
| `projectfluent/fluent-rs` | `0f87afbb` | the behavior-suite commit — `testsuite/upstream/behavior/` is the fluent-rs resolution fixture suite |
| `projectfluent/python-fluent` | `724a6cf0` | the last reviewed main; the Python package (`fluent.runtime`) is at 0.4.0 |

The watch prints each repository's main commit and latest release beside its
pin, and whether `spec/compatibility.md` still declares the future 2.0. A
movement is a report, not a failure: re-pinning the fixture import is a
deliberate change (`testsuite/upstream/` re-import, the `manifest.json`
records), and if upstream ever ships Fluent 2.0 syntax the engine's 1.x
subset is re-scoped against the new specification first.

## Not in scope

- Built-in `DATETIME` Fluent function (dates use the dedicated CLDR pattern and
  skeleton APIs in `dates.md`, leaving clock formatting to the host).
- Overriding existing messages via `add_resource_overriding` (first-definition-
  wins is the sole bundle policy).
