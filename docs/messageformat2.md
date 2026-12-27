# MessageFormat 2 — the v1 core subset (`Rhoella::MF2`)

`rhoella/rhoella#269`. Unicode MessageFormat 2 (MF2) sits **beside** the
Fluent engine: separate entry points, its own parse/evaluate path, no
change to the Fluent parser, formatter or function registry. This page is
the scope decision (what v1 covers and what it does not), the grammar, the
function-registry mapping, the fallback law, and the conformance vectors.

## The scope decision

MF2 is a message-format standard with a pattern grammar, `.input` /
`.local` declarations, placeholders and a function registry. Rhoella's v1
implementation covers **the issue's scope** — the pattern grammar with the
declarations, the placeholders and the function registry — as a strict
subset of the MF2 syntax:

| covered in v1 | out of scope in v1 |
|---|---|
| simple messages: pattern of text, escapes, placeholders | `.match` selection and plural arms |
| expressions: `{ $var }`, `{ \|quoted literal\| }`, `{ 42 }`, `{ $var :fn opt=val }`, `ns:name` functions | `:currency` / `:date` / `:time` and the other ICU functions |
| complex messages: `.input {$var}` / `.input {$var :fn}` / `.local $x = {expr}` and the `{{ pattern }}` body | bidi isolation (`bidiIsolation`) |
| the mapped function registry (`:number`, `:string`, `:spellout`, `:ordinal`) | host-callable MF2 functions |
| named syntax errors (`SyntaxError` / `Mf2SyntaxError`) | MF2 error lists (`expErrors`) and fallback part annotations |

The boundary is the same shape as the Fluent engine's: rhoella owns the
resolver, the number config and the vocabulary; number **rendering**
belongs to plurimath (the number-boundary ruling), so the `:number`
function reuses the engine's existing NUMBER semantics (decimal-string
math over the sealed CLDR number symbols) and the locale's grouping —
never ICU.

## Entry points (the four legs)

| leg | entry point | syntax error |
|---|---|---|
| Ruby reference | `Rhoella.mf2_format(source, params = {}, locale: "en-US")` (`Rhoella::MF2.format`) | `Rhoella::MF2::SyntaxError` |
| Rust core | `rhoella::mf2_format(source, &params, locale)` (`rhoella::mf2::parse` for the AST) | `FluentError::Parse` |
| TypeScript | `mf2Format(source, params = {}, locale = "en-US")` | `Mf2SyntaxError` (extends `FluentError`) |
| Python | `rhoella.mf2_format(source, params=None, locale="en-US")` | `rhoella.Mf2SyntaxError` |

Both take the message source, a params map (variable name → string) and
the locale, and return the formatted string. A malformed message raises the
leg's named syntax error. The Fluent surfaces are untouched.

## Grammar (v1)

```
message          := simple-message | complex-message
simple-message   := pattern
complex-message  := (declaration s)* ( "{{" pattern "}}" )
declaration      := ".input" s "{" variable-expression "}"
                  | ".local" s "$" ident s "=" s "{" expression "}"
expression       := "{" s operand s [ ":" name (s option)* ] s "}"
operand          := "$" ident | "|" quoted-literal "|" | number
option           := ident s "=" s option-value
option-value     := operand-like literal | "$" ident
name             := ident [ ":" ident ]
pattern          := text | escape | placeholder        (quoted: until "}}")
escape           := "\\" ("\\" | "{" | "|" | "}")
ident            := [A-Za-z_][A-Za-z0-9_-]*
number           := "-"? digit+ ("." digit+)?
```

Semantics:

- **Whitespace**: the whitespace of a simple message's pattern is content
  (leading/trailing included); whitespace inside expressions, between
  tokens and after a quoted body is insignificant. Whitespace may precede
  the declarations.
- **Declarations**: `.input {$x}` declares an input (a param); the
  annotated form `.input {$x :number}` binds the annotated value.
  `.local $y = {expr}` binds a local from an expression (an earlier local
  or input may be referenced). Locals shadow params; declarations
  evaluate in order.
- **Implicit inputs**: a placeholder may reference a param that has no
  `.input` declaration (`hello {$name}`), like the MF2 draft.
- **Placeholders**: `{ $var }` evaluates to the variable's value;
  `{ |text| }` and `{ 42 }` are literals; `{ $var :fn opt=val }` calls
  the function with the operand value and the options (option values may
  be literals or `$variables`).
- **Escapes**: `\\ \{ \| \}` are the four escapes in pattern text and
  quoted literals; any other `\x` is a syntax error.

## Function registry (mapped)

The default registry shares the engine's functions — the MF2 names are
the lower-case forms of the Fluent builtins:

| MF2 function | engine function | notes |
|---|---|---|
| `:number` | `NUMBER` | locale-aware via the CLDR number symbols (`locale` option supplied); options `minimumFractionDigits`, `maximumFractionDigits`, `minimumIntegerDigits`, `useGrouping` |
| `:string` | identity | the operand's text |
| `:spellout` | `SPELLOUT` | RBNF spellout over the sealed CLDR package |
| `:ordinal` | `ORDINAL` | RBNF ordinal |

The `locale` option is always supplied to a function. A host may pass its
own registry (`functions:` in Ruby/TS, `functions=` — the bundled default
is the table above).

## The fallback law

- an **unresolved variable** renders the placeholder's canonical form
  `{$name}` (annotations dropped);
- an **unknown function** (including an unknown `ns:name`) renders the
  placeholder source unchanged;
- a **function argument error** (e.g. `{|abc| :number}` — NUMBER's
  `FunctionError`) renders the placeholder source unchanged.

These are the reference's fallback shapes; the oracle pins them.

## Conformance

`tools/mf2_oracle.rb` generates `testsuite/fuzz/mf2-oracle.json` from the
Ruby reference: 67 cases across simple patterns, escapes, placeholders,
the function registry (incl. locale-aware `:number` and the RBNF
functions), `.input` / `.local` declarations, the fallbacks and the syntax
error surface. Every leg replays the oracle: `spec/mf2_spec.rb` (gem),
`tests/mf2.rs` (Rust), `test_mf2.ts` (TypeScript), `test_mf2.py`
(Python).

The official `unicode-org/message-format-wg` test suite covers the whole
MF2 language (`.match`, the ICU function registry, error lists); v1 does
not vendor it — the oracle is the contract for the subset above — but it
is run and scored (`tools/mf2_conformance.rb`, pinned suite commit): the
report is [messageformat2-conformance.md](messageformat2-conformance.md).
At suite commit `f7de92a0593b`: 54 of 84 in-scope cases pass (64.3%), 153
of 174 error-behaviour cases pass, and the 378 cases using features
outside the subset (bidi isolation, unquoted literals, the unmapped
functions, `.match`, attributes, markup, u-options) pass 159 anyway.
