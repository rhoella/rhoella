# Comparison board — conformance and differential evidence

Draft content for the site's comparison / conformance board
(`rhoella/rhoella-rs#126`). Every row names its source artifact or
tool so the number can be checked and reproduced; nothing here is
hand-typed from memory. Run date of the recorded gates:
**2027-01-02**, CLDR pin **49.1.0** (rhoella-cldr 0.2.58), testsuite
snapshot **v0.1.33**.

## MessageFormat 2 — the official conformance suite

| measure | result | evidence |
|---|---|---|
| unicode-org/message-format-wg conformance suite (`test/tests/*.json`, 16 files, commit `f7de92a0593b`) | **462 / 462** cases (100%) | [docs/messageformat2-conformance.md](messageformat2-conformance.md); `ruby tools/mf2_conformance.rb`; suite vendored at `testsuite/mf2/` (`ruby tools/vendor_mf2_suite.rb`, seal-verified) |
| string assertions (`exp`) | 259 / 259 | same |
| parts assertions (`expParts`) | 20 / 20 | same |
| error assertions (`expErrors`, in order) | 462 / 462 | same |
| every leg runs the suite itself | Ruby reference, Rust core, TypeScript, Python — 462/462 each | `tools/mf2_conformance.rb`; `rhoella-rs/tests/mf2_suite.rs`; `rhoella-ts/test_mf2_suite.ts`; `rhoella-py/test_mf2_suite.py` |
| MF2 semantic oracle (non-suite cases, four legs) | 185 cases | `testsuite/fuzz/mf2-oracle.json`; `ruby tools/mf2_oracle.rb` |
| upstream watch (report-only) | weekly `upstream watch` workflow | `.github/workflows/mf2-suite-watch.yml`; `tools/mf2_upstream_watch.rb` |

## Fluent — upstream conformance and behaviour

| measure | result | evidence |
|---|---|---|
| fluent-rs behaviour fixtures (upstream pin `0f87afbb`, 17 fixtures) | **175 asserts pass, 4 skipped** | `ruby tools/run_behavior.rb` (count gate `EXPECTED_PASSED = 175`, `EXPECTED_SKIPPED = 4`); `testsuite/upstream/behavior/manifest.json`; rulings in `RUNTIME-CONTRACT.md` ("Behavior-suite skips") |
| skipped asserts | 4 = 1 whole-suite `bomb` (rhoella raises rather than partial-render) + 3 upstream fixture skip flags (message references isolate in all four engines) | same |
| upstream Fluent parser fixtures | 39 fixtures match the manifest | `ruby tools/run_conformance.rb`; `testsuite/manifest.json` |
| semantics vectors (four legs) | core 57, errors 8, parse-errors 48 | `testsuite/semantics/expected/{core,errors,parse-errors}.json`; `ruby tools/gen_vectors.rb` |
| punctuation family vectors | 11 profiles, 52 lookups | `testsuite/semantics/expected/punctuation.json`; `ruby tools/gen_vectors.rb` |
| CST oracle | 39 fixtures, 11 stream, 4 diagnostics | `testsuite/fuzz/cst-oracle.json`; `ruby tools/cst_oracle.rb` |

## CLDR family oracles — the Ruby reference is the arbiter

Each family oracle is generated from the Ruby reference and asserted
byte-identically by `rhoella-rs`, `rhoella-ts` and `rhoella-py`. Counts
below are the generators' own output (`ruby tools/<name>_oracle.rb
/tmp/out.json`), 2026-12-31, 96 baked locales:

| family | cases | tool |
|---|---:|---|
| annotations (emoji) | 385 | `tools/annotations_oracle.rb` |
| BCP 47 keywords / aliases | 232 | `tools/bcp47_oracle.rb` |
| calendars (17 calendars) | 1,836 | `tools/calendar_oracle.rb` |
| calendar supplemental (preferences, time data) | 210 | `tools/calendar_supplemental_oracle.rb` |
| case mapping (Unicode 18.0.0) | 8,737 | `tools/case_oracle.rb` |
| catalog workflow (qa / diff / pseudo) | 25 | `tools/workflow_oracle.rb` |
| character fallbacks | 173 | `tools/character_fallbacks_oracle.rb` |
| CLDR misc | 3,681 | `tools/cldr_misc_oracle.rb` |
| currency fractions | 82 | `tools/currency_fractions_oracle.rb` |
| currencies (name / symbol / pattern) | 3,900 | `tools/currency_oracle.rb` |
| date fields (relative dates) | 2,958 | `tools/date_fields_oracle.rb` |
| date formats (12 patterns + skeletons) | 625 | `tools/date_formats_oracle.rb` |
| date intervals | 1,692 | `tools/date_intervals_oracle.rb` |
| day periods | 1,523 | `tools/day_periods_oracle.rb` |
| display-name kinds | 306 | `tools/display_kinds_oracle.rb` |
| extensions | 123 | `tools/extensions_oracle.rb` |
| grammatical features | 154 | `tools/grammatical_features_oracle.rb` |
| language matching | 2,601 | `tools/language_matching_oracle.rb` |
| likely subtags | 1,156 | `tools/likely_subtags_oracle.rb` |
| list styles | 855 | `tools/list_styles_oracle.rb` |
| locale aliases | 891 | `tools/locale_aliases_oracle.rb` |
| locale display pattern | 106 | `tools/locale_display_pattern_oracle.rb` |
| measurement data | 105 | `tools/measurement_data_oracle.rb` |
| mixed units | 882 | `tools/mixed_units_oracle.rb` |
| number format (derived records) | 25 locale records | `tools/number_format_oracle.rb` |
| number patterns | 107 | `tools/number_patterns_oracle.rb` |
| numbering systems | 312 | `tools/numbering_systems_oracle.rb` |
| numbers families (compact, spacing, per-system symbols) | 738 | `tools/numbers_families_oracle.rb` |
| parent locales | 359 | `tools/parent_locales_oracle.rb` |
| person names | 287 | `tools/person_names_oracle.rb` |
| plural ranges | 4,932 | `tools/plural_ranges_oracle.rb` |
| RBNF fractions | 5,360 (2,332 unsupported rows recorded) | `tools/rbnf_fractions_oracle.rb` |
| RBNF (spellout / ordinal) | 14,920 | `tools/rbnf_oracle.rb` |
| rg scope | 16 paths | `tools/rg_scope_oracle.rb` |
| subdivision containment | 5,464 | `tools/subdivision_containment_oracle.rb` |
| subdivision names | 122 | `tools/subdivision_names_oracle.rb` |
| supplementary register | 1,496 | `tools/register_oracle.rb` |
| territory containment | 371 | `tools/territory_containment_oracle.rb` |
| time zone names | 8,197 | `tools/time_zones_oracle.rb` |
| unit preferences | 3,972 | `tools/unit_preferences_oracle.rb` |
| units & currencies | 7,882 | `tools/units_oracle.rb` |
| week data | 105 | `tools/week_data_oracle.rb` |
| Windows zones | 1,102 | `tools/windows_zones_oracle.rb` |

**43 family oracles, 89,005 cases** (the sum of the counts above; two
oracles count records/paths rather than cases: number format 25
locale records, rg scope 16 paths).

| other differential / sweep fixtures | result | evidence |
|---|---|---|
| CLDR sweep across the public surface | 3,264 cases (34 surfaces × 96 locales) | `testsuite/fuzz/sweep.json`; `ruby tools/cldr_sweep_oracle.rb` |
| differential fuzz corpus | seed 20261219, committed fixture | `testsuite/fuzz/corpus.json`; `ruby tools/fuzz_parity.rb` |
| sealed package verification | manifest SHA-256 seals + artifact inventory | `ruby tools/verify_cldr.rb` |
| cross-leg surface parity matrix | 193 surfaces (rhoella-testsuite `surfaces.json`, v0.1.33) | `testsuite/surfaces.json`; `tools/check_surface_parity.rb`; `tools/surface_manifest.rb` |

## ICU gates — ICU is the independent oracle (Node `Intl`, full ICU)

These gates drive ICU through Node's `Intl` (the CLDR data as the
reference library implements it) and compare rhoella's engine/config
against it. They are local gates (not in CI; the host's ICU/CLDR
release decides the drift classes), skippable with an explicit flag.

| gate | corpus | result | tool / doc |
|---|---|---|---|
| collation, per-locale tailorings (ICU `Intl.Collator` is the oracle) | 36 locales, 948,060 string pairs | **0 strict disagreements, 0 lost distinctions** | `ruby tools/collation_gate_tailored.rb`; `tools/collation_oracle_icu.mjs`; [docs/collation.md](collation.md) |
| collation runtime options (sensitivity, numeric, case-first, ignore-punctuation) | 12 option sets × 1,540 pairs, 16 search vectors | **0 strict, 0 lost** (one case reports 14 finer distinctions — ICU folds what the engine keeps; reported, not failed) | `ruby tools/collation_options_oracle.rb`; `tools/collation_options_oracle_icu.mjs` |
| UCA 16.0.0 root collation (CollationTest) | 206,311 pairs | run in `rhoella-rs` (`tests/collation.rs`) | [docs/collation.md](collation.md) |
| `Intl.PluralRules` differential | 58,560 cases (96 locales × cardinal/ordinal × 304 numbers + category sets) | 58,064 pass; 496 ruled drift (CLDR 49.1 vs ICU's CLDR 48.0); 0 findings (the three #455 engine divergences fixed in rhoella/rhoella#462); 0 undocumented | `ruby tools/intl_differential_gate.rb plural`; [docs/intl-differential.md](intl-differential.md) |
| `Intl.NumberFormat` + `DisplayNames` differential | 9,984 cases (96 locales: decimal, grouping, percent, minus/plus sign, fraction digits, 14 currencies × symbol/narrow/name/format, currency fraction digits, numbering system) | 9,747 pass; 237 ruled drift; 0 undocumented | `ruby tools/intl_differential_gate.rb number`; [docs/intl-differential.md](intl-differential.md) |
| `Intl.DateTimeFormat` + `DisplayNames` differential | 6,058 cases (96 locales: date/time/datetime × 4 widths × 2 instants, 12 skeletons × 2 instants, eras, day periods at 14 times, 9 date-field names; 97 skeleton lookup misses) | 5,201 pass; 723 ruled drift; 134 ruled boundary; 0 undocumented | `ruby tools/intl_differential_gate.rb date`; [docs/intl-differential.md](intl-differential.md) |

Recorded oracle environment: **Node v24.24.0, ICU 78.3, bundled CLDR
48.0, Unicode 17.0**; the pinned bake is **CLDR 49.1.0**. Most gate
differences are that one-release drift; the rulings (drift / boundary /
finding) and the evidence for each are the tables in
[docs/intl-differential.md](intl-differential.md) and
`tools/intl_differential_rulings.json`.

## ICU4X comparison — the differential harness (`rhoella-rs#126`)

The ICU4X comparison harness (`rhoella-rs/benches/icu4x/`, the `icu4x` job
of `bench.yml`) runs rhoella against ICU4X 2.4 (`icu` 2.4.0, compiled data
CLDR 49.0.0, Unicode 18.0.0) over fixed corpora on the four overlapping
CLDR surfaces. Run date 2026-12-31; rhoella's sealed package is CLDR
49.1.0 (UCA 16.0.0 root). Every difference must match a documented cause
in the harness taxonomy — an undocumented difference fails `--check`.
Method, corpora and per-cause detail: [docs/icu4x-differential.md](icu4x-differential.md).

| comparison | corpus | result | evidence |
|---|---|---|---|
| plural category — rhoella vs ICU4X | the 304-number corpus × 96 locales × cardinal + ordinal | 58,368 cases: 58,034 agree, 334 differ — 334 ruled (0 undocumented): 145 `plural-signed-n`, 107 `icu4x-sr-latn-lookup`, 45 `plural-rational-range`, 37 `plural-locale-collapse` | `rhoella-rs/benches/icu4x/src/plural.rs`; the `icu4x-differential` CI artifact |
| collation order — rhoella vs ICU4X | root + 63 baked tailorings × 417-string corpus; order compared (byte sort keys differ by design) | 64 cases: 63 agree, 1 differ — ruled: 1 `fr-ca-backwards-secondary` (fr-CA, the đ/ð pair) | `rhoella-rs/benches/icu4x/src/collation.rs` |
| date skeleton output shape — rhoella vs ICU4X | the 7 date + 2 time skeletons of the 12 that ICU4X semantic fieldsets can express (Eh/EH hour-only and GyMMM era are surface gaps) × 96 locales × 2 instants, field order and styles | 1,343 cases: 1,035 agree, 308 differ — all ruled (288 `icu4x-surface-gap`, 18 `semantic-skeleton-length`, 2 `semantic-skeleton-order`) | `rhoella-rs/benches/icu4x/src/date_shape.rs` |
| display names — rhoella vs ICU4X | 80 language + 36 script + 78 territory codes × 95 locales (ICU4X `DisplayNames` is unavailable for bo); ICU4X 2.4 carries no currency display names | 18,430 cases: 18,418 agree, 12 differ — ruled: 12 `icu4x-data-gap` (English script "Thai" returns none in ICU4X) | `rhoella-rs/benches/icu4x/src/names.rs` |
| expected-difference taxonomy | — | 9 causes documented (`plural-signed-n`, `plural-rational-range`, `plural-locale-collapse`, `icu4x-sr-latn-lookup`, `fr-ca-backwards-secondary`, `semantic-skeleton-length`, `semantic-skeleton-order`, `icu4x-surface-gap`, `icu4x-data-gap`); total 78,205 cases, 77,550 agree, 655 differ, **0 undocumented** | [docs/icu4x-differential.md](icu4x-differential.md); `rhoella-rs/benches/icu4x/` |

## Evidence links

- Source of every count on this page: the tools and fixtures named in
  each row (this repository, `docs/`, `tools/`, `testsuite/`); the
  cross-leg fixtures live in `rhoella-rs/tests/cldr-data/`,
  `rhoella-ts/fixtures/`, `rhoella-py/fixtures/` (all-from-tag at
  rhoella-cldr **v0.2.49**).
- Issue: <https://github.com/rhoella/rhoella-rs/issues/126>
- Related gates: [docs/collation.md](collation.md),
  [docs/intl-differential.md](intl-differential.md),
  [docs/icu4x-differential.md](icu4x-differential.md),
  [docs/messageformat2-conformance.md](messageformat2-conformance.md),
  `RUNTIME-CONTRACT.md`; the harness in `rhoella-rs/benches/icu4x/`.
