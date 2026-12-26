# Rhoella Specifications

Normative technical specifications for the **rhoella** localization engine fleet
(`rhoella` Ruby reference/gem, `rhoella-rs` Rust core, `rhoella-ts` TypeScript/
Node/napi, `rhoella-py` Python/PyO3, `rhoella-cldr` sealed data package, and
`rhoella-testsuite` conformance snapshot).

Every specification below is grounded in the Ruby reference implementation
(`reference/ruby/`) and the sealed artifact schemas at **CLDR 49.0.0 / UCA
16.0.0**, and ships inside the `rhoella` gem alongside the code and profiles so
installed consumers can read the exact contracts directly.

## Specification index

| Document | Subsystem | Primary contracts specified |
|---|---|---|
| [fluent-engine.md](fluent-engine.md) | Fluent (FTL) core engine | EBNF grammar, v3 line-machine parser, junk recovery, AST/IR, UTF-16 surrogate-straddle pairing (`rhoella-rs#38`), `Bundle` API & `Parser`/`Overriding` errors, `Formatter` semantics, `Budget::LIMIT`, `use_isolating: false` default, `transform` spans, native dispatch, `rhoella-testsuite` conformance |
| [messageformat2.md](messageformat2.md) | MessageFormat 2 (MF2) v1 core subset | MF2 beside Fluent (separate entry points), the v1 grammar (patterns, escapes, placeholders, `.input`/`.local` declarations, `{{ pattern }}`), the mapped function registry (`:number`/`:string`/`:spellout`/`:ordinal`), the fallback law, the named syntax errors, the 67-case oracle across the four legs, the scope decision (out of scope: `.match`, ICU functions, bidi isolation) |
| [locale-data-package.md](locale-data-package.md) | Sealed `rhoella-cldr` package | Code/data separation (`rhoella#24`), `manifest.json` & `delta.json` schemas, 1,316-artifact inventory, 3-tier resolution order, SHA-256 verification on read, subtag-ladder resolution & the CLDR parent-locale overrides (`parent_locale` / `collation_parent`) & the likely-subtags maximization (`maximize_locale` / `minimize_locale`) & the locale-alias canonicalization (`canonical_locale`) & the territory containment (`territory_containment` / `territory_contains` / `territory_containers`) & the subdivision containment (`subdivision_contains` / `subdivision_container` / `subdivision_containment`) & the character fallbacks (`character_fallback` / `character_fallbacks`) & the language matching (`language_match_distance` / `language_matching`) & the grammatical features (`grammatical_features` / `grammatical_derivations` / `person_list_gender`) & the emoji annotations (`emoji_annotation` / `emoji_annotations`) & the BCP 47 keywords and subdivision/zone aliases (`bcp47_keyword` / `bcp47_keywords` / `subdivision_alias` / `zone_alias`) & the person names (`person_names` / `person_name_order` / `person_name_pattern`) & the `-u-` keyword parser (`locale_keywords`) & the segmentations (`segmentations` / `sentence_suppressions`) & the units grammatical variants (`unit_gender` / `unit_grammatical_pattern`) & the derived emoji annotations (`emoji_derived_annotation` / `emoji_derived_annotations`) & the locale layout (`locale_layout`) & the context transforms (`context_transforms` / `context_transform`) & the character labels (`character_labels` / `character_label` / `character_label_pattern`) & the typographic names (`typographic_names` / `typographic_name`) & the exemplar characters (`exemplar_characters`) & the compact decimal formats (`compact_decimal_formats` / `compact_decimal_pattern`) & the currency spacing (`currency_spacing`) & the numbering-system symbols (`number_symbols_for`) & the regional-grouping scope (`rg_scope`), two-tier error law, offline bake order & all-from-tag embed pipeline |
| [number-format.md](number-format.md) | Numbers, plurals, RBNF | Number-boundary ruling (`rhoella#36`), `number_symbols` & derived `number_format` (grouping sizes, `patterns.{decimal,percent,currency}`), `NUMBER`/`SPELLOUT`/`ORDINAL`/`LIST` builtins, TR35 plural-rule operands & grammar, the plural-ranges table (`plural_range`, 4,932-case oracle), the numbering-systems registry (`numbering_system` / `numbering_systems` / `default_numbering_system` / `other_numbering_systems`, 312-case oracle), RBNF evaluator subset & `rbnf_rulesets` discovery |
| [collation.md](collation.md) | UCA 16 & tailorings | `collation/root.json` (DUCET) & 65 tailoring schemas (`weights`, `prefixes`, `reorder_map`, `backwards_secondary`, `case_first`, `alternate`, `suppress_contractions`), UTS#10 Table 16 implicit weights, NFD + cluster sort + prefix + S2.1.2/D33/D34 discontiguous contractions, legacy root vs 8-byte tailored wire sort keys, 206,311-pair UCA & ICU oracle gates |
| [units-and-currencies.md](units-and-currencies.md) | Units & currencies | `units/<locale>.json` & `currencies/<locale>.json` schemas, dual-mode `count` resolver, `unit_name`/`unit_pattern`/`unit_compound_pattern`, `currency_name`/`currency_symbol`/`currency_pattern`, the per-currency fraction metadata (`currency_fraction`, 82-case oracle), the territory unit preferences (`unit_preference` / `unit_preferences`, TR35 usage truncation, 3,972-case oracle), CLDR narrow → standard → ISO-4217 fallback chain, `{0}`/`{1}` host-substitution boundary, 7,882-case units & currency oracles |
| [dates.md](dates.md) | Calendars, date patterns, relative dates | `calendars/` (17 CLDR calendars — gregorian + sixteen non-gregorian — with months/days/dayPeriods/quarters/plain-key eras, 1,836-case calendar oracle), `date-formats/` (12 standard patterns + `availableFormats` skeletons, `U+202F` preservation), `date-fields/` (9 kept fields, locale-extensive offsets, canonical integer-offset guard across `i32` bindings, `weekday` single-message loud law), 2,958-case oracle, `date-intervals/` greatest-difference maps + fallback, `time-zones/` (format templates, metazone names, zone tables, the derived zone → metazone map, 8,197-case oracle), `week-data.json` (the resolved weekData record — region, first_day, min_days, weekend bounds, week_of_preference — 105-case oracle), `calendar-preferences.json` (the territory's ordered calendar list) and `time-data.json` (the hour-cycle preferred/allowed record) — 210-case supplemental calendar oracle, `day-period-rules.json` (the format/selection day-period rules; `day_period` / `day_period_rules`; 1,523-case oracle), `windows-zones.json` (the Windows → IANA time zone mapping — `windows_zone` / `windows_zones` / `windows_zone_name`; 1,102-case oracle) |
| [locale-surfaces.md](locale-surfaces.md) | Display names, lists, delimiters | `display-names/` (`languages`/`scripts`/`territories` + 688-case oracle), `list-patterns.json` recursive pair composition (`standard`/`or`/`unit` + `", "` miss fallback), `delimiters/` vs authored punctuation boundary |
| [punctuation-profile.md](punctuation-profile.md) | Authored punctuation profiles | Construct grammar (20 span types), terminator placement by scope, nesting ladders vs reuse, `aki` boundary spacing, provenance tiers, ISO 24229 identity, the pause/range/dash/ellipsis role vocabulary consumer contract (`rhoella#90`, `#134`, `#158`), `Rhoella::Punctuation` loader & override tier |
| [native-engine.md](native-engine.md) | Native engine (magnus extension) | Extension load order & `Native.available?` / `active?` / `engine` fallback; the platform gems (`lib/rhoella/<major.minor>/rhoella_native.*`, `RUBY_CC_VERSION` & the cross image built from `docker/` — rake-compiler-dock 1.13.0 (Ruby 4.1.0 final) plus the rb-sys Rust layer — #331, #379, the built-gem assertion); the stable-API compiled fallback (`use_stable_api_compiled_fallback`, `RB_SYS_STABLE_API_COMPILED_FALLBACK`, the darwin `CC`/`AR` wrapper routing #334); the data-dir seeding seam (`Native.set_data_dir`, `publish_ractor_state!`); the Ractor contract (shareable Method builtins, per-Ractor memos, the NFD decomposition table) |
| [cli.md](cli.md) | `rhoella` CLI | `lint`, `validate` (`--locale`, `--cldr`), `cldr verify` / `cldr locales`, `version` / `help`; exit codes; package resolution |

## Fleet-wide architectural laws

1. **Four legs, one arbiter**: Every new surface lands in the Ruby reference
   (`rhoella`) and Rust core (`rhoella-rs`) first, then napi (`rhoella-ts`) and
   PyO3 (`rhoella-py`). Byte-identical outputs and error messages are enforced
   by family oracles generated from the Ruby reference.
2. **Code-only engine; optional sealed data**: Core Fluent never reads CLDR
   data. Locale surfaces resolve `rhoella-cldr` lazily and SHA-256 verify every
   artifact against `manifest.json`. The single exception is authored
   punctuation profiles (`profiles/punctuation/`), which ship in the engine and
   testsuite snapshot.
3. **Number boundary (`rhoella#36`)**: Numbers render in **plurimath**. Rhoella
   supplies number configuration (`number_format`) and localized templates with
   literal `{0}` / `{1}` / `¤` placeholders left untouched for the host.
4. **Two-tier error law**: Unknown locales through the subtag ladder return
   `nil` / `None` / `null` (except RBNF and Fluent functions inside a render);
   invalid domain parameters, missing required codes (units/currencies/rulesets),
   and missing or tampered data packages always raise loud errors.
