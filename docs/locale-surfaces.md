# Display Names, List Patterns, and CLDR Delimiters

`rhoella#39` (display names), `rhoella#24` (list patterns), `rhoella#93` (CLDR
delimiters). This document specifies the remaining three sealed CLDR locale
vocabularies — `display-names/`, `list-patterns.json`, and `delimiters/` —
including their exact artifact schemas, recursive list-composition algorithm,
fallback laws, the architectural distinction between CLDR delimiters and
authored punctuation profiles, cross-leg APIs, and oracle gates.

---

## Part I: Display names (`data/display-names/<locale>.json`)

Baked offline by `tools/bake_display_names.rb` from
`cldr-localenames-full/main/<loc>/{languages,scripts,territories}.json` and
`localeDisplayNames.json` (`keys`, `types`, `codePatterns`) at CLDR 49.0.0:
**97 files (96 locales + `manifest.json`), 2,948,899 bytes**.

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "languages": {
    "ar": "Arabic",
    "az-alt-short": "Azeri",
    "de": "German",
    "en": "English",
    "fr": "French",
    "ja": "Japanese",
    "zh": "Chinese",
    "zh-Hans": "Simplified Chinese",
    "zh-Hant": "Traditional Chinese"
  },
  "scripts": {
    "Arab": "Arabic",
    "Cyrl": "Cyrillic",
    "Hans": "Simplified",
    "Hant": "Traditional",
    "Jpan": "Japanese",
    "Latn": "Latin"
  },
  "territories": {
    "001": "world",
    "419": "Latin America",
    "CN": "China",
    "DE": "Germany",
    "GB": "United Kingdom",
    "HK": "Hong Kong SAR China",
    "JP": "Japan",
    "TW": "Taiwan",
    "US": "United States"
  }
}
```

### `display_name(code, locale: "en-US", kind: :language)`

Kind normalization table (`DISPLAY_KINDS`):

| Accepted `kind` (Symbol or String) | JSON table key | Code standard |
|---|---|---|
| `:language`, `"language"`, `:languages`, `"languages"` | `"languages"` | BCP 47 / ISO 639 (`"ja"`, `"zh-Hans"`, `"ar-001"`) |
| `:script`, `"script"`, `:scripts`, `"scripts"` | `"scripts"` | ISO 15924 (`"Latn"`, `"Hant"`, `"Jpan"`) |
| `:territory`, `"territory"`, `:territories`, `"territories"` | `"territories"` | ISO 3166-1 alpha-2 / UN M.49 (`"JP"`, `"US"`, `"419"`) |
| `:key`, `"key"`, `:keys`, `"keys"` | `"keys"` | BCP 47 extension keys (`"calendar"` → `"Calendar"`) — rhoella#171 |
| `:type`, `"type"`, `:types`, `"types"` | `"types"` | compound `"key@value"` codes (`"calendar@buddhist"` → `"Buddhist Calendar"`) — the types map is nested and CLDR's `_core` alt sub-maps are stripped at bake time |

The setting vocabulary (rhoella#171): `keys` are the BCP 47 extension-key
display names; a `types` value is addressed by its compound `key@value`
code (one `@`; a malformed compound is a quiet nil, like any code miss);
`code_pattern(kind, locale)` reads the locale's `"Language: {0}"` /
`"Script: {0}"` / `"Region: {0}"` templates — unknown pattern kind is
loud, the `{0}` stays the host's to fill.

Resolution algorithm:
1. Map `kind.to_sym` through `DISPLAY_KINDS`. If absent → raise `CldrError`:
   `unknown display-name kind <inspect>`.
2. Resolve `locale` through the subtag ladder against `display_name_locales`.
   If `nil` → return `nil` (lookup miss).
3. Load sealed `display-names/<key>.json` and return `doc.dig(table, code.to_s)`.
   An unknown code (e.g. `"zzz"` or `"ZZ"`) returns `nil` (**lookup miss**,
   matching the locale-miss law — unlike `unit_name` / `currency_name`, display
   names cover open BCP 47 / ISO registries where unlisted codes are normal).

Examples:
- `display_name("ja", locale: "fr", kind: :language)` → `"japonais"`
- `display_name("Hant", locale: "ja", kind: :script)` → `"繁体字"`
- `display_name("JP", locale: "de", kind: :territory)` → `"Japan"`
- `display_name("JP", locale: "no", kind: :territory)` → `nil` (locale miss)
- `display_name("ZZZ", locale: "en-US", kind: :language)` → `nil` (code miss)
- `display_name("en", locale: "en-US", kind: :currency)` → `CldrError` (currencies
  have their own dedicated vocabulary in `units-and-currencies.md`)

---

## Part II: List patterns (`data/list-patterns.json`)

Baked offline by `tools/bake_cldr.rb` from
`cldr-misc-full/main/<loc>/listPatterns.json`: **1 file carrying all 96 locales,
83,186 bytes**. Each locale's `types` map carries the nine baked type keys
(`standard`, `or`, `unit` × the base form, `-short`, `-narrow`, e.g.
`standard-short` → `{ "end": "{0}, & {1}", "2": "{0} & {1}" }` in `en`).

### Artifact schema

```json
{
  "cldr_release": "49.0.0",
  "locales": {
    "en": {
      "cldr_release": "49.0.0",
      "locale": "en",
      "types": {
        "standard": {
          "start": "{0}, {1}",
          "middle": "{0}, {1}",
          "end": "{0}, and {1}",
          "2": "{0} and {1}"
        },
        "or": {
          "start": "{0}, {1}",
          "middle": "{0}, {1}",
          "end": "{0}, or {1}",
          "2": "{0} or {1}"
        },
        "unit": {
          "start": "{0}, {1}",
          "middle": "{0}, {1}",
          "end": "{0}, {1}",
          "2": "{0}, {1}"
        }
      }
    },
    "ja": {
      "cldr_release": "49.0.0",
      "locale": "ja",
      "types": {
        "standard": {
          "start": "{0}、{1}",
          "middle": "{0}、{1}",
          "end": "{0}、{1}",
          "2": "{0}、{1}"
        },
        "or": {
          "start": "{0}、{1}",
          "middle": "{0}、{1}",
          "end": "{0}、または{1}",
          "2": "{0}または{1}"
        },
        "unit": {
          "start": "{0} {1}",
          "middle": "{0} {1}",
          "end": "{0} {1}",
          "2": "{0} {1}"
        }
      }
    },
    "zh": {
      "cldr_release": "49.0.0",
      "locale": "zh",
      "types": {
        "standard": {
          "start": "{0}、{1}",
          "middle": "{0}、{1}",
          "end": "{0}和{1}",
          "2": "{0}和{1}"
        },
        "or": {
          "start": "{0}、{1}",
          "middle": "{0}、{1}",
          "end": "{0}或{1}",
          "2": "{0}或{1}"
        },
        "unit": {
          "start": "{0}{1}",
          "middle": "{0}{1}",
          "end": "{0}{1}",
          "2": "{0}{1}"
        }
      }
    }
  }
}
```

### `list(items, locale: "en-US", conj: "and", style: "standard")`

Closed option maps:
- `style`: one of `"standard"`, `"short"`, `"narrow"` (rhoella#167); any other
  value raises `CldrError`: `unknown list style <inspect> (standard, short, narrow)`.
  `"short"` / `"narrow"` address the conjunction's width-variant type
  (`standard-short`, `or-narrow`, `unit-short`, …); a locale lacking the
  variant falls back to the conjunction's base type, then to the bare `", "`
  join.
- `conj`: mapped through `LIST_TYPES = { "and" => "standard", "or" => "or", "unit" => "unit" }`;
  any other value raises `CldrError`: `unknown list conjunction <inspect>`.

### Recursive pair composition algorithm (LDML TR35 §5.6)

Given already-localized string items `[x_0, x_1, ..., x_{n-1}]` and pattern map
`P` (`"start"`, `"middle"`, `"end"`, `"2"`):

1. If `locale` misses the subtag ladder (or `P` is absent): **return
   `items.join(", ")`** (the list family's fallback law — mirrors plurals'
   `"other"` fallback so formatting degrades gracefully without crashing).
2. `n == 0` → `""` (empty string).
3. `n == 1` → `x_0` (returned unchanged).
4. `n == 2` → substitute `x_0` for `{0}` and `x_1` for `{1}` in
   `P["2"] || P["start"]`.
5. `n >= 3` → left-associative recursive fold (`compose_list` / `build_list_level`):

```ruby
def compose_list(items, patterns)
  case items.length
  when 0 then ""
  when 1 then items.first
  else build_list_level(items, patterns, items.length == 2 ? "2" : "end")
  end
end

def build_list_level(items, patterns, level)
  if items.length == 2
    format_pair(items[0], items[1], patterns[level] || patterns["start"])
  else
    head = build_list_level(items[0, items.length - 1], patterns,
                            items.length == 3 ? "start" : "middle")
    format_pair(head, items.last, patterns[level] || patterns["middle"])
  end
end
```

Worked trace for `items = ["A", "B", "C", "D"]` in `en` (`conj: "and"`):
- Top call (`n = 4`, `level = "end"`): recurses on `["A", "B", "C"]` with
  `level = "middle"`.
- Middle call (`n = 3`, `level = "middle"`): recurses on `["A", "B"]` with
  `level = "start"`.
- Base call (`n = 2`, `level = "start"`): `"{0}, {1}"` → `"A, B"`.
- Unwind `n = 3` (`"middle"`): `format_pair("A, B", "C", "{0}, {1}")` →
  `"A, B, C"`.
- Unwind `n = 4` (`"end"`): `format_pair("A, B, C", "D", "{0}, and {1}")` →
  `"A, B, C, and D"`.

**Placeholder substitution safety**: `format_pair` substitutes `{0}` then `{1}`
sequentially; items are host-supplied localized strings and `list` performs no
re-parsing of Fluent syntax. Note also the `LIST` Fluent builtin (`number-format.md`)
accepts either an array variable or a `", "`-joined string and forwards to
`Cldr.list`.

### Raw catalog accessor: `list_patterns`

`Rhoella::Cldr.list_patterns` (Ruby) and `cldr_data::list_patterns()` (Rust)
expose the deep-frozen `list-patterns.json["locales"]` map directly for hosts
inspecting raw pattern templates.

### Cross-leg code samples

```ruby
# Ruby
Rhoella::Cldr.list(["Masao", "Beate", "Sandra"], locale: "ja", conj: "and")
# "Masao、Beate、Sandra"            (the standard type's "end"/"middle" pairs are identical 、)
Rhoella::Cldr.list(%w[A B C], locale: "en-US", conj: "and", style: "short")
# "A, B, & C"                       (the width variant: standard-short)
Rhoella::Cldr.list(%w[A B C], locale: "en-US", conj: "and", style: "narrow")
# "A, B, C"                         (standard-narrow)
Rhoella::Cldr.list(["Tokyo", "Kyoto", "Osaka"], locale: "ja", conj: "or")
# "Tokyo、Kyoto、またはOsaka"        (the or type's "end" pair carries または)
Rhoella::Cldr.list(["2L", "12 pt", "A4"], locale: "zh", conj: "unit")
# "2L12 ptA4"                       (the zh unit type's pairs join with NO character)
Rhoella::Cldr.list(["x", "y"], locale: "no", conj: "and")
# "x, y"                            (locale miss → the bare ", " join)
```

```rust
// Rust (rhoella-rs)
let joined = rhoella::cldr_data::list(
    &["apples", "oranges", "pears"], "en-US", "and", "standard",
)?;                                     // "apples, oranges, and pears"
let joined = rhoella::cldr_data::list(
    &["apples", "oranges"], "en-US", "or", "standard",
)?;                                     // "apples or oranges"
assert!(rhoella::cldr_data::list(&[], "en-US", "and", "standard")?.is_empty());
```

```typescript
// TypeScript (rhoella-ts, pure reader)
import { list } from "rhoella";
list(["a", "b", "c"], "en-US", "and");          // "a, b, and c"
list(["a", "b", "c"], "en-US", "unit");         // "a, b, c"
list(["あ", "い"], "ja", "or");                  // "あまたはい"
list(["a", "b"], "xx-YY", "and");               // "a, b" (miss fallback)
```

```python
# Python (rhoella-py)
import rhoella
rhoella.list(["一", "二", "三"], locale="zh-Hans", conj="and")   # "一、二和三"
rhoella.list(["一", "二"], locale="zh-Hant", conj="or")          # "一或二"
rhoella.list(["a"], locale="en-US")                              # "a"
```

---

## Part III: CLDR delimiters (`data/delimiters/<locale>.json`)

Baked offline by `tools/bake_delimiters.rb` from
`cldr-misc-full/main/<loc>/delimiters.json` at CLDR 49.0.0 (`rhoella#93`):
**97 files (96 locales + `manifest.json`), 28,320 bytes**.

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "delimiters": {
    "quotation_start": "“",
    "quotation_end": "”",
    "alternate_quotation_start": "‘",
    "alternate_quotation_end": "’"
  }
}
```

Representative baked values across scripts:

| Locale | `quotation_start` | `quotation_end` | `alternate_quotation_start` | `alternate_quotation_end` |
|---|---|---|---|---|
| `en` / `en-US` | `“` (U+201C) | `”` (U+201D) | `‘` (U+2018) | `’` (U+2019) |
| `de` | `„` (U+201E) | `“` (U+201C) | `‚` (U+201A) | `‘` (U+2018) |
| `fr` | `«` (U+00AB) | `»` (U+00BB) | `«` (U+00AB) | `»` (U+00BB) |
| `ja` | `「` (U+300C) | `」` (U+300D) | `『` (U+300E) | `』` (U+300F) |
| `zh` | `“` (U+201C) | `”` (U+201D) | `‘` (U+2018) | `’` (U+2019) |
| `zh-Hant` | `「` (U+300C) | `」` (U+300D) | `『` (U+300E) | `』` (U+300F) |

### Boundary: CLDR delimiters vs authored punctuation profiles

This distinction is architectural (`rhoella#90` / `rhoella#93`):

| Dimension | `delimiters(locale)` (CLDR) | `punctuation(locale, variant:)` (Authored profiles) |
|---|---|---|
| Scope | 4 quotation strings only (`quotation_start/end`, `alternate_quotation_start/end`) | Full 20-construct normative grammar (sentence, pause roles, nesting ladders, terminator placement, boundary spacing, forbidden/unused marks) |
| Coverage | All 96 CLDR baked locales | 11 authored written-language-code profiles (13 variants) |
| Tradition variants | One per CLDR locale (no `jis` vs `koumbun` split — CLDR `ja` gives `「」`, which JIS Z 8301 H.4.3 explicitly forbids) | Explicit selectable variants (`jis` vs `koumbun`; `chinese_traditional` vs `english_influenced`) with clause-level provenance |
| Fallback law | Subtag ladder → `None` / `null` on unknown locale | Loud `Error` on unknown locale or variant — never silent fallback |
| Data home | Optional `rhoella-cldr` package (`data/delimiters/`) | Shipped in the engine / testsuite snapshot (`profiles/punctuation/`) |

Use `delimiters(locale)` when a consumer needs quick CLDR quotation pairs for
any of the 96 locales outside the authored punctuation set; use
`punctuation(locale, variant:)` for normative publication where tradition,
terminator placement, and pause roles matter.

### Port surface for `delimiters(locale)`

`delimiters(locale)` resolves `locale` through the subtag ladder against
`delimiters/<key>.json` and returns the 4-key object or `None` / `null` on
locale miss.

- **Rust**: `rhoella::delimiters(locale: &str)` / `cldr_data::delimiters(locale: &str) -> Result<Option<Value>, FluentError>`
- **TypeScript**: `delimiters(locale: string): Record<string, unknown> | null` (routed via `NATIVE_CLDR_METHODS.delimiters -> "cldrDelimiters"`)
- **Python**: `delimiters(locale: str) -> dict | None` (routes through PyO3 `_NATIVE.delimiters` with pure-Python fallback)
- **Ruby**: `Rhoella.delimiters(locale)` / `Rhoella::Cldr.delimiters(locale)`
  (the magnus binding routes through the Rust core); quotation marks in the
  Metanorma publication stack additionally read
  `Rhoella.punctuation(locale, variant:)` for the tradition-exact surface
  (`rhoella#90`).

Worked cross-leg probes:

```rust
let d = rhoella::cldr_data::delimiters("de")?;
assert_eq!(d.unwrap()["quotation_start"], "\u{201E}");       // „
assert!(rhoella::cldr_data::delimiters("no")?.is_none());    // subtag-ladder miss
```

```typescript
import { delimiters } from "rhoella";
delimiters("fr");        // { quotation_start: "«", quotation_end: "»",
                         //   alternate_quotation_start: "«", alternate_quotation_end: "»" }
delimiters("en-AU");     // resolves through "en" — the en values above
delimiters("no");        // null
```

```python
import rhoella
rhoella.delimiters("ja")       # {"quotation_start": "「", "quotation_end": "」",
                               #  "alternate_quotation_start": "『", "alternate_quotation_end": "』"}
rhoella.delimiters("zh-Hant")  # corner brackets, matching the Hant tradition
rhoella.delimiters("no")       # None
```

## Bake-time extraction and seal contracts

All three families follow the deterministic offline bake architecture (see
`locale-data-package.md`):

1. **Display names (`tools/bake_display_names.rb`)**:
   - Reads the active locale list from `data/manifest.json["locales"]` (96
     locales) and deletes stale `data/display-names/*.json` files first.
   - Resolves each locale through CLDR's subtag ladder against
     `cldr-localenames-full/main/<loc>/` (recording `"inherited_from"` when a
     subtag was stripped, e.g. `en-US` → `en`).
   - Extracts `main.<loc>.localeDisplayNames.{languages,scripts,territories}`
     verbatim, including CLDR `-alt-short` / `-alt-menu` keys (callers look up
     exact code strings).
   - Writes canonical JSON + trailing newline and records `{sha256, bytes}` in
     both `data/display-names/manifest.json` and the root `data/manifest.json`.
2. **List patterns (`tools/bake_cldr.rb`)**:
   - Extracts `main.<loc>.listPatterns` for `listPattern-type-standard`,
     `listPattern-type-or`, and `listPattern-type-unit` and their `-short` /
     `-narrow` width variants (nine types where CLDR defines them), mapping
     each type to its 4-key object `{"start", "middle", "end", "2"}` inside
     one consolidated `data/list-patterns.json` file (83,186 bytes).
3. **Delimiters (`tools/bake_delimiters.rb`)**:
   - Resolves each of the 96 locales through `cldr-misc-full/main/<loc>/delimiters.json`.
   - Normalizes CLDR's camelCase keys (`quotationStart`, `quotationEnd`,
     `alternateQuotationStart`, `alternateQuotationEnd`) to the package's
     `snake_case` wire schema (`quotation_start`, `quotation_end`,
     `alternate_quotation_start`, `alternate_quotation_end`).
   - Records `{sha256, bytes}` in `data/delimiters/manifest.json` and the root
     `data/manifest.json`.

## Exact error contract

| Surface | Condition | Behavior | Exact message |
|---|---|---|---|
| `display_name` | Invalid `kind` | `CldrError` | `unknown display-name kind <inspect>` |
| `display_name` | Locale miss | `nil` / `None` / `null` | — |
| `display_name` | Unknown code in resolved locale | `nil` / `None` / `null` | — |
| `list` | `style` ∉ `{"standard", "short", "narrow"}` | `CldrError` | `unknown list style <inspect> (standard, short, narrow)` |
| `list` | `conj` ∉ `{"and", "or", "unit"}` | `CldrError` | `unknown list conjunction <inspect>` |
| `list` | Locale miss | `items.join(", ")` | — |
| `delimiters` | Locale miss | `None` / `null` | — |
| Any surface | Missing/tampered package | `CldrError` | See `locale-data-package.md` |

## Cross-leg API surface

| Surface | Ruby (`Rhoella` / `Rhoella::Cldr`) | Rust (`rhoella` / `cldr_data`) | TypeScript (`rhoella`) | Python (`rhoella`) |
|---|---|---|---|---|
| Display name | `display_name(code, locale: "en-US", kind: :language)` | `display_name(code, locale, kind) -> Result<Option<String>>` | `displayName(code, locale?, kind?)` | `display_name(code, locale="en-US", kind="language")` |
| List join | `list(items, locale: "en-US", conj: "and", style: "standard")` | `list(items: &[&str], locale, conj, style) -> Result<String>` | `list(items, locale?, conj?, style?)` | `list(items, locale="en-US", conj="and", style="standard")` |
| Raw list table | `Rhoella::Cldr.list_patterns` | `cldr_data::list_patterns()` | `cldr.listPatterns()` | `cldr.list_patterns()` |
| Delimiters | `delimiters(locale)` / `Rhoella::Cldr.delimiters(locale)` | `delimiters(locale) -> Result<Option<Value>>` | `delimiters(locale)` | `delimiters(locale)` |

## Verification and oracle gates

1. **Display-names oracle**: **688 oracle cases** (`rhoella-rs/tests/display_names.rs`,
   `rhoella-ts/test_display_names.ts`, `rhoella-py/test_display_names.py`)
   spanning `language`, `script`, and `territory` kinds, singular/plural kind
   aliases, subtag ladder fallbacks, missing codes (`null`), and unknown kind
   loud errors.
2. **List parity**: `cldr-oracle.json` (`list` section) verifies 0-, 1-, 2-, 3-,
   and 4-item compositions across `and`, `or`, and `unit` conjunctions for
   English, Japanese, Chinese, French, German, Arabic, Russian, and missing
   locales (`", "` fallback). The width variants are pinned by the 855-case
   `list-styles` oracle (`rhoella-rs/tests/list_styles.rs`,
   `rhoella-ts/test_list_styles.ts`, `rhoella-py/test_list_styles.py`).
3. **Delimiters parity**: `rhoella-rs/tests/cldr.rs`, `rhoella-ts/test_cldr.ts`,
   and `rhoella-py/test_cldr.py` assert exact UTF-8 bytes for `en`, `de`, `fr`,
   `ja`, `zh`, `zh-Hant`, subtag fallback (`en-AU` → `en`), and miss (`no` →
   `None`/`null`).

## Not in scope

- CLDR currency or measurement-unit display names via `display_name` (served by
  `currency_name` and `unit_name` in `units-and-currencies.md`).
- Nested quotation depth ladders or terminator placement (served by
  `punctuation-profile.md`).
