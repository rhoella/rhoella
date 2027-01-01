# rhoella

[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/rhoella/rhoella/badge)](https://scorecard.dev/viewer/?uri=github.com/rhoella/rhoella)

Rhoella — a minimal Fluent (FTL) engine for Metanorma.

From the Greek ῥοία (*rhoia*, flow, stream): the ideal of fluency in its
oldest root — a stream of well-formed labels. Single implementation
semantic, four runtimes:

- `reference/ruby` — the Ruby reference; the arbiter that generates the
  conformance vectors, and the published `rhoella` gem — a runtime over
  the Rust core when the magnus extension is installed
- [rhoella/rhoella-rs](https://github.com/rhoella/rhoella-rs) — the Rust
  core: the engine every runtime binds
- sibling libraries, each vendoring this testsuite at a pinned ref and
  running their own parity + conformance CI:
  [rhoella/rhoella-py](https://github.com/rhoella/rhoella-py) (Python),
  [rhoella/rhoella-ts](https://github.com/rhoella/rhoella-ts)
  (TypeScript, wasm-deployable pure core)

## Engine

The Rust core is the engine (the owner ruling 2026-12-05); the Ruby gem is
a runtime over it. The optional magnus extension in `ext/rhoella_native`
binds the core's CLDR, collation and raw Fluent surfaces. The public API is
unchanged and falls back to the reference when the extension is absent;
`RHOELLA_ENGINE=ruby` forces the reference (the vector generator does).
Build it with `(cd ext/rhoella_native && cargo build --release)`; CI builds
it and runs the full suite, the arbiter diff and the upstream fixtures on
the Rust engine. CI also builds the source gem on main and installs it
once to prove the compile-on-install path. `release.yml` builds the
platform gems for a release tag with the oxidize-rb cross-gem matrix and
pushes them with RubyGems trusted publishing, alongside the source gem.

The platform-gem leg is the one owner-side setup: RubyGems binds a trusted
publisher to a repository and workflow, so the `rhoella` gem needs a
GitHub Actions trusted publisher for `rhoella/rhoella` with the workflow
filename `release.yml` (no environment). The source gem publishes through
the `metanorma/ci` reusable rubygems workflow, which has its own publisher
entry; the native leg is a job in this repository's `release.yml`, so it
presents a different workflow claim. Once that entry exists, the next `v*`
tag builds and pushes the platform gems.

Platform gems carry the magnus extension precompiled for Ruby 3.2 through
4.1 — one native library per minor under `lib/rhoella/<major.minor>/`.
The 4.1 binary is cross-built against the released Ruby 4.1.0 headers:
the release workflow builds its cross image from `docker/` — the official
rake-compiler-dock 1.13.0 image (Ruby 4.1.0 final) plus the rb-sys Rust
layer — and runs `rb-sys-dock` in it; the 4.0 binary loads on 4.0.x
(rhoella/rhoella#379).

## Supported syntax (the Fluent subset Metanorma needs)

- messages `id = pattern`; ids `[A-Za-z][A-Za-z0-9_-]*`; terms carry a
  leading `-`; message attributes `id.attr = pattern` (indented
  `.attr = value` lines)
- multiline patterns: indented continuation lines, common indent
  stripped, lines joined with "\n"
- placeables: `{ $var }`, message references `{ id }`, member
  references `{ id.attr }`, term references `{ -term }` with named
  parameters `{ -term(key: $v) }`, term member references
  `{ -term.attr }`, function references `{ FN($v) }` (uppercase callee,
  arguments may nest calls and member references), selectors
  `{ expr -> [key] pattern ... *[other] pattern }` with a mandatory
  default arm
- string literals `{"text"}` with `\"`, `\\`, `\uXXXX` and `\UXXXXXX`
  escapes, decoded as UTF-16 code units (surrogate pairs may straddle
  adjacent literals); text has no escape sequences — backslash is
  literal, per the Fluent grammar

## The function registry

Functions resolve through a per-bundle registry — the resolver has no
hard-coded builtins. A bundle starts with the default registry, which
carries:

- **NUMBER** — fluent NUMBER semantics for the default locale:
  three-digit grouping, half-up rounding to `maximumFractionDigits`
  (default 3), zero-padding to `minimumFractionDigits` and
  `minimumIntegerDigits`, `useGrouping: "false"` to disable separators;
  decimal-string math, no Float artifacts
- **SPELLOUT** — RBNF-backed number spelling over the sealed CLDR
  package: `{ SPELLOUT($n, locale: "ja", ruleset: "spellout-cardinal") }`;
  the ruleset defaults to the locale's citation cardinal (the artifact's
  role — masculine/sinokorean where CLDR genders the forms)
- **ORDINAL** — the spellout-ordinal surface (`1st` → "first", ja
  "第…"), defaulting to the locale's citation ordinal role
- **LIST** — the fluent list-conjunction builtin over the baked CLDR
  listPatterns: `{ LIST($items, conj: "and"/"or"/"unit") }` joins
  already-localized items with the locale's start/middle/end/"2"
  pairs; array variables render ", "-joined (fluent semantics), and a
  locale the package lacks falls back to the bare ", " join

Hosts add their own with `bundle.register(name, callable)`; the callable
receives the rendered positional arguments and named options (strings)
and returns the rendered string, raising `Rhoella::FunctionError` for
invalid arguments (rendered as the `FN()` argument-error fallback). An
unregistered name renders the `{FN()}` unknown-function fallback, per
upstream.

## The sealed CLDR package (the optional rhoella-cldr data gem)

The locale data is a sealed package baked offline from
unicode-org/cldr-json at a pinned release (CLDR 49 as shipped — the pin
is the `CLDR_RELEASE` constant in `tools/bake_cldr.rb`, env-overridable
for the owner's final call): plural rule strings, calendar symbol tables
for the seventeen CLDR calendars (gregorian plus the sixteen non-gregorian
calendars), RBNF spellout/ordinal rule sets and list patterns for en, ja,
zh, zh-Hant, fr, de, es, ru, ar, ko, it, pt. The bake writes
`manifest.json` with a sha256 per artifact — the seal — and every
engine read is lazy and checksum-verified against it; a corrupted
package raises `Rhoella::CldrError` instead of serving wrong locale
data. Renders NEVER generate data: the artifacts are committed, CI
verifies the seal (`ruby tools/verify_cldr.rb`), and re-baking is a
deliberate, release-pinned act. The twitter_cldr equivalence sweep
(`ruby tools/verify_cldr.rb --twitter`, local — twitter_cldr is not a
dependency) pins the retirement evidence: en/ja/zh spellout, ordinals,
calendars and plurals byte-identical against twitter_cldr 6.14 — see
`docs/twitter-cldr-migration.md` for the migration guide.

**The engine ships CODE only** (the owner's architecture decision,
rhoella#24): the data is the OPTIONAL
[rhoella/rhoella-cldr](https://github.com/rhoella/rhoella-cldr)
package. The loader resolves it in a fixed order:

1. the explicit path (`Rhoella::Cldr.data_path = dir`),
2. the installed `rhoella-cldr` gem (lazy `require
   "rhoella/cldr/data"` — silently skipped when absent, then
   `Rhoella::Cldr::Data::PATH`),
3. `ENV["RHOELLA_CLDR_DATA"]`,
4. otherwise the locale functions raise `Rhoella::CldrError` naming the
   remedy: install the rhoella-cldr gem (or set `RHOELLA_CLDR_DATA`, or
   pass `Rhoella::Cldr.data_path = ...`).

Install both when the locale surfaces are needed:

```
gem "rhoella"
gem "rhoella-cldr"
```

Pattern resolution without the locale surfaces — messages, variables,
NUMBER, exact-string selects — never reads the package. The monorepo's
committed `vendor/cldr/` remains the dev/test fixture (the sealed
bytes); CI diffs it against the published rhoella-cldr tag so the
fixture and the package can never drift.

The engine API (Kaleidl-style module functions): `Rhoella.spellout(n,
locale:, ruleset:)`, `Rhoella.ordinal(n, locale:, ruleset:)`,
`Rhoella.calendar_symbols(locale, calendar: :gregorian)`,
`Rhoella.time_zone_name(zone, locale, width:, kind:)` (with
`time_zone_exemplar_city`, `metazone_name`, `time_zone_formats` and
`time_zone_metazone`), `Rhoella.plural_category(n,
locale:, type:)`, `Rhoella.plural_range(start, stop, locale)`,
`Rhoella.week_data(locale)`, `Rhoella.currency_fraction(code)`,
`Rhoella.calendar_preference(locale)`, `Rhoella.time_data(locale)`,
`Rhoella.day_period_rules(locale)`, `Rhoella.day_period(time, locale, type:)`,
`Rhoella.unit_preferences(locale)`,
`Rhoella.unit_preference(category, locale, usage:)`,
`Rhoella.parent_locale(locale)`, `Rhoella.collation_parent(locale)`,
`Rhoella.maximize_locale(locale)`,
`Rhoella.minimize_locale(locale, favor:)`,
`Rhoella.measurement_data(locale)`, `Rhoella.canonical_locale(locale)`,
`Rhoella.numbering_system(code)`, `Rhoella.numbering_systems`,
`Rhoella.default_numbering_system(locale)`,
`Rhoella.other_numbering_systems(locale)`,
`Rhoella.territory_containment(code)`, `Rhoella.territory_contains(code)`,
`Rhoella.territory_containers(code)`,
`Rhoella.windows_zone(windows_id, territory = "001")`,
`Rhoella.windows_zones`, `Rhoella.windows_zone_name(iana_id)`,
`Rhoella.subdivision_contains(code)`,
`Rhoella.subdivision_container(code)`,
`Rhoella.subdivision_containment`,
`Rhoella.subdivision_names(locale)`, `Rhoella.subdivision_name(code, locale)`,
`Rhoella.character_fallback(code)`, `Rhoella.character_fallbacks`,
`Rhoella.language_match_distance(desired, supported)`,
`Rhoella.language_matching`,
`Rhoella.grammatical_features(locale)`,
`Rhoella.grammatical_derivations(locale)`,
`Rhoella.person_list_gender(locale)`,
`Rhoella.grammatical_data`,
`Rhoella.emoji_annotation(emoji, locale)`,
`Rhoella.emoji_annotations(locale)`,
`Rhoella.bcp47_keyword(key)`, `Rhoella.bcp47_keywords`,
`Rhoella.subdivision_alias(code)`, `Rhoella.zone_alias(zone_id)`,
`Rhoella.person_names(locale)`, `Rhoella.person_name_order(locale)`,
`Rhoella.person_name_pattern(locale, order:, length:, usage:, formality:)`,
`Rhoella.locale_keywords(locale)`, `Rhoella.segmentations(locale)`,
`Rhoella.sentence_suppressions(locale)`, `Rhoella.unit_gender(unit, locale)`,
`Rhoella.unit_grammatical_pattern(unit, count:, locale:, form:, grammatical_case:)`,
`Rhoella.emoji_derived_annotation(emoji, locale)`,
`Rhoella.emoji_derived_annotations(locale)`,
`Rhoella.locale_layout(locale)`, `Rhoella.context_transforms(locale)`,
`Rhoella.context_transform(locale, usage, context)`,
`Rhoella.character_labels(locale)`, `Rhoella.character_label(locale, key)`,
`Rhoella.character_label_pattern(locale, key)`,
`Rhoella.typographic_names(locale)`, `Rhoella.typographic_name(locale, code)`,
`Rhoella.exemplar_characters(locale)`,
`Rhoella.compact_decimal_formats(locale)`,
`Rhoella.compact_decimal_pattern(locale, magnitude, count:, style:)`,
`Rhoella.currency_spacing(locale)`, `Rhoella.number_symbols_for(locale, numbering_system)`,
`Rhoella.number_patterns(locale)`, `Rhoella.locale_display_pattern(locale)`,
`Rhoella.rg_scope`
and `Rhoella.list(items, locale:, conj:, style:)`.

Unicode text segmentation (`docs/segmentation.md`, rhoella/rhoella#442):
`Rhoella.grapheme_boundaries(text, locale: nil)`,
`Rhoella.word_boundaries(text, locale: nil)`,
`Rhoella.sentence_boundaries(text, locale: nil)`,
`Rhoella.line_break_opportunities(text, locale: nil)` and
`Rhoella.segment(text, kind, locale: nil)` — UAX #29 and UAX #14 boundaries as
Unicode code point offsets over the sealed CLDR 49.1 rule chains
(`segmentation-rules.json`) and UCD 18.0.0 property tables
(`unicode-properties.json`); the gates are `tools/segmentation_gate.rb` (ICU
`Intl.Segmenter`) and `tools/line_break_gate.rb` (UCD 18.0.0 break tests).

CLDR transforms (`docs/transforms.md`, rhoella/rhoella#445):
`Rhoella.transforms`, `Rhoella.transform_lookup(id)` and
`Rhoella.transliterate(text, id)` — the rule-driven transliteration engine
over the sealed CLDR 49 transform rules (`transforms.json`) and the
unicode-properties tables: the common-script transliterations
(Cyrillic/Greek/Georgian/Hiragana/Katakana/Han/Hangul/Indic/Arabic/Hebrew
and the BGN language variants, the FONIPA registers the package carries,
the string-element transforms), the predefined Unicode operations (including
`Title` / `Any-Title`) and the ICU width builtins; 285 of the 380 baked
transforms are supported (the rest chain to transforms the package lacks);
the gates are `tools/transforms_gate.rb` (ICU `uconv`, 108 cases, 3
documented rulings) and the CLDR `common/testData/transforms` fixtures.

CLDR unit conversion (`docs/unit-conversion.md`, rhoella/rhoella#445):
`Rhoella.convert_unit(value, from:, to:)`,
`Rhoella.convert_unit_to_parts(value, from:, to:)`,
`Rhoella.convert_unit_to_preferred(value, from:, locale:, usage:)` and
`Rhoella.unit_quantity(unit)` — exact rational conversion over the sealed
`unit-conversion.json` tables (prefixes, compounds, temperature offsets,
the Beaufort scale) and the locale unit preferences with `geq` thresholds
and mixed-unit chains (`foot-and-inch`, `stone-and-pound`, ...); the gate
is `tools/unit_conversion_gate.rb`.

Locale-aware case mapping (`docs/case-mapping.md`, rhoella/rhoella#496):
`Rhoella.case_map(text, type, locale: nil)` with `type` `upper`,
`lower`, `title` or `fold` — Unicode 18.0.0 full case mapping over the
sealed `casing.json` (simple mappings, the 120 SpecialCasing entries,
full case folding + the Turkic entries) and the `unicode-properties.json`
`Cased` / `Case_Ignorable` / `Soft_Dotted` / combining-class tables:
multi-character expansions (`ß` → `SS`, `İ` → `i` + U+0307), the
conditional rules (`Final_Sigma`, `After_Soft_Dotted`, `More_Above`,
`Before_Dot`, `After_I`, `Not_Before_Dot`), the `tr`/`az`/`lt` entries,
titlecasing the first cased code point of every UAX #29 word boundary
segment, and full case folding (Turkic `T` entries for `tr`/`az`); the
oracle is `tools/case_oracle.rb` (8,737 cases) and the Node `Intl`
differential gate `tools/case_gate.rb` (31,680 comparisons, one
documented ruling for ICU's Greek `el` uppercase tailoring).

Localization workflow QA (`docs/catalog-qa.md`, rhoella/rhoella#497):
`Rhoella.qa_catalog(source_text, target_text, source_locale:,
target_locale:)` (the deterministic finding list — `parse-error`,
`missing-message`, `extra-message`, `missing-attribute`,
`extra-attribute`, `missing-variable`, `extra-variable`,
`missing-term`, `extra-term`, `missing-plural-arm` against the target
locale's CLDR plural categories, `identical-to-source`),
`Rhoella.diff_catalog(old_text, new_text)` (`added`, `removed`,
`changed-value`, `changed-attribute`, `added-attribute`,
`removed-attribute`, `variable-added`/`removed`, `term-added`/`removed`,
`arm-added`/`removed`) and `Rhoella.pseudo_localize(text)` (the fixed
ASCII accent map); the oracle is `tools/workflow_oracle.rb`.

CLDR supplementary register (`docs/supplementary-register.md`,
rhoella/rhoella#498): `Rhoella.script_metadata(script)`,
`Rhoella.territory_info(territory)`, `Rhoella.primary_zone(territory)`,
`Rhoella.calendar_data(calendar)`, `Rhoella.code_mappings(code)`,
`Rhoella.language_group(group)` and `Rhoella.language_groups(language)` —
plain code lookups returning frozen `Rhoella::Record`s (or `nil` for an
unknown code, no ladder and no fallback) over the sealed
`script-metadata.json`, `territory-info.json`, `primary-zones.json`,
`calendar-data.json`, `code-mappings.json` and `language-groups.json`
artifacts; the oracle is `tools/register_oracle.rb`.

Every structured locale-data value is a `Rhoella::Record` — a Hash-like
record readable as attributes instead of hash key access
(`Rhoella.week_data("en").first_day`,
`Rhoella.number_format("hi").symbols.decimal`, nested records and arrays
of records too). Hash access (`record["first_day"]`), `dig`, `keys`,
`to_h` and `to_json` keep working; a sealed record stays frozen. A key
that collides with a Hash method name stays reachable through `[]`.
Rule syntax the RBNF evaluator does not implement raises
`Rhoella::Rbnf::UnsupportedRuleError` — the evaluator renders the
baked rule shapes (base values, `<<`/`>>`, ruleset references, decimal
formats, `[optional]` and the TR35 `[left|right]` alternative,
`$(cardinal,…)$` agreement; integers) and fails loudly on anything
else, never silently wrong.

## Selectors, plurals and isolation

- selector matching is exact string equality first; a numeric selector
  value with no exact match falls back to the **CLDR plural category**
  for the bundle locale (`[one]`/`[other]`-style keys). The plural
  rules are the compact CLDR rule strings, package-fed from the sealed
  data (no ICU dependency; `Rhoella::PluralRules`, cardinal + ordinal
  tables, `RULES` as the locale-keyed override table)
- **isolation** is on by default, like fluent.js and fluent-rs
  (`Bundle.new(use_isolating: false)` to switch off): a placeable in a
  multi-element pattern is wrapped in U+2068/U+2069 — except bare
  message references, bare term references and string literals, per
  the fluent-rs rule

## MessageFormat 2

Unicode MessageFormat 2 sits **beside** the Fluent engine — its own
parser, evaluator and default function registry, the full specification
(`unicode-org/message-format-wg` at the conformance-suite commit
`f7de92a0593b`): **462 of 462 cases of the official suite pass**
(`docs/messageformat2-conformance.md`; the machine-readable report is
`docs/messageformat2-conformance.json`, regenerated and byte-checked in
CI; `docs/messageformat2.md` is the contract, `docs/mf2-migration.md`
the adoption and migration guide).

    Rhoella.mf2_format("hello {world}")
    #=> "hello \u2068world\u2069"      (the Default Bidi Strategy)
    Rhoella.mf2_format("hello {world}", bidi_isolation: :none)
    #=> "hello world"
    Rhoella.mf2_format(".input {$n :number} .match $n one {{one apple}} * {{{$n} apples}}",
                       { "n" => 3 })
    #=> "3 apples"
    errors = []
    Rhoella.mf2_format("hello {$missing :number}", {}, errors: errors, bidi_isolation: :none)
    #=> "hello {$missing}"   errors.map(&:type) #=> ["unresolved-variable", "bad-operand"]
    Rhoella.mf2_format_parts("{#b}bold{/b}", bidi_isolation: :none)
    #=> [{"type"=>"markup", "kind"=>"open", "name"=>"b"}, {"type"=>"text", "value"=>"bold"},
    #    {"type"=>"markup", "kind"=>"close", "name"=>"b"}]

`.input`/`.local` declarations and `.match` selection (exact, CLDR plural
and ordinal keys), unquoted and quoted literals, markup and attributes,
the `u:dir`/`u:id` options, the default functions (`:string`, `:number`,
`:integer`, `:percent`, `:offset`, `:currency`, `:date`, `:time`,
`:datetime`, plus rhoella's RBNF `:spellout`/`:ordinal`) over the sealed
CLDR number symbols, patterns, currency data and date patterns, the
recoverable error list, and the parts result. A malformed message raises
`Rhoella::MF2::SyntaxError`; a message that violates the data model
raises `Rhoella::MF2::DataModelError` (`type` is the specification's
error name).

`Rhoella::Migrate.icu_mf1` is the one-shot ICU MessageFormat 1 converter
(`rhoella/rhoella#465`): it parses an ICU MF1 message and emits
MessageFormat 2 (`format: :mf2`, default) or Fluent (`format: :ftl`),
with a loss report for every construct that cannot be carried over
exactly (`docs/icu-mf1-migration.md` is the contract and the mapping
tables; `testsuite/fuzz/icu-mf1-corpus.json` is the 59-case corpus,
replayed in CI and cross-checked against FormatJS `intl-messageformat`).
The `rhoella migrate icu-mf1 FILE... [--format mf2|ftl]` CLI subcommand
wraps it.

    Rhoella::Migrate.icu_mf1("{count, plural, one {# item} other {# items}}").text
    #=> ".input {$count :number}\n.match $count\none {{{$count} item}}\n* {{{$count} items}}"

`Rhoella::Xliff.export` / `Rhoella::Xliff.import` are the XLIFF 2.2
round-trip (`rhoella/rhoella#464`): export Fluent or MessageFormat 2 source
to an OASIS XLIFF 2.2 Core document (one `<unit>` per message, attribute and
term; doc comments as `<notes>`; placeables as `<ph disp>`; selects mapped to
the Plural, Gender, and Select module `pgs:1.0` — `pgs:switch` / `pgs:case` —
with anything not exactly representable kept as an opaque `<ph>` and recorded
as a loss), and import it back (preferring `<target>` when a translation is
present). The imported source formats identically to the original
(`docs/xliff.md` is the contract; `testsuite/fuzz/xliff-corpus.json` is the
26-case corpus; the `rhoella xliff export` / `import` CLI subcommands wrap
it).

    xml = Rhoella::Xliff.export("m = { $n ->\n    [one] one\n   *[other] many\n}\n").text
    #=> an XLIFF 2.2 document with <unit id="m" pgs:switch="plural:n"> and pgs:case="one" / "other"
    Rhoella::Xliff.import(xml).text
    #=> "m = { $n -> [one] one *[other] many }\n"

## The number config (the one number surface the engine keeps)

Numbers **render in plurimath** — the STEM algorithm (radix conversion,
hex capitalization, padding, digit budgets, notation coefficients) is
plurimath's, and so are the publication conventions (ISO 80000-1, ITU,
SI Brochure) as plurimath data. rhoella owns the **l10n number config**:
what CLDR says about a locale, handed to the renderer.

```ruby
Rhoella.number_format("hi")
#=> { "cldr_release" => "49.1.0", "locale" => "hi",
#     "default_numbering_system" => "latn",
#     "symbols" => { "decimal" => ".", "group" => ",", "plusSign" => "+",
#                    "minusSign" => "-", "percentSign" => "%" },
#     "minimum_grouping_digits" => 1,
#     "patterns" => { "decimal" => "#,##,##0.###" },
#     "grouping" => { "primary" => 3, "secondary" => 2 } }

Rhoella.number_symbols("de")
#=> the raw sealed record: the symbols, "minimum_grouping_digits" ("1"),
#    "decimal_pattern" ("#,##0.###") — unchanged (rhoella#25)

Rhoella.number_format("hi").symbols.decimal  #=> "."
Rhoella.number_format("hi").grouping.primary #=> 3
```

`grouping` is read off the decimal pattern — `primary` is the rightmost
group, `secondary` the fixed size before it (`hi`/`en-IN` 3 / 2; `null`
everywhere else) — and `minimum_grouping_digits` is the CLDR rule that
keeps four-digit numbers ungrouped in `es`/`it`/`pl`/… (2). Locales the
package lacks resolve to `nil` through the subtag ladder, like every
other locale function; the data is the optional `rhoella-cldr` gem.

### Removed in 0.3.0: the number-profile renderer (rhoella#36)

The number-profile renderer (`Rhoella.render_number`,
`Rhoella::Profiles`, and the napi/PyO3 equivalents) is **removed**.
Numbers render in
[plurimath](https://rubygems.org/gems/plurimath) — the STEM algorithm
and the publication conventions (ISO 80000-1, ISO 2533, ITU, SI
Brochure) live there now — and rhoella keeps only the CLDR number
config above. The `rhoella-dictionaries` package is deprecated.

## Punctuation profiles (config, not glyphs)

Punctuation is a set of **constructs** — quote, parenthetical, list
item, label and value, clause terminal, range — each with its own marks,
its own terminator placement and its own nesting behaviour, so it cannot
be a glyph table and it cannot be a regex over CJK. `rhoella#90` adds the
profiles as a new rhoella-owned artifact family: CLDR carries list
patterns and no delimiters, quotes or typography artifacts, so these are
authored, sealed and shipped here rather than baked.

```ruby
Rhoella.punctuation("ja")                     # JIS Z 8301:2019: ，U+FF0C, “ ”
Rhoella.punctuation("ja", variant: :koumbun)  # 公用文: 、U+3001, 「」
Rhoella.punctuation("zh-CN")                  # GB/T 15834—2011
Rhoella::Punctuation.variants("ja")           # ["jis", "koumbun"]
```

A profile is l10n **config**: rhoella holds no punctuation algorithm, the
renderer realizes the text and author prose is never rewritten. The
grammar (span types, terminator placement, nesting by content,
boundary-class spacing with the `aki` distinction, two-phase realization,
the prescribed / current-flavour / authored-default provenance tiers) is
specified in `docs/punctuation-profile.md`; the data lives in
`profiles/punctuation/`, sealed by `manifest.json` and
`tools/seal_punctuation.rb` (recomputed by hand after an intended edit —
a render never generates data).

## The rhoella command line

The gem ships an executable — `rhoella` — for catalog authors and pipeline
operators (rhoella/rhoella#267):

```bash
rhoella lint FILE...              # parse FTL resources; report parser errors (exit 1 on errors)
rhoella validate FILE... [--locale LOCALE] [--cldr PATH]
                                  # undefined message / term / attribute references, duplicate
                                  # ids, and NUMBER select keys against the CLDR plural categories
rhoella qa --source FILE --target FILE --source-locale L --target-locale L [--json]
                                  # compare a translation catalog with its source (exit 1 on findings)
rhoella diff OLD NEW [--json]     # list the changes between two catalog versions
rhoella cldr verify [PATH]        # verify the sealed CLDR data package (every artifact's seal)
rhoella cldr locales [PATH]       # list the sealed package's locales and its release
rhoella version                   # print the version
```

`lint`, `validate`, `qa` and `diff` never render (the engine boundary); a
formatter is a CST concern. `--locale` with a sealed package (installed
`rhoella-cldr`, `--cldr PATH`, or `RHOELLA_CLDR_DATA`) turns on the
plural-category check for `NUMBER(...)` selectors; `qa`'s
`--target-locale` drives the `missing-plural-arm` check from the sealed
plural rules. The full CLI contract is [docs/cli.md](docs/cli.md).

## Fluent semantics preserved

- a missing variable renders as `{$name}`
- a reference to an unknown message or attribute renders the literal
  source `{id}` / `{id.attr}`; a function call resolves through the
  bundle's registry, and an unregistered name renders `{FN()}` (name
  only, per upstream)
- a direct format of a message with no value returns **nil** — the
  null value, like fluent.js and fluent-rs (the ruling is recorded in
  `tools/run_behavior.rb`); unknown messages, unknown attributes and
  resolution errors still raise
- term parameters bind as variables inside the term; outer variables
  are NOT inherited into term resolution — only the call arguments are
- cyclic references fall back to their source form and resolution
  continues; the number of placeable resolutions per format is bounded
  (`ResolutionError`); there is no depth cap — deep acyclic chains
  resolve
- a selector without a default arm is a parse error

## Contract

`testsuite/` holds the conformance layers: `upstream/` (the
cross-implementation parser fixtures of the Fluent spec, classified in
`manifest.json`, and the fluent-rs resolution fixtures under
`upstream/behavior/`, run by `tools/run_behavior.rb` — every skip
carries a class, and the summary prints per-class counts:
whole-suite (bomb, context, transform, with named reasons) plus the
upstream fixture skip flags) and `semantics/` (resolution vectors: FTL
resources plus the expected resolutions generated by the Ruby
reference, `tools/gen_vectors.rb`, at the engine defaults — isolation
on, en plurals, the default function registry). Every runtime must
reproduce the parse classification and every resolution vector
exactly. Each runtime runs both layers in CI.

The weekly `upstream watch` workflow (`.github/workflows/mf2-suite-watch.yml`,
report-only) reports upstream drift: the MF2 conformance suite at
`unicode-org/message-format-wg` main against the vendored snapshot, the
cldr-json release against the CLDR pin, the Fluent upstream watch
(`projectfluent/fluent`, `fluent-rs`, `python-fluent` against the pinned
commits, plus whether the spec still declares the future Fluent 2.0 — see
`docs/fluent-engine.md`, "Fluent 2.0 watch") and the ICU4X MessageFormat 2
watch (whether `unicode-org/icu4x` main carries the MF2 parser
`components/experimental/src/messageformat`, its PR states, and whether a
published `icu_experimental` postdates the latest merged parser PR — the
cue to add the ICU4X MF2 row to the benchmark harness).

Regenerating the vectors after an intentional semantic change:

    ruby tools/gen_vectors.rb

## Differential fuzzing

`tools/fuzz_parity.rb` is the seed-driven FTL fuzzer (rhoella/rhoella#264):
a SplitMix64 generator emits random resources (messages, terms,
attributes, multiline patterns, placeables, selects, references and
cycles, isolation characters, unicode/surrogate escapes, junk lines,
malformed tails, duplicate ids) and records the Ruby reference's
construction-error records, `has_message` answers and format results as
`testsuite/fuzz/corpus.json` — the fixture the Rust, TypeScript and
Python legs replay (`tests/fuzz_corpus.rs`, `test_fuzz_corpus.ts`,
`test_fuzz_corpus.py`). `--seed N --count N` replays a seed, `--emit PATH`
writes a corpus, `--replay PATH` re-checks one against the reference; on
the native lane (the magnus extension built) the harness also formats
random raw patterns against the reference (`RHOELLA_ENGINE=rust`), and a
mismatch is delta-shrunk to a minimal input printed with the seed. The
PR CI runs the small seed budget; `.github/workflows/fuzz.yml` runs the
wide range weekly.

`tools/cldr_sweep_oracle.rb` emits `testsuite/fuzz/sweep.json` — the
all-locales CLDR sweep (31 locale surfaces × the 96 baked locales, 2,976
cases) — and every leg replays it (`tests/cldr_sweep.rs`,
`test_cldr_sweep.ts`, `test_cldr_sweep.py`, `spec/cldr_sweep_spec.rb`).

## Ractors

The engine follows the **Context architecture**: global READ-ONLY content is
shared — one deep-frozen, shareable object per artifact that every Ractor
reads by identity (`Rhoella::Data`); context information is NOT shared
unless explicitly useful and safe — each thread of execution owns a
`Rhoella::Context` (compiled state such as RBNF rule groups and collation
comparators, plus its own copies of data the main Ractor has not loaded
yet), and `Rhoella::Bundle` is the explicit Fluent context the host
constructs.

No setup step is needed before spawning worker Ractors: the library
resolves and publishes the sealed package directories into the shared data
layer as it loads in the main Ractor, and every `data_path=` resolves and
publishes that surface's directory immediately — a worker spawned after
the host configured its paths (or with the data package installed) runs
the public API directly:

    worker = Ractor.new do
      Rhoella.mf2_format("Hello { $name }", { "name" => "Tse" }, locale: "en",
                         bidi_isolation: :none)
    end
    worker.value #=> "Hello Tse"

`Rhoella.publish_ractor_state!` remains available (it is what the
autopublish calls) — per-module entry points:
`Rhoella::Cldr.publish_ractor_state!`,
`Rhoella::Punctuation.publish_ractor_state!`,
`Rhoella::Collation.publish_ractor_state!`,
`Rhoella::Native.publish_ractor_state!`; set `RHOELLA_NO_AUTOPUBLISH=1` to
skip the load-time publish and call it yourself.

The publish also materializes every lazily loaded public-API constant
(`Rhoella.eager_load_for_ractors!`: the RBNF, plural-rule, MF2, CST and
Record autoloads, the collation decomposition table, `Digest::SHA256`).
Ruby < 3.4 forbids an autoload or any `require` from a non-main Ractor, so
a worker that touched a constant the main Ractor had not loaded yet failed
on its first call (`Ractor::UnsafeError` / `Ractor::IsolationError`,
rhoella/rhoella#371) — the global read-only half of the Context
architecture is loaded in the main Ractor before any worker runs. Worker
Ractors need **Ruby ≥ 3.1**: on 3.0 the VM forbids class/module instance
variable and `ENV` access from a non-main Ractor.

Host configuration is main-Ractor state: `Rhoella::Cldr.data_path=`,
`Rhoella::Collation.data_path=`, `Rhoella::Punctuation.data_path=` and
`Rhoella::Native.set_data_dir` raise `Ractor::IsolationError` from a worker
Ractor instead of re-pointing the process-global native core
(rhoella/rhoella#372).

Every public operation also accepts an explicit `context:` —
`Rhoella.spellout(3, locale: "ja", context: ctx)`,
`Rhoella::Collation.compare(a, b, locale: "de", context: ctx)`,
`Rhoella::Punctuation.metadata("de", context: ctx)` — runs under that
`Rhoella::Context` for the duration of the call (the
`Rhoella::Context.with(ctx) { ... }` seam) and leaves `Context.current`
untouched.

In a worker Ractor the Fluent formatter and `Bundle` work (the
`Rhoella::Functions::NUMBER` / `SPELLOUT` / `ORDINAL` / `LIST` lambdas are
shareable), along with the CLDR locale surfaces, MessageFormat 2
(`Rhoella.mf2_format`), `Rhoella::CST.parse`, the punctuation profiles and
the native collation comparator (`Rhoella::Collation.compare` / `sort_key` /
`search`). A worker reads the shared artifact objects the main Ractor
loaded; for data the main Ractor has not loaded it parses its own
shareable copy into its Context without touching the shared store. When no
package resolves anywhere (neither the host's path, the installed data gem,
nor the ENV variable), a worker raises the same loud missing-package
`CldrError` as the main Ractor.

Both collation engines run in workers: the native comparator, and the
reference (pure-Ruby) comparator, which canonically decomposes with a
baked shareable table (`Rhoella::Collation::NFD_DECOMPOSITIONS` plus the
UAX #15 Hangul algorithm) instead of `String#unicode_normalize` — Ruby's
implementation of that method keeps a mutable global cache a non-main
Ractor cannot read (rhoella/rhoella#301). The predefined `NFC`/`NFD`/
`NFKC`/`NFKD` transforms evaluate the baked UCD 18.0.0 tables on every
Ractor too (canonical decompositions and combining classes from the
UCD 18.0.0 `UnicodeData.txt`-derived `collation_nfd.rb`, compatibility
decompositions and composition exclusions from the sealed
`normalization.json` artifact, rhoella/rhoella#470).

Parallel worker Ractors work on CRuby 4.0 since 0.3.70: the builtins
(`Rhoella::Functions::NUMBER` / `SPELLOUT` / `ORDINAL` / `LIST`, MF2's
`"string"`) are shareable `Method` objects rather than shareable Procs.
Calling a shareable Proc concurrently from several Ractors aborted
CRuby 4.0 in a fraction of runs (a runtime heap-corruption defect under
parallel Ractors and the shared GC — the ruby/ruby Bug #22075 / #21200
class, reproducible on 4.0.7 and 4.0.10 with the native extension
unloaded); the `Method` form does not, and Ruby 4.1's per-Ractor GC
fixes it either way (verified on 4.1.0-preview1 and 4.1.0-preview2).
The `Method` form is the permanent design — a revert has no benefit and
would reintroduce the abort on the 4.0.x Rubies the gem supports
(rhoella/rhoella#315); `bundle exec ruby tools/ractor_stress.rb` is the
regression stress (clean on 4.0.x since 0.3.70).

## Runtimes

    ruby -I reference/ruby -e 'require "rhoella"; puts Rhoella::Bundle.new.add_resource(File.read("testsuite/semantics/resources/core.ftl")).format("hello", "name" => "TSE")'
    # and in the sibling repositories:
    #   rhoella-py: python3 test_parity.py
    #   rhoella-rs: cargo test
    #   rhoella-ts: npm test

## Security and supply chain

Report vulnerabilities privately through GitHub's private vulnerability
reporting — see [SECURITY.md](SECURITY.md).

The gems published by `.github/workflows/release.yml` — the platform
gems and the source gem — are built in GitHub Actions and attested with
SLSA build provenance (`actions/attest-build-provenance`) in the same
run that pushes them; the attested file is the exact `.gem` uploaded to
RubyGems. Verify a downloaded release with:

    gh attestation verify rhoella-<version>.gem --repo rhoella/rhoella

RubyGems uploads use Trusted Publishing (OIDC — no long-lived publish
tokens). `.github/workflows/scorecard.yml` runs OpenSSF Scorecard weekly
and publishes the result to the Scorecard API (badge above). The
optional CLDR data package (`rhoella-cldr`) checksum-verifies every
artifact against its sealed manifest; the engine needs no ICU at
runtime. The fleet-wide assurance picture — every repository's provenance
attestations, Scorecard workflow, CI gates (Miri, sanitizers, mutation
testing, fuzzing, `cargo deny`, the SBOM), the sealed-data checksum model,
the release audit, and what is deliberately not claimed — is in
[docs/assurance.md](docs/assurance.md).
