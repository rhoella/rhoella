# ECMA-402 alignment

`rhoella#469`. How rhoella's CLDR surfaces map onto the ECMA-402
specification (`Intl.*`) and its active proposals — what rhoella
provides as data, what the host (`Intl`, `plurimath`, an MF2 `:number`
call) renders, the `Intl.DurationFormat` mapping in particular, and the
proposals to watch.

Status of the standards below was retrieved on **2027-01-01** from
<https://tc39.es/ecma402/> (the living ECMA-402 specification) and the
TC39 proposals index
<https://github.com/tc39/proposals/blob/main/ecma402/README.md>.

## The boundary (the number-boundary ruling)

ECMA-402 is a host API: its `Intl.*` constructors define formatting
*algorithms* (option resolution, fallback chains, matching) over CLDR
data. rhoella is not a host — by the number-boundary ruling
(`rhoella#36`) it owns the **CLDR config and vocabulary** that an
`Intl`-shaped formatter needs, and leaves number rendering and
locale matching to the host (plurimath, Node/browser `Intl`, ICU, or
the in-engine MF2 `:number` / Fluent `NUMBER` functions for message
formatting).

Alignment therefore means: for each ECMA-402 `Intl` feature, rhoella
exposes the underlying CLDR data the algorithm consumes, with the same
resolution rules (CLDR lookup, likely subtags, numbering systems),
and the divergences are where the algorithm itself or an unimplemented
proposal lives.

## `Intl.DurationFormat` (in ECMA-402, §13.5 "DurationFormat Objects")

The ECMA-402 spec defines `Intl.DurationFormat` with

- `style` ∈ `"long" | "short" | "narrow" | "digital"` (default `"short"`);
- per-unit options `years`, `months`, `weeks`, `days`, `hours`,
  `minutes`, `seconds`, `milliseconds`, `microseconds`, `nanoseconds`
  — each a style (`"long" | "short" | "narrow"`) or a display
  (`"auto" | "always" | "exceptZero"`), with `"always"` the default for
  `hours`/`minutes`/`seconds` and `"auto"` for the other units;
- `fractionalDigits` (0–9), `numberingSystem`, `localeMatcher`;
- for the non-digital styles, the parts are joined with
  `Intl.ListFormat` of `type: "unit"` and `style` equal to the
  DurationFormat style (in `"digital"` style the list style is
  `"short"` for the non-time units);
- the digital time part is built from the locale's `durationUnit`
  patterns (`hm`, `hms`, `ms`) — the separator and the `h`/`hh`
  two-digit choice come from the pattern.

rhoella carries every ingredient:

| DurationFormat ingredient | rhoella surface | source |
|---|---|---|
| per-unit text, long/short/narrow (`1 hour` / `1 hr` / `1h`) | `unit_pattern("duration-hour", count:, locale:, form:)` and `unit_name("duration-hour", locale:, form:)`; the nine CLDR duration units `duration-year`, `-month`, `-week`, `-day`, `-hour`, `-minute`, `-second`, `-millisecond`, `-microsecond`, `-nanosecond` | `units/<locale>.json` (`long`/`short`/`narrow`) |
| plural selection (`1 hour` vs `2 hours`, `2 часа` …) | `plural_category(count, locale, type: :cardinal)` (plus `plural_range` for ranges) | `plural-rules.json` |
| list joining of a non-digital duration (`type: "unit"`, style long/short/narrow) | `unit_sequence(parts, locale:, form: "long" \| "short" \| "narrow")` | `list-patterns.json` (`unit` / `unit-short` / `unit-narrow`) |
| digital separator and two-digit hours (`1:02:03` vs `1.02.03`) | `duration_pattern("hm" \| "hms" \| "ms", locale)` → `"h:mm:ss"`, `"hh:mm:ss"`, `"h.mm.ss"`, … | `units/<locale>.json` (`duration_patterns`) |
| number rendering of the digits (grouping, fraction digits, `fractionalDigits` 0–9) | `number_symbols`, `number_format`, `numbering_system` / `default_numbering_system` (config only; the host renders, or the in-engine `NUMBER` / MF2 `:number` for message text) | `number-symbols.json`, `numbering-systems.json` |
| negative durations | the host number sign (`number_symbols` `minusSign`; `NUMBER` `signDisplay`) | `number-symbols.json` |

### Worked trace: 1 hour, 2 minutes, 3 seconds

```
unit_pattern("duration-hour",   count: 1, locale: "en", form: "short") # => "{0} hr"
unit_pattern("duration-minute", count: 2, locale: "en", form: "short") # => "{0} min"
unit_pattern("duration-second", count: 3, locale: "en", form: "short") # => "{0} sec"
unit_sequence(["1 hr", "2 min", "3 sec"], locale: "en", form: "short")
# => "1 hr, 2 min, 3 sec"            (style "short")
unit_sequence(["1 hour", "2 minutes", "3 seconds"], locale: "en", form: "long")
# => "1 hour, 2 minutes, 3 seconds"  (style "long")
duration_pattern("hms", "en")         # => "h:mm:ss" → styled "1:02:03" (default hours "always")
duration_pattern("hms", "da")         # => "h.mm.ss" → styled "1.02.03" (Danish separator)
```

Locale variation of the digital patterns (`duration_pattern`) over the
96 baked locales: `hm` is `h:mm` (majority), `hh:mm` (af, be, lt) or
`h.mm` (da, fi, id, sr, sr-Latn-ME, sr-Cyrl-ME); `hms` and `ms` follow
the same three shapes (`h:mm:ss`/`hh:mm:ss`/`h.mm.ss`,
`m:ss`/`mm:ss`/`m.ss`). The `h` vs `hh` distinction in the pattern is
the spec's `twoDigitHours`; the `:` vs `.` separator is the locale's.

### Divergences and limits

- **The formatting algorithm is the host's.** rhoella does not
  implement `Intl.DurationFormat` (or any `Intl` constructor's
  option-resolution algorithm); a host builds the DurationFormat
  output from the surfaces above, as plurimath does for numbers.
- **`localeMatcher`** (`"best fit"` default, `"lookup"`): rhoella's
  locale resolution is the CLDR subtag ladder, not ECMA-402's
  BestFitMatcher/LookupMatcher algorithms.
- **`numberingSystem`**: rhoella exposes the registry and per-system
  symbols (`numbering_system`, `number_symbols_for`); the option's
  resolution (`resolvedLocale.[[nu]]` with `-u-nu-` and the default)
  is the host's, mirrored by
  `default_numbering_system(locale)` / `other_numbering_systems`.
- **`fractionalDigits`**: rhoella provides the number config
  (`number_format`, `number_patterns`) and the `NUMBER` builtin's
  fraction/significant-digit options for messages; the standalone
  `Intl.NumberFormat` rendering is plurimath's.
- **Digital style with no time fields** (e.g. days only): ECMA-402
  formats the non-time units with the `"short"` unit list style —
  `unit_sequence(..., form: "short")` covers that; CLDR defines
  exactly three `durationUnit` patterns (`hm`, `hms`, `ms`), which is
  what `duration_pattern` accepts.

## Other ECMA-402 surfaces rhoella backs with data

| `Intl` feature | rhoella data |
|---|---|
| `Intl.NumberFormat` (decimal, percent, currency, unit, compact, scientific, significant digits, signDisplay, numbering systems) | `number_symbols`, `number_format`, `number_patterns`, `compact_decimal_formats`, `currencies/*` (`currency_fraction`), `units/*`, `numbering_systems` — and the `NUMBER` builtin for in-message formatting |
| `Intl.PluralRules` (cardinal + ordinal) | `plural-rules.json` (`plural_category`, `Rhoella::PluralRules.category`, `plural_range`) |
| `Intl.DateTimeFormat` (patterns, skeletons, intervals, time zones, calendars) | `date-formats/*`, `date-intervals/*`, `calendars/*`, `time-zones/*`, `date-fields/*`, `day-period-rules.json`, `week-data.json` — and the `DATETIME` builtin |
| `Intl.ListFormat` | `list-patterns.json` (`list`) |
| `Intl.DisplayNames` | `display-names/*` |
| `Intl.RelativeTimeFormat` | `date-fields/*` (`relative_time_pattern`) |
| `Intl.Segmenter` (grapheme/word/sentence) | `segmentation-rules.json` + `unicode-properties.json` (`grapheme_boundaries`, `word_boundaries`, `sentence_boundaries`) |
| `Intl.Collator` | `collation/root.json` + tailorings (`Rhoella::Collation.compare` / `sort_key` / `search`), plus the runtime options (strength, case level, case-first, numeric, ignore punctuation) |
| `Intl.Locale` (`maximize`/`minimize`, keywords) | `likely-subtags.json`, `bcp47-keywords.json`, `locale_keywords`, `parent_locale` |
| `Intl.getCanonicalLocales` / `supportedValuesOf` | `canonical_locale`; `numbering_systems` (nu), `calendar_preference` (ca), `windows_zones` / `time_zone_metazone` (tz), `currency_name` / `currency_symbol` (cu) |

## Proposals to watch (TC39 ECMA-402 index, retrieved 2027-01-01)

| Proposal | Stage | Relevance to rhoella |
|---|---|---|
| Keep trailing zeros in `Intl.NumberFormat` and `Intl.PluralRules` | 3 | The `NUMBER` builtin's fraction/significant-digit options and `plural_category` operand semantics (fixed for rhoella#462) |
| `eraDisplay` option for `Intl.DateTimeFormat` | 2 | Calendar era symbols (`calendar_symbols` `eras`) are already baked |
| More Currency Display Choices | 2 | `currencies/*` (names, standard/narrow symbols, pluralized patterns: `currency_name`, `currency_symbol`, `currency_pattern`) |
| Intl Unit Protocol | 2 | `units/*`, `unit_name` / `unit_pattern` / `unit_compound_pattern`, `unit_sequence` |
| Intl Sequence Units | 2 | Generalised unit-sequence formatting — `unit_sequence` (`unit` list patterns long/short/narrow) already exposes the CLDR data |
| Smart Unit Preferences in `Intl.NumberFormat` | 1 | `unit_preference` / `unit_preferences` (territory usage preferences, geq thresholds) |
| Intl LocaleMatcher | 1 | `language_matching` / `language_match_distance` (the CLDR languageMatch table) |
| `Intl.Segmenter` v2 | 1 | `segment` / `word_boundaries` / `sentence_boundaries` |
| `Intl.MessageFormat` / `Intl.MessageResource` | 1 | The full MessageFormat 2 implementation beside Fluent (see `messageformat2.md`, `mf2-migration.md`) |
| `Intl.ZonedDateTimeFormat` | 1 | `time_zones/*` (zone names, formats, metazones) |
| Stable Formatting | 1 | Structurally aligned: rhoella's sealed, pinned, SHA-256-verified data package gives stable output for a pinned CLDR release independent of the host's ICU |
| Default Behaviours for some Intl APIs | 1 | Watch |
| Intl Energy Units | 1 | `units/*` already carries the CLDR energy units (`energy-joule`, `energy-calorie`, `energy-electronvolt`, …) through `unit_name` / `unit_pattern` |
| `Intl.DateTimeFormat` Alignment With Other Standards | 1 | Watch (`date-formats/*`) |
| Intl Supported Time Zone Options | 1 | `windows_zone` / `windows_zones`, `time_zone_metazone` |

## Reproduce the trace

```sh
ruby -I reference/ruby -e '
  require "rhoella"
  Rhoella::Cldr.data_path = File.expand_path("vendor/cldr")
  p Rhoella.unit_pattern("duration-hour", count: 1, locale: "en", form: "short")
  p Rhoella.unit_sequence(["1 hr", "2 min", "3 sec"], locale: "en", form: "short")
  p Rhoella.duration_pattern("hms", "da")
'
```
