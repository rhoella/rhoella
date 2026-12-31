# Calendars, Date/Time Patterns, and Relative Date Vocabularies

`rhoella#75` (date/time format patterns), `rhoella#76` (relative dates),
`rhoella#77` (calendar quarters & eras), `rhoella#166` (interval formats),
`rhoella#169` (non-gregorian calendars), `rhoella#184` (time zone names),
`rhoella#190` (week data), `rhoella#196` (calendar preference and time data),
`rhoella#199` (day-period rules).
This document specifies the sealed CLDR temporal artifact families —
`calendars/`, `date-formats/`, `date-fields/`, `date-intervals/`,
`time-zones/`, `week-data.json`, `calendar-preferences.json`, `time-data.json`,
`day-period-rules.json` plus the global `time-zone-metazones.json` — their
exact JSON schemas, lookup and composition rules, canonical integer-offset
guards across native `i32` bindings, single-message loud error laws, cross-leg
signatures, and oracle gates.

## Boundary: temporal symbols and patterns, never clock formatting

Like the number boundary (`rhoella#36`), Rhoella owns **localized temporal
symbols and LDML patterns** — never wall-clock formatting, timezone math, or
date arithmetic:

- `calendar_symbols(locale, calendar: :gregorian)` returns the month,
  weekday, day-period, quarter, and era label tables of the seventeen baked
  CLDR calendars — gregorian plus the sixteen non-gregorian calendars
  (rhoella#169).
- `date_pattern(locale, kind:, format:)` and `date_skeleton(locale, skeleton)`
  return raw LDML pattern strings (`"MMMM d, y"`, `"h:mm:ss a z"`, `"{1}, {0}"`).
  Placeholders (`{1}` = date, `{0}` = time) and LDML format tokens stay the
  host's to interpret and fill.
- `date_field_name`, `relative_date`, and `relative_time_pattern` supply field
  names, exact offset relatives (`"yesterday"`, `"avant-hier"`), and
  plural-keyed relative-time templates (`"{0} days ago"`). `{0}` stays the
  host's (rendered by plurimath or the caller).
- `time_zone_name`, `time_zone_exemplar_city`, `metazone_name`,
  `time_zone_formats`, and `time_zone_metazone` supply the localized time zone
  vocabulary (`"America/New_York"` → `"Eastern Time"` /
  `"Eastern Standard Time"` / `"ET"`, the exemplar cities, and the format
  templates `"GMT{0}"` / `"{0} Time"` / `"{1} ({0})"`). The host computes the
  offset and picks the zone — rhoella owns the names and templates.
- `week_data(locale)` supplies the week vocabulary — `region`, `first_day`,
  `min_days`, `weekend_start`, `weekend_end`, `week_of_preference`
  (`"en"` → sun / 1 / sat–sun; `"en-GB"` → mon / 4; `"ar"` → sat, fri–sat).
  The host does the week-numbering arithmetic; rhoella owns the settings.
- **Exact byte fidelity for Unicode whitespace**: CLDR 49 uses `U+202F` (NARROW
  NO-BREAK SPACE) before the meridiem symbol in English time patterns
  (`"h:mm a"`, bytes `e2 80 af`). Loaders, serializers, and bindings MUST NOT
  normalize `U+202F` to ASCII `U+0020`.

---

## Part I: Calendar symbols (`data/calendars/<locale>.json`)

Baked offline by `tools/bake_cldr.rb` from `cldr-dates-full/main/<loc>/ca-gregorian.json`
(gregorian) and the eleven per-calendar `cldr-cal-*-full` packages (the
sixteen non-gregorian calendars, `rhoella#169`): **96 files (one per
`BAKE_LOCALES` entry), 1,959,237 bytes**. Every locale record carries all
seventeen calendar symbol tables.

### Artifact schema

```json
{
  "cldr_release": "49.0.0",
  "locale": "en-US",
  "inherited_from": "en",
  "gregorian": {
    "months": {
      "format": {
        "wide": {
          "1": "January", "2": "February", "3": "March", "4": "April",
          "5": "May", "6": "June", "7": "July", "8": "August",
          "9": "September", "10": "October", "11": "November", "12": "December"
        },
        "abbreviated": {
          "1": "Jan", "2": "Feb", "3": "Mar", "4": "Apr",
          "5": "May", "6": "Jun", "7": "Jul", "8": "Aug",
          "9": "Sep", "10": "Oct", "11": "Nov", "12": "Dec"
        }
      }
    },
    "days": {
      "format": {
        "wide": {
          "sun": "Sunday", "mon": "Monday", "tue": "Tuesday", "wed": "Wednesday",
          "thu": "Thursday", "fri": "Friday", "sat": "Saturday"
        },
        "abbreviated": {
          "sun": "Sun", "mon": "Mon", "tue": "Tue", "wed": "Wed",
          "thu": "Thu", "fri": "Fri", "sat": "Sat"
        }
      }
    },
    "dayPeriods": {
      "format": {
        "wide": {
          "midnight": "midnight", "am": "AM", "am-alt-variant": "am",
          "noon": "noon", "pm": "PM", "pm-alt-variant": "pm",
          "morning1": "in the morning", "afternoon1": "in the afternoon",
          "evening1": "in the evening", "night1": "at night"
        }
      }
    },
    "quarters": {
      "wide": {
        "1": "1st quarter", "2": "2nd quarter",
        "3": "3rd quarter", "4": "4th quarter"
      },
      "abbreviated": { "1": "Q1", "2": "Q2", "3": "Q3", "4": "Q4" }
    },
    "eras": {
      "wide":        { "0": "Before Christ", "1": "Anno Domini" },
      "abbreviated": { "0": "BC", "1": "AD" },
      "narrow":      { "0": "B", "1": "A" }
    }
  }
}
```

Structural invariants (normative):
- `months` and `days` retain the CLDR `"format"` context wrapper containing
  `"wide"` and `"abbreviated"` maps (`"1".."12"` for months,
  `"sun".."sat"` for days).
- `dayPeriods` retains `"format" -> "wide"` (carrying `am`, `pm`, `midnight`,
  `noon`, and flexible periods where CLDR defines them).
- `quarters` (added at 0.2.7, `rhoella#77`) unwraps CLDR's `"format"` context
  directly to `"wide"` and `"abbreviated"` keyed `"1".."4"`. (Regression note:
  `bake_cldr.rb` extracts `gregorian.dig("quarters", "format")&.slice("wide",
  "abbreviated")` — never double-dig `"format"`.)
- `eras` (added at 0.2.7, `rhoella#77`) maps `"wide"`, `"abbreviated"`, and
  `"narrow"` to **plain numeric keys `"0"` and `"1"` only** — CLDR's
  `"-alt-variant"` entries (`0-alt-variant`: BCE, `1-alt-variant`: CE) are
  stripped at bake time so consumers iterate exact two-element era maps.
  Locale values are never guessed: for example, French `"narrow"` era `"1"` is
  `"ap. J.-C."` (from CLDR 49), not `"A"`.

### The sixteen non-gregorian calendars (rhoella#169)

Each locale record carries all seventeen CLDR calendars. The bake reads
`cldr-cal-*-full` through the same `inherited_json` ladder as gregorian
(`CALENDAR_SOURCES` in `tools/bake_cldr.rb`); the values quoted below are the
CLDR 49 English (`en`) exemplars — every locale carries its own translations.

| calendar | CLDR source | months | eras |
|---|---|---|---|
| `gregorian` | `dates` `ca-gregorian.json` | 12 | `"0"`/`"1"` (BC/AD) |
| `buddhist` | `cal-buddhist` `ca-buddhist.json` | 12 (Gregorian names) | `"0"` (BE) |
| `chinese` | `cal-chinese` `ca-chinese.json` | 12 (`"1"` = "First Month"; zh 正月) | none — empty maps |
| `coptic` | `cal-coptic` `ca-coptic.json` | 13 (Tout … Nasie) | `"1"` (Anno Martyrum) |
| `dangi` | `cal-dangi` `ca-dangi.json` | 12 (`"1"` = "First Month") | none — empty maps |
| `ethiopic` | `cal-ethiopic` `ca-ethiopic.json` | 13 (Meskerem … Pagumen) | `"0"`/`"1"` (AA/AM) |
| `ethiopic-amete-alem` | `cal-ethiopic` `ca-ethiopic-amete-alem.json` | 13 (Meskerem … Pagumen) | `"0"`/`"1"` |
| `hebrew` | `cal-hebrew` `ca-hebrew.json` | 13 + `7-yeartype-leap` | `"0"` (AM) |
| `indian` | `cal-indian` `ca-indian.json` | 12 (Chaitra …) | `"0"` (Śaka) |
| `islamic` | `cal-islamic` `ca-islamic.json` | 12 (Muharram …) | `"0"`/`"1"` (Anno Hegirae / Before Hijrah) |
| `islamic-civil` | `cal-islamic` `ca-islamic-civil.json` | 12 (Muharram …) | `"0"`/`"1"` |
| `islamic-rgsa` | `cal-islamic` `ca-islamic-rgsa.json` | 12 (Muharram …) | `"0"`/`"1"` |
| `islamic-tbla` | `cal-islamic` `ca-islamic-tbla.json` | 12 (Muharram …) | `"0"`/`"1"` |
| `islamic-umalqura` | `cal-islamic` `ca-islamic-umalqura.json` | 12 (Muharram …) | `"0"`/`"1"` |
| `japanese` | `cal-japanese` `ca-japanese.json` | 12 (Gregorian names) | `"232"`–`"236"` (Meiji, Taishō, Shōwa, Heisei, Reiwa) |
| `persian` | `cal-persian` `ca-persian.json` | 12 (Farvardin …) | `"0"` (AP) |
| `roc` | `cal-roc` `ca-roc.json` | 12 (Gregorian names) | `"0"`/`"1"` (B.R.O.C. / Minguo) |

The non-gregorian tables are top-level keys of the SAME `calendars/<locale>.json`
record, in this fixed order after `gregorian`: `buddhist`, `chinese`, `coptic`,
`dangi`, `ethiopic`, `ethiopic-amete-alem`, `hebrew`, `indian`, `islamic`,
`islamic-civil`, `islamic-rgsa`, `islamic-tbla`, `islamic-umalqura`,
`japanese`, `persian`, `roc`; `inherited_from` stays last when present.
Compact excerpt from `en.json`:

```json
{
  "cldr_release": "49.0.0",
  "locale": "en",
  "gregorian": { "months": { "format": { "wide": { "1": "January" } } }, "days": {}, "dayPeriods": {}, "quarters": {}, "eras": {} },
  "buddhist": {
    "months": { "format": { "wide": { "1": "January" }, "abbreviated": { "1": "Jan" } } },
    "days": {}, "dayPeriods": {}, "quarters": { "wide": {}, "abbreviated": {} },
    "eras": { "wide": { "0": "BE" }, "abbreviated": { "0": "BE" }, "narrow": { "0": "BE" } }
  },
  "chinese": {
    "months": { "format": { "wide": { "1": "First Month" } } },
    "days": {}, "dayPeriods": {}, "quarters": {},
    "eras": { "wide": {}, "abbreviated": {}, "narrow": {} }
  },
  "hebrew": {
    "months": { "format": { "wide": { "1": "Tishri", "7": "Adar", "7-yeartype-leap": "Adar II", "13": "Elul" } } },
    "days": {}, "dayPeriods": {}, "quarters": {}, "eras": { "wide": { "0": "AM" } }
  },
  "japanese": {
    "eras": { "wide": { "232": "Meiji", "233": "Taishō", "234": "Shōwa", "235": "Heisei", "236": "Reiwa" } }
  },
  "roc": { "eras": { "wide": { "0": "B.R.O.C.", "1": "Minguo" } } }
}
```

Structural invariants (non-gregorian, normative):

- **Same shape as gregorian.** Every calendar carries the same five sub-tables
  — `months` (`format` → `wide`/`abbreviated`), `days` (`format` →
  `wide`/`abbreviated`), `dayPeriods` (`format` → `wide`), `quarters`
  (unwrapped `format`, `wide`/`abbreviated`), `eras` (`wide`/`abbreviated`/
  `narrow`). The bake runs the one `calendar_table` extraction for all
  seventeen calendars; no calendar gets a bespoke reader path.
- **Empty eras are still present.** CLDR defines no era table for `chinese`
  and `dangi`; those tables carry `"eras": {"wide": {}, "abbreviated": {},
  "narrow": {}}` — never omitted, so consumers read `table["eras"]`
  unconditionally.
- **Hebrew's leap-year month key is verbatim.** The month map carries CLDR's
  `"7-yeartype-leap"` beside `"7"` (en: `"7"` = "Adar", `"7-yeartype-leap"` =
  "Adar II") — the reader returns the map untouched; the caller selects by
  year type.
- **Japanese era keys are numeric.** `"232"`–`"236"` (en: Meiji, Taishō,
  Shōwa, Heisei, Reiwa; ja: 明治 … 令和) are kept verbatim.
- **Thirteen-month calendars keep `"13"`** — `coptic` ("Nasie"), `ethiopic`
  and `ethiopic-amete-alem` ("Pagumen"), `hebrew` ("Elul").
- **One inheritance head per locale.** A locale inherits every calendar from
  the same ladder ancestor as gregorian (`inherited_json`); the bake raises if
  any calendar would resolve to a different ancestor. All 96 `BAKE_LOCALES`
  carry all seventeen calendars.
- The whole record remains deep-frozen and seal-verified on every read.

### `calendar_symbols(locale, calendar: :gregorian)`

```ruby
CALENDARS = %w[gregorian buddhist chinese coptic dangi ethiopic
               ethiopic-amete-alem hebrew indian islamic islamic-civil
               islamic-rgsa islamic-tbla islamic-umalqura japanese
               persian roc].freeze

def calendar_symbols(locale, calendar: :gregorian)
  name = calendar.to_s
  unless CALENDARS.include?(name)
    raise CldrError, "unknown calendar #{name.inspect} (#{CALENDARS.join(', ')})"
  end

  key = resolve(locale, calendar_locales)
  return nil unless key

  load_artifact("calendars/#{key}.json")[name]
end
```

- `calendar` accepts a Symbol or String; the default `:gregorian` keeps the
  legacy call sites byte-identical (`calendar_symbols("en")`).
- Resolution is the same subtag ladder over the `calendars/` locale set
  (`"en-AU"` → `"en"`, `"zh-Hant-TW"` → `"zh-Hant"`, `"no"` → `nil`).
- Returns the deep-frozen calendar table, or `nil` on locale miss.
- **Unknown calendar name is loud** — `CldrError` with the exact message
  `unknown calendar "mayan" (gregorian, buddhist, chinese, coptic, dangi,
  ethiopic, ethiopic-amete-alem, hebrew, indian, islamic, islamic-civil,
  islamic-rgsa, islamic-tbla, islamic-umalqura, japanese, persian, roc)` —
  the same bytes from the native core.
- One artifact read serves any calendar: the seventeen tables live in the one
  per-locale record.

Cross-leg examples:

```ts
calendarSymbols("en", "hebrew")?.months?.format?.wide?.["1"]; // "Tishri"
calendarSymbols("en", "japanese")?.eras?.abbreviated?.["236"]; // "Reiwa"
calendarSymbols("en"); // the gregorian table (the default)
```

```python
calendar_symbols("en", "islamic")["months"]["format"]["wide"]["1"]  # "Muharram"
calendar_symbols("zh", "chinese")["months"]["format"]["wide"]["1"]  # "正月"
calendar_symbols("en", calendar="mayan")  # CldrError: unknown calendar "mayan" (...)
```

```rust
rhoella::calendar_symbols("en")?;                  // gregorian (default)
rhoella::calendar_symbols_in("en", "buddhist")?;   // Some(table)
rhoella::calendar_symbols_in("en", "mayan");       // Err(CldrError ...)
```

- Because the shared `cldr-oracle.json` calendar section deep-compares the
  gregorian `calendar_symbols` object across Ruby/Rust/TS/Python, the legacy
  oracles stay valid. The non-gregorian surface adds `calendar-oracle.json`
  (`tools/calendar_oracle.rb`): **1,836 cases** — 204 full-table rows (17
  calendars × the 12 CORE_LOCALES) and 1,632 month-1 probes (96 locales × 17
  calendars) — consumed by `rhoella-rs/tests/calendar.rs`,
  `rhoella-ts/test_calendar.ts`, and `rhoella-py/test_calendar.py`.

---

## Part II: Date and time format patterns (`data/date-formats/<locale>.json`)

Baked offline by `tools/bake_date_formats.rb` from
`cldr-dates-full/main/<loc>/ca-gregorian.json`: **97 files (96 locales +
`manifest.json`), 171,525 bytes**.

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "formats": {
    "date": {
      "full":   "EEEE, MMMM d, y",
      "long":   "MMMM d, y",
      "medium": "MMM d, y",
      "short":  "M/d/yy"
    },
    "time": {
      "full":   "h:mm:ss a zzzz",
      "long":   "h:mm:ss a z",
      "medium": "h:mm:ss a",
      "short":  "h:mm a"
    },
    "datetime": {
      "full":   "{1}, {0}",
      "long":   "{1}, {0}",
      "medium": "{1}, {0}",
      "short":  "{1}, {0}"
    }
  },
  "skeletons": {
    "d":      "d",
    "E":      "ccc",
    "hm":     "h:mm a",
    "Hm":     "HH:mm",
    "yM":     "M/y",
    "yMd":    "M/d/y",
    "yMMMd":  "MMM d, y",
    "yMMMM":  "MMMM y",
    "MMMMW-count-one":   "'week' W 'of' MMMM",
    "MMMMW-count-other": "'week' W 'of' MMMM"
  }
}
```

Closed validation sets:
- `DATE_KINDS = ["date", "time", "datetime"]`
- `DATE_WIDTHS = ["full", "long", "medium", "short"]`

### 1. `date_pattern(locale = "en-US", kind: "date", format: "long")`

Returns one of the 12 standard Gregorian format patterns.

1. Validate `kind.to_s` ∈ `DATE_KINDS`; else raise `CldrError`:
   `unknown date kind <inspect> (date, time, datetime)`.
2. Validate `format.to_s` ∈ `DATE_WIDTHS`; else raise `CldrError`:
   `unknown date format <inspect> (full, long, medium, short)`.
3. Resolve `locale` through the subtag ladder against `date_format_locales`.
   If `nil` → return `nil`.
4. Return `load_artifact("date-formats/#{key}.json").dig("formats", kind, format)`.

Validation precedes locale lookup: `date_pattern("xx", kind: "epoch")` raises
`CldrError`, never `nil`.

### 2. `date_skeleton(locale = "en-US", skeleton)`

Returns the CLDR `availableFormats` pattern matching `skeleton.to_s` verbatim
(e.g. `"yMd"` → `"M/d/y"` in `en-US`, `"y/M/d"` in `ja`, `"dd/MM/y"` in `fr`).

1. Resolve `locale` through the subtag ladder; if `nil` → return `nil`.
2. Look up `skeletons[skeleton.to_s]`. If absent → return `nil` (**lookup miss,
   not an error** — CLDR skeleton inventories vary slightly across locales and
   versions, and callers fall back to `date_pattern` or an alternate skeleton).

Subtag-ladder behavior note: `en-AU` is NOT a separately baked locale in
`date-formats/`; `"en-AU"` resolves to `"en"` (not `"en-US"`), which carries
CLDR's root English formats. Tests probing subtag fallback assert equality
against `"en"`, never hardcoded US overrides.

---

## Part III: Relative dates and date fields (`data/date-fields/<locale>.json`)

Baked offline by `tools/bake_date_fields.rb` from
`cldr-dates-full/main/<loc>/dateFields.json`: **97 files (96 locales +
`manifest.json`), 226,336 bytes**.

### Kept field inventory

CLDR's `dateFields.json` contains width variants (`day-short`, `day-narrow`),
timezone fields (`zone`), and weekday-specific entries (`sun`, `mon`, …). The
bake keeps **exactly the 9 canonical wide calendar/time fields**:

```ruby
DATE_FIELDS = %w[year quarter month week day weekday hour minute second].freeze
RELATIVE_DIRECTIONS = %w[future past].freeze
```

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "fields": {
    "year": {
      "displayName": "year",
      "relative": { "-1": "last year", "0": "this year", "1": "next year" },
      "relativeTime": {
        "future": { "one": "in {0} year", "other": "in {0} years" },
        "past":   { "one": "{0} year ago", "other": "{0} years ago" }
      }
    },
    "day": {
      "displayName": "day",
      "relative": { "-1": "yesterday", "0": "today", "1": "tomorrow" },
      "relativeTime": {
        "future": { "one": "in {0} day", "other": "in {0} days" },
        "past":   { "one": "{0} day ago", "other": "{0} days ago" }
      }
    },
    "weekday": {
      "displayName": "day of the week"
    },
    "hour": {
      "displayName": "hour",
      "relative": { "0": "this hour" },
      "relativeTime": {
        "future": { "one": "in {0} hour", "other": "in {0} hours" },
        "past":   { "one": "{0} hour ago", "other": "{0} hours ago" }
      }
    }
  }
}
```

Locale-extensive relatives: CLDR defines exact relatives to whatever offset
depth each language lexicalizes. For `"day"`:
- `en-US` carries `-1` (`"yesterday"`), `0` (`"today"`), `1` (`"tomorrow"`),
  and returns `nil` for `-2` / `2`.
- `fr` carries `-2` (`"avant-hier"`), `-1` (`"hier"`), `0` (`"aujourd’hui"`),
  `1` (`"demain"`), `2` (`"après-demain"`).
- `ja` carries `-2` (`"一昨日"`), `-1` (`"昨日"`), `0` (`"今日"`), `1`
  (`"明日"`), `2` (`"明後日"`).

### 1. `date_field_name(field, locale = "en-US")`

Returns `entry["displayName"]` (`"day"`, `"jour"`, `"月"`).
- Unknown `field` ∉ `DATE_FIELDS` → loud `CldrError`:
  `unknown date field <inspect> (year, quarter, month, week, day, weekday, hour, minute, second)`.
- Locale miss → `nil`.
- Missing `displayName` on a resolved field → loud `CldrError`:
  `no display name for field "<field>" (locale "<key>")`.

### 2. `relative_date(field, offset, locale = "en-US")`

Returns the exact lexical relative for `(field, offset)` or `nil` when the
locale has no exact word for that offset (lookup miss).

#### Normative canonical-offset guard (the `i32` native binding law)

In the Ruby reference, `(entry["relative"] || {})[offset.to_s]` performs an
exact string key lookup against canonical integer keys (`"-2"`, `"-1"`, `"0"`,
`"1"`, `"2"`). Native Rust/magnus/PyO3/napi bindings type `offset` as `i32`.
Naively calling `offset.to_i` in a dynamic wrapper would coerce `"01"` → `1`,
`"abc"` → `0` (`"today"`!), or `1.5` → `1` (`"tomorrow"`!) — diverging silently
from the reference's lookup-miss law.

Therefore, every dynamic-language wrapper routing to a typed `i32` native
binding MUST apply the canonical integer guard:

```ruby
# Ruby Native.relative_date wrapper:
def relative_date(field, offset, locale = "en-US")
  str = offset.to_s
  return nil unless str.match?(/\A-?(?:0|[1-9]\d*)\z/)

  invoke(:cldr, :relative_date, field.to_s, Integer(str, 10), locale.to_s)
end
```

Consequences:
- `relative_date("day", 0)` → `"today"`
- `relative_date("day", "-1")` → `"yesterday"`
- `relative_date("day", -2)` → `nil` (en-US) / `"avant-hier"` (fr)
- `relative_date("day", "01")` → `nil` (non-canonical leading zero)
- `relative_date("day", "abc")` → `nil` (never coerced to `0` → `"today"`)
- `relative_date("decade", 0)` → loud `CldrError` (field validation ALWAYS runs
  before offset lookup, even on non-canonical offsets when using the reference).

### 3. `relative_time_pattern(field, count:, locale: "en-US", direction: :future)`

Returns the plural-selected relative-time template (`"in {0} day"`,
`"{0} days ago"`, `"il y a {0} jours"`, `"{0} 週間後"`).

1. Validate `direction.to_s` ∈ `{"future", "past"}`; else raise `CldrError`:
   `unknown relative direction "<dir>" (future, past)`.
2. Validate `field` ∈ `DATE_FIELDS` and resolve `locale` (miss → `nil`).
3. Derive `category = count_category(count, locale)` (same dual-mode
   numeric-or-category resolver as units/currencies; unknown category → loud
   `CldrError`).
4. Look up `table = entry.dig("relativeTime", direction) || {}`.
5. Return `table[category] || table["other"]`; if absent, raise `CldrError`:
   `no "<category>" <direction> pattern for field "<field>" (locale "<key>")`.

#### Normative `weekday` single-message law

In CLDR 49, `"weekday"` is **name-only**: its JSON entry contains
`{"displayName": "day of the week"}` and NO `"relativeTime"` object. All four
legs MUST treat the absent `"relativeTime"` / direction map as an empty lookup
falling through to step 5 — producing the **single uniform message**:

```
no "one" future pattern for field "weekday" (locale "en-US")
```

Ports MUST NOT emit a separate `"no future patterns"` message branch.

## Exact error contract

| Condition | Result | Exact message |
|---|---|---|
| Unknown `kind` in `date_pattern` | `CldrError` | `unknown date kind "<k>" (date, time, datetime)` |
| Unknown `format` in `date_pattern` | `CldrError` | `unknown date format "<f>" (full, long, medium, short)` |
| Unknown `field` in date-field APIs | `CldrError` | `unknown date field "<f>" (year, quarter, month, week, day, weekday, hour, minute, second)` |
| Unknown `direction` in `relative_time_pattern` | `CldrError` | `unknown relative direction "<d>" (future, past)` |
| Unknown plural `count` category | `CldrError` | `unknown plural category "<c>"` |
| Missing relative-time pattern (incl. `weekday`) | `CldrError` | `no "<cat>" <dir> pattern for field "<f>" (locale "<k>")` |
| Unknown locale (any function) | `nil` / `None` / `null` | — |
| Unknown skeleton (`date_skeleton`) | `nil` / `None` / `null` | — |
| Absent relative offset (`relative_date`) | `nil` / `None` / `null` | — |

## Cross-leg API surface

| Surface | Ruby (`Rhoella` / `Rhoella::Cldr`) | Rust (`rhoella::cldr_data`) | TypeScript (`rhoella`) | Python (`rhoella`) |
|---|---|---|---|---|
| Calendar symbols | `calendar_symbols(locale, calendar: :gregorian)` | `calendar_symbols(locale)` (gregorian); `calendar_symbols_in(locale, calendar)` | `calendarSymbols(locale, calendar = "gregorian")` | `calendar_symbols(locale, calendar="gregorian")` |
| Standard pattern | `date_pattern(locale = "en-US", kind: "date", format: "long")` | `date_pattern(locale, kind, format) -> Result<Option<String>>` | `datePattern(locale?, kind?, format?)` | `date_pattern(locale="en-US", kind="date", format="long")` |
| Skeleton | `date_skeleton(locale = "en-US", skeleton)` | `date_skeleton(locale, skeleton) -> Result<Option<String>>` | `dateSkeleton(locale, skeleton)` | `date_skeleton(locale="en-US", skeleton="")` |
| Field name | `date_field_name(field, locale = "en-US")` | `date_field_name(field, locale) -> Result<Option<String>>` | `dateFieldName(field, locale?)` | `date_field_name(field, locale="en-US")` |
| Exact relative | `relative_date(field, offset, locale = "en-US")` | `relative_date(field, offset: i32, locale) -> Result<Option<String>>` | `relativeDate(field, offset, locale?)` | `relative_date(field, offset, locale="en-US")` |
| Relative-time pattern | `relative_time_pattern(field, count:, locale: "en-US", direction: :future)` | `relative_time_pattern(field, count, locale, direction) -> Result<Option<String>>` | `relativeTimePattern(field, count, locale?, direction?)` | `relative_time_pattern(field, count, locale="en-US", direction="future")` |

## Verification and oracle gates

1. **Calendar parity**: `cldr-oracle.json` (`calendar` section, refreshed via
   `tools/cldr_oracle_calendar_refresh.rb`) deep-compares the gregorian
   `calendar_symbols` including `quarters` and plain-key `eras` across Ruby,
   Rust, TS, and Python; the calendar oracle (`tools/calendar_oracle.rb`,
   `calendar-oracle.json`) pins the seventeen calendars — 204 full tables and
   1,632 month-1 probes — across the same four legs, with the unknown-calendar
   loudness and the locale-miss nil pinned in each leg's test suite.
2. **Date-formats oracle** (`tools/date_formats_oracle.rb`): verifies all 12
   `kind × format` cells plus skeleton lookups (including `U+202F` preservation
   and `en-AU` → `en` / `no` → `null`) in `rhoella-rs/tests/date_formats.rs`,
   `rhoella-ts/test_date_formats.ts`, and `rhoella-py/test_date_formats.py`.
3. **Date-fields oracle** (`tools/date_fields_oracle.rb`): **2,958 value cases**
   covering `date_field_name`, `relative_date` (offsets `-2..2`), and
   `relative_time_pattern` (both directions, numeric + category counts). The
   generator rescues `CldrError` on `weekday` and skips it; the single-message
   loud law for `weekday` is explicitly pinned by each leg's unit test suite.

---

## Part IV: Date interval formats (`data/date-intervals/<locale>.json`)

Baked offline by `tools/bake_date_intervals.rb` from `cldr-dates-full`'s
`dateTimeFormats.intervalFormats` at CLDR 49.0.0 (rhoella-cldr **v0.2.12**,
`rhoella/rhoella#166`): **97 files (96 locales + `manifest.json`)**.

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "fallback": "{0} – {1}",
  "ranges": { "mixed": "{0} – {1}", "non-numeric": "{0} – {1}", "numeric": "{0}–{1}" },
  "skeletons": {
    "yM":   { "y": "M/y – M/y", "M": "M/y – M/y" },
    "yMMMd": { "d": "MMM d – d, y", "M": "MMM d – MMM d, y", "y": "MMM d, y – MMM d, y" },
    "Hm":   { "H": "HH:mm – HH:mm", "m": "HH:mm – HH:mm" }
  }
}
```

Structural invariants (normative):

- Each `skeletons` entry maps a **greatest-difference component** (`"y"`, `"M"`,
  `"d"`, `"H"`, `"m"`, `"a"`, …) to the pattern for two datetimes differing most
  significantly in that component — verbatim CLDR bytes (en-US carries **U+2009
  THIN SPACE** around the en dash: `"MMM d – d, y"` is
  `MMM d\u{2009}–\u{2009}d, y`).
- `fallback` is the locale's `intervalFormatFallback` template (`"{0} – {1}"`;
  ja `"{0}～{1}"`); `ranges` is CLDR's `intervalFormatRanges` selection metadata.
- The `{0}`/`{1}` placeholders stay the host's to fill — rhoella owns the
  patterns, never the date arithmetic (the number-boundary law's sibling).

### 1. `date_interval_patterns(locale, skeleton)`

The skeleton's whole greatest-difference map (a frozen hash); `nil` for a
locale the package lacks (subtag ladder) or an unknown skeleton (lookup miss,
like `date_skeleton`).

### 2. `date_interval_pattern(locale, skeleton, greatest_difference)`

The composed pattern string: `patterns[greatest_difference]`, or the locale's
`fallback` when the skeleton lacks the component (ICU's composition law — the
fallback is the LOCALE's own template, never a cross-locale substitute); `nil`
when the locale prescribes no fallback.

### 3. `interval_format_fallback(locale)`

The locale's `intervalFormatFallback` template, or `nil`.

Worked composition (en-US, `yMMMd`, dates differing only in day-of-month):
the host computes greatest difference `"d"`, renders `{0}` as `"Jan 6"` and
`{1}` as the end-day `"9"` per the pattern's own shape, and composes
`"MMM d – d, y"` → `"Jan 6 – 9, 2026"`.

## Exact error contract

The interval family adds no loud surfaces: every miss is a quiet `nil` —
locateness (subtag ladder) and skeletonness are lookups; the fallback
composition degrades to the locale's own template, never another locale's.

## Cross-leg API surface (intervals)

| Surface | Ruby | Rust (`cldr_data`) | TypeScript | Python |
|---|---|---|---|---|
| Skeleton map | `date_interval_patterns(locale, skeleton)` | `date_interval_patterns(locale, skeleton) -> Result<Option<Value>>` | `dateIntervalPatterns(locale, skeleton)` | `date_interval_patterns(locale, skeleton)` |
| Composed pattern | `date_interval_pattern(locale, skeleton, greatest_difference)` | `date_interval_pattern(locale, skeleton, greatest_difference) -> Result<Option<String>>` | `dateIntervalPattern(locale, skeleton, greatestDifference?)` | `date_interval_pattern(locale, skeleton, greatest_difference=None)` |
| Fallback template | `interval_format_fallback(locale)` | `interval_format_fallback(locale) -> Result<Option<String>>` | `intervalFormatFallback(locale)` | `interval_format_fallback(locale)` |

## Verification (intervals)

- **Oracle**: `tools/date_intervals_oracle.rb` — **1,692 cases** (patterns maps,
  composed patterns across six difference components, fallback templates across
  the script set, subtag-ladder and unknown-skeleton nil rows), consumed as
  `date-intervals-oracle.json` by `rhoella-rs/tests/date_intervals.rs`,
  `rhoella-ts/test_date_intervals.ts`, and `rhoella-py/test_date_intervals.py`.
- **Fixture**: all three ports sync `tests|fixtures/cldr-data` all-from-tag at
  rhoella-cldr **v0.2.12**.

---

## Part V: Time zone names vocabulary (`data/time-zones/<locale>.json`)

Baked offline by `tools/bake_time_zones.rb` from CLDR 49 `cldr-dates-full`'s
`timeZoneNames.json` (96 locales) and `cldr-core/supplemental/metaZones.json`
(rhoella-cldr **v0.2.17**, `rhoella/rhoella#184`): **98 sealed artifacts** —
the 96 locale records, the family index `time-zones/manifest.json`, and the
global `time-zone-metazones.json`.

### Artifact schema

```json
{
  "cldr_release": "49.0.0",
  "locale": "en",
  "formats": {
    "hour_format": "+HH:mm;-HH:mm",
    "gmt_format": "GMT{0}",
    "gmt_unknown_format": "GMT+?",
    "dual_offset_format": "{0}/{1}",
    "region_format": "{0} Time",
    "region_format_daylight": "{0} Daylight Time",
    "region_format_standard": "{0} Standard Time",
    "fallback_format": "{1} ({0})"
  },
  "metazones": {
    "America_Eastern": {
      "long": {
        "generic": "Eastern Time",
        "standard": "Eastern Standard Time",
        "daylight": "Eastern Daylight Time"
      },
      "short": { "generic": "ET", "standard": "EST", "daylight": "EDT" }
    }
  },
  "zones": {
    "Etc/UTC": {
      "long": { "standard": "Coordinated Universal Time" },
      "short": { "standard": "UTC" }
    },
    "Etc/Unknown": { "exemplar_city": "Unknown Location" }
  }
}
```

The global mapping:

```json
{
  "cldr_release": "49.0.0",
  "metazones": {
    "America/New_York": "America_Eastern",
    "Europe/Berlin": "Europe_Central",
    "Africa/Abidjan": "GMT"
  }
}
```

Structural invariants (normative):

- **Formats** — the eight template keys above, from CLDR's `timeZoneNames`
  strings; the `-alt-utc` variants are dropped. `{0}`/`{1}` stay the host's
  to fill.
- **Metazones** — per metazone, `long`/`short` width maps over the three kinds
  `generic`/`standard`/`daylight`; only present widths/kinds are kept (CLDR's
  coverage is uneven: some metazones carry only `long.standard`; `bo` carries
  no metazone table and `mt` six of 155).
- **Zones** — the CLDR zone tree flattened to slash-joined zone ids
  (`America/Argentina/Rio_Gallegos`); each entry keeps `exemplar_city` and any
  explicit `long`/`short` names — CLDR 49 carries explicit zone names only for
  `Etc/UTC`. The `-alt-` keys are stripped. Zone counts vary per locale
  (74–420 entries) exactly as CLDR ships them.
- **The zone → metazone map** — the derived CURRENT mapping: for each zone in
  metaZones' `metazoneInfo`, the last `usesMetazone` entry when it is
  open-ended (no `_to` bound). 415 zones map; `Antarctica/Palmer`,
  `Asia/Amman`, `Asia/Damascus` and `Pacific/Bougainville` end their history
  and have no current metazone. The map is locale-independent.
- **inherited_from** records the ladder head when the locale resolved through
  a parent (en-US → en).

### 1. `time_zone_name(zone, locale = "en-US", width: "long", kind: "generic")`

The localized name for a time zone: the zone's own table name when the locale
carries one, else the name of the zone's current metazone (through
`time_zone_metazone`). `width` is `long`/`short`; `kind` is
`generic`/`standard`/`daylight` (a Symbol or String). `nil` for a zone,
locale, metazone, or width/kind cell the package lacks; an unknown width or
kind is a loud `CldrError`.

```ruby
Rhoella.time_zone_name("America/New_York", "en")            # "Eastern Time"
Rhoella.time_zone_name("America/New_York", "en", kind: :standard)  # "Eastern Standard Time"
Rhoella.time_zone_name("America/New_York", "en", width: "short", kind: "standard") # "EST"
Rhoella.time_zone_name("America/New_York", "ja")            # "米国東部時間"
Rhoella.time_zone_name("Etc/UTC", "en", kind: "standard")   # "Coordinated Universal Time"
Rhoella.time_zone_name("Etc/UTC", "en")                     # nil (no generic name; no metazone)
```

### 2. `time_zone_exemplar_city(zone, locale = "en-US")`

The locale's exemplar city from the zone table: `ja` `"America/New_York"` →
`"ニューヨーク"`, `zh` → `"纽约"`; `nil` when the locale's zone table has no
entry (e.g. `en` carries 98 zone entries and no `America/New_York` — the
English exemplar city derives from the zone id on the host side, as ICU does).

### 3. `metazone_name(metazone, locale = "en-US", width: "long", kind: "generic")`

The direct metazone lookup: `"America_Eastern"` → `"Eastern Time"`; `nil` for
an unknown metazone, locale, or width/kind cell; loud for an unknown width or
kind.

### 4. `time_zone_formats(locale = "en-US")`

The locale's eight format templates (a frozen hash), or `nil` for a locale the
package lacks (ja's `region_format` is `"{0}時間"`, `fallback_format`
`"{1}（{0}）"`).

### 5. `time_zone_metazone(zone)`

The current metazone of a zone from the global map: `"America/New_York"` →
`"America_Eastern"`; `nil` for a zone the package does not map (the four
history-ended zones, `Etc/UTC`, unknown ids).

### Exact error contract (time zones)

| Condition | Result | Exact message |
|---|---|---|
| Unknown width | `CldrError` | `unknown time zone width "<w>" (long, short)` |
| Unknown kind | `CldrError` | `unknown time zone kind "<k>" (generic, standard, daylight)` |
| Unknown zone / locale / metazone | `nil` / `None` / `null` | — |
| Missing width/kind cell (e.g. no short generic) | `nil` / `None` / `null` | — |

### Cross-leg API surface (time zones)

| Surface | Ruby | Rust (`cldr_data`) | TypeScript | Python |
|---|---|---|---|---|
| Zone name | `time_zone_name(zone, locale = "en-US", width: "long", kind: "generic")` | `time_zone_name(zone, locale, width, kind) -> Result<Option<String>>` | `timeZoneName(zone, locale?, width?, kind?)` | `time_zone_name(zone, locale="en-US", width="long", kind="generic")` |
| Exemplar city | `time_zone_exemplar_city(zone, locale = "en-US")` | `time_zone_exemplar_city(zone, locale) -> Result<Option<String>>` | `timeZoneExemplarCity(zone, locale?)` | `time_zone_exemplar_city(zone, locale="en-US")` |
| Metazone name | `metazone_name(metazone, locale = "en-US", width: "long", kind: "generic")` | `metazone_name(metazone, locale, width, kind) -> Result<Option<String>>` | `metazoneName(metazone, locale?, width?, kind?)` | `metazone_name(metazone, locale="en-US", width="long", kind="generic")` |
| Formats | `time_zone_formats(locale = "en-US")` | `time_zone_formats(locale) -> Result<Option<Value>>` | `timeZoneFormats(locale?)` | `time_zone_formats(locale="en-US")` |
| Zone metazone | `time_zone_metazone(zone)` | `time_zone_metazone(zone) -> Result<Option<String>>` | `timeZoneMetazone(zone)` | `time_zone_metazone(zone)` |

### Verification (time zones)

- **Oracle**: `tools/time_zones_oracle.rb` — **8,197 cases**: 421
  `zone_metazone` rows (every mapped zone + the unmapped edges), 96 `formats`
  records, 4,608 `zone_name` rows (96 locales × 8 zones × 2 widths × 3 kinds),
  768 `exemplar_city` rows, 2,304 `metazone_name` rows (96 locales × 4
  metazones × 2 widths × 3 kinds). Consumed as `time-zones-oracle.json` by
  `rhoella-rs/tests/time_zones.rs`, `rhoella-ts/test_time_zones.ts`, and
  `rhoella-py/test_time_zones.py`; the unknown width/kind loudness and the
  locale-miss nil are pinned in each leg's test suite.
- **Fixture**: all ports sync `tests|fixtures/cldr-data` all-from-tag at
  rhoella-cldr **v0.2.17**.

## Part VI: Week data vocabulary (`data/week-data.json`)

`rhoella#190`: the CLDR week vocabulary — when the week starts, the minimum
days in the first week, the weekend bounds and the week-designation preference
order — baked per locale from cldr-core supplemental `weekData.json` (with
`likelySubtags.json` at bake time for the region resolution).

### Artifact schema

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": {
      "cldr_release": "49.0.0", "locale": "en", "region": "US",
      "first_day": "sun", "min_days": 1,
      "weekend_start": "sat", "weekend_end": "sun",
      "week_of_preference": ["weekOfDate", "weekOfMonth"]
    },
    "en-GB": { "region": "GB", "first_day": "mon", "min_days": 4, … },
    "ar": { "region": "EG", "first_day": "sat",
            "weekend_start": "fri", "weekend_end": "sat",
            "week_of_preference": ["weekOfMonth"], … }
  } }
```

- `region` — the territory the locale resolves to: the explicit region subtag
  when present (`en-GB` → `GB`, `es-419` → `419`, `en-150` → `150`), else the
  likelySubtags region (`en` → `US`, `zh-Hant` → `TW`, `pt` → `BR`, `eo` →
  `001`), else `001`.
- `first_day`, `min_days`, `weekend_start`, `weekend_end` — the territory
  tables' value for that region, falling to the `001` default (mon / 1 / sat /
  sun). `min_days` is an integer (1–7); day codes are the
  `sun`/`mon`/`tue`/`wed`/`thu`/`fri`/`sat` keys the calendar symbol tables
  use. The CLDR `GB-alt-variant` alt key is dropped.
- `week_of_preference` — the ordered designation list (`weekOfYear`,
  `weekOfMonth`, `weekOfDate`, `weekOfInterval`) from the language-keyed
  table, through the subtag ladder (locale → language → `und`; `und` →
  `["weekOfYear"]`).
- 96 locales, 17,841 bytes at CLDR 49.0.0.

### `week_data(locale = "en-US")`

Returns the locale's resolved record through the locale's subtag ladder;
`nil` (None / null) for a locale the package lacks — the standard
locale-function fallback law.

| locale | region | first_day | min_days | weekend | week_of_preference |
|---|---|---|---|---|---|
| `en` | US | sun | 1 | sat–sun | weekOfDate, weekOfMonth |
| `en-GB` | GB | mon | 4 | sat–sun | weekOfDate, weekOfMonth |
| `en-IN` | IN | sun | 1 | sun–sun | weekOfDate, weekOfMonth |
| `ar` | EG | sat | 1 | fri–sat | weekOfMonth |
| `he` | IL | sun | 1 | fri–sat | weekOfDate, weekOfMonth, weekOfInterval |
| `fa` | IR | sat | 1 | fri–fri | weekOfMonth, weekOfInterval |
| `fr` | FR | mon | 4 | sat–sun | weekOfDate |
| `zh` | CN | mon | 1 | sat–sun | weekOfDate, weekOfMonth, weekOfInterval |
| `zh-Hant` | TW | sun | 1 | sat–sun | weekOfDate, weekOfMonth, weekOfInterval |
| `es-419` | 419 | mon | 1 | sat–sun | weekOfDate |
| `eo` | 001 | mon | 1 | sat–sun | weekOfYear |

### Cross-leg API surface (week data)

| Surface | Ruby | Rust (`cldr_data`) | TypeScript | Python |
|---|---|---|---|---|
| Week record | `week_data(locale = "en-US")` | `week_data(locale) -> Result<Option<Value>>` | `weekData(locale?)` | `week_data(locale="en-US")` |

### Verification (week data)

- **Oracle**: `tools/week_data_oracle.rb` — **105 cases**: 96 `week_data`
  records (one per baked locale), 7 `ladder` rows (`fr-FR` → `fr`,
  `zh-Hant-TW` → `zh-Hant`, …), 2 `unknown` rows (`xx`, `zz` → null).
  Consumed as `week-data-oracle.json` by `rhoella-rs/tests/week_data.rs`,
  `rhoella-ts/test_week_data.ts`, and `rhoella-py/test_week_data.py`.
- **Fixture**: all ports sync their cldr fixture all-from-tag at
  rhoella-cldr **v0.2.19**.

## Part VII: Supplemental calendar vocabulary (`data/calendar-preferences.json`, `data/time-data.json`)

`rhoella#196`: the remaining TR35 Supplemental Calendar Data after `weekData` —
the territory calendar preference order and the hour-cycle (time data)
preference.

### `calendar-preferences.json` — the ordered calendar list

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": ["gregorian"],
    "ja": ["gregorian", "japanese"],
    "th": ["buddhist", "gregorian"],
    "zh-Hant": ["gregorian", "roc", "chinese"],
    "fa": ["persian", "gregorian", "islamic", "islamic-civil", "islamic-tbla"]
  } }
```

- Per baked locale (96) the territory's ordered list of commonly used
  calendars. The territory resolves like `weekData`: the explicit region
  subtag (`en-GB` → `GB`, `es-419` → `419`), else the likelySubtags region
  (`ja` → `JP`, `zh-Hant` → `TW`, `hi` → `IN`), else `001`.
- Every name is one of the seventeen baked CLDR calendars (the bake
  validates); `001` → `["gregorian"]`.
- 2,497 bytes at CLDR 49.

### `time-data.json` — the hour-cycle preference

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": { "preferred": "h", "allowed": ["h", "hb", "H", "hB"] },
    "en-GB": { "preferred": "H", "allowed": ["H", "h", "hb", "hB"] },
    "ja": { "preferred": "H", "allowed": ["H", "K", "h"] },
    "fr-CA": { "preferred": "H", "allowed": ["H", "h", "hB"] },
    "es": { "preferred": "H", "allowed": ["H", "h", "hB", "hb"] } } }
```

- `preferred` is the hour cycle the `j` skeleton symbol selects (`H` or `h`
  in CLDR 49); `allowed` is the hour-cycle token list in preference order —
  the `C`/`c12`/`c24` selection order (`H h K hB hb` in CLDR 49; `preferred`
  need not be the first allowed token).
- Resolution: the locale-ID override first (`language-region` with the
  locale's effective region — `fr-CA`, `it-CH`, `en-001`, `hi-IN` …; TR35
  allows locale IDs in the `regions` attribute), then the region's entry,
  then `001` (`H`, `["H", "h"]`).
- 4,752 bytes at CLDR 49.

### Cross-leg API surface (supplemental calendar)

| Surface | Ruby | Rust (`cldr_data`) | TypeScript | Python |
|---|---|---|---|---|
| Calendar preference | `calendar_preference(locale = "en-US")` | `calendar_preference(locale) -> Result<Option<Value>>` | `calendarPreference(locale?)` | `calendar_preference(locale="en-US")` |
| Time data | `time_data(locale = "en-US")` | `time_data(locale) -> Result<Option<Value>>` | `timeData(locale?)` | `time_data(locale="en-US")` |

### Verification (supplemental calendar)

- **Oracle**: `tools/calendar_supplemental_oracle.rb` — **210 cases**: 96
  `calendar_preference` lists + 96 `time_data` records, 14 `ladder` rows
  (`ja-JP` → `ja`, `zh-Hant-TW` → `zh-Hant`, `fr-FR` → `fr`, `hi-IN` → `hi`, …)
  and 4 `unknown` rows (`xx`, `zz` → null). Consumed as
  `calendar-supplemental-oracle.json` by
  `rhoella-rs/tests/calendar_supplemental.rs`,
  `rhoella-ts/test_calendar_supplemental.ts`, and
  `rhoella-py/test_calendar_supplemental.py`.
- **Fixture**: all ports sync their cldr fixture all-from-tag at
  rhoella-cldr **v0.2.21**.

## Part VIII: Day-period rules (`data/day-period-rules.json`)

`rhoella#199`: the CLDR dayPeriodRuleSet — the per-locale rule tables that map
a time of day to a named day period ("10:00 at night"), from cldr-core
supplemental `dayPeriods.json`.

### Artifact schema

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": {
      "format": {
        "morning1": { "from": "00:00", "before": "12:00" },
        "afternoon1": { "from": "12:00", "before": "18:00" },
        "evening1": { "from": "18:00", "before": "21:00" },
        "night1": { "from": "21:00", "before": "24:00" },
        "noon": { "at": "12:00" }, "midnight": { "at": "00:00" }
      },
      "selection": { … }
    },
    "bg": { "format": { "night1": { "from": "22:00", "before": "04:00" }, … } } } }
```

- 89 CLDR locale keys (language-level; `hi-Latn`, `und`, `no` included).
- A rule is either a fixed point (`at`: `noon` 12:00, `midnight` 00:00) or the
  half-open interval `[from, before)`. `"before": "24:00"` is the end of the
  day; `from > before` is a midnight-spanning interval (`bg` night1
  `from: "22:00"`, `before: "04:00"`; `ja` night2 `from: "23:00"`,
  `before: "04:00"`).
- The bake validates the shapes and that the interval rules partition the
  24-hour day exactly (each minute covered once).
- The `format` and `selection` tables are the CLDR two kinds (TR35 calls the
  second the stand-alone type); `selection` mostly lacks the fixed `at`
  points (`gsw` keeps `midnight`).
- 43,498 bytes at CLDR 49.

### `day_period_rules(locale = "en-US")`

The `{"format" => {...}, "selection" => {...}}` record through the subtag
ladder (`en-GB` → `en`, `zh-Hant` → `zh`; `hi-Latn`, `no`, `und` are direct
keys). `nil` for a locale the package lacks (e.g. `be`, `bo`, `eo`, `ga`,
`mt`, `xh`, or an unknown locale).

### `day_period(time, locale = "en-US", type: :format)`

Maps a `"HH:MM"` 24-hour time (00:00–23:59) to its day-period name:

1. The locale's rule table via the ladder; with none (no rules for the
   locale, or an unknown locale) the TR35 fallback applies — `am` before
   12:00, `pm` from 12:00.
2. Otherwise the fixed `at` point first: `en` 12:00 → `noon`, 00:00 →
   `midnight`.
3. Then the covering interval (`from <= t < before`, wrap when from > before):
   `en` 12:01 → `afternoon1`, 21:00 → `night1`; `bg` 23:00 → `night1`.

`type` selects the format (default) or selection table (`en` 12:00 →
`afternoon1` in selection). Unknown type → `CldrError: unknown day period
rule type "<t>" (format, selection)`; malformed time → `CldrError: invalid
time "<t>" (HH:MM, 00:00-23:59)`.

### Cross-leg API surface (day periods)

| Surface | Ruby | Rust (`cldr_data`) | TypeScript | Python |
|---|---|---|---|---|
| Day-period rules | `day_period_rules(locale = "en-US")` | `day_period_rules(locale) -> Result<Option<Value>>` | `dayPeriodRules(locale?)` | `day_period_rules(locale="en-US")` |
| Day period | `day_period(time, locale = "en-US", type: :format)` | `day_period(time, locale, rule_type) -> Result<String>` | `dayPeriod(time, locale?, type?)` | `day_period(time, locale="en-US", type="format")` |

### Verification (day periods)

- **Oracle**: `tools/day_periods_oracle.rb` — **1,523 cases**: 96 baked-locale
  + 7 ladder + 2 unknown `rules` rows; the 96 baked locales × 14 times
  `day_period` format grid, 9 locales × 6 times selection rows, the ladder
  and the unknown-locale am/pm fallback. Consumed as
  `day-periods-oracle.json` by `rhoella-rs/tests/day_periods.rs`,
  `rhoella-ts/test_day_periods.ts`, and `rhoella-py/test_day_periods.py`.
- **Fixture**: all ports sync their cldr fixture all-from-tag at
  rhoella-cldr **v0.2.22**.

## Part IX: Windows time zone mapping (`data/windows-zones.json`)

`rhoella#224` — the CLDR Windows time zone mapping: one global artifact
(18,009 bytes at CLDR 49) baked by `tools/bake_windows_zones.rb` from
`cldr-core` supplemental `windowsZones.json` — the 142 Windows zone names
mapped to IANA time zone ids per territory:

```json
{ "cldr_release": "49.0.0",
  "zones": {
    "Eastern Standard Time": {
      "001": ["America/New_York"],
      "BS": ["America/Nassau"],
      "CA": ["America/Toronto", "America/Iqaluit"],
      "US": ["America/New_York", "America/Detroit", …]
    },
    "Alaskan Standard Time": {
      "001": ["America/Anchorage"],
      "US": ["America/Anchorage", "America/Juneau", "America/Metlakatla",
             "America/Nome", "America/Sitka", "America/Yakutat"]
    },
    … 142 zones … } }
```

- **`zones`** — 142 Windows zone records keyed by the Windows zone name
  (`Eastern Standard Time`, `Pacific Standard Time (Mexico)`, `UTC-11`,
  …). Each record maps a territory (`001` default — present on every
  zone; two-letter regions; `ZZ` unknown-region entries on 27 zones) to
  its array of IANA time zone ids. 505 territory entries in all; 43
  entries carry several ids (`Alaskan Standard Time` / `US` → six).
- Every one of the 445 IANA ids belongs to exactly one Windows zone
  name (the reverse is single-valued).

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.windows_zone("Eastern Standard Time")         # ["America/New_York"]
Rhoella.windows_zone("Eastern Standard Time", "CA")   # ["America/Toronto", "America/Iqaluit"]
Rhoella.windows_zone("Eastern Standard Time", "FR")   # ["America/New_York"] (001 default)
Rhoella.windows_zone("UTC-11", "ZZ")                  # ["Etc/GMT+11"]
Rhoella.windows_zone("Nope Standard Time")            # nil
Rhoella.windows_zones.size                            # 142
Rhoella.windows_zone_name("America/New_York")         # "Eastern Standard Time"
Rhoella.windows_zone_name("Nope/Zone")                # nil
```

- `windows_zone(windows_id, territory = "001")` — the IANA time zone
  ids for the territory; a territory the zone does not list falls to the
  `001` default; nil for an unknown Windows zone name.
- `windows_zones` — the whole 142-zone registry (zone → territory →
  ids).
- `windows_zone_name(iana_id)` — the reverse: the Windows zone name
  whose mapping includes the IANA id (unique); nil for an unknown id.

### Cross-leg API surface (Windows zones)

| Surface | Ruby | Rust (`cldr_data`) | TypeScript | Python |
|---|---|---|---|---|
| Windows zone | `windows_zone(windows_id, territory = "001")` | `windows_zone(windows_id, territory) -> Result<Option<Value>>` | `windowsZone(windowsId, territory?)` | `windows_zone(windows_id, territory="001")` |
| Windows zones | `windows_zones` | `windows_zones() -> Result<Value>` | `windowsZones()` | `windows_zones()` |
| Windows zone name | `windows_zone_name(iana_id)` | `windows_zone_name(iana_id) -> Result<Option<String>>` | `windowsZoneName(ianaId)` | `windows_zone_name(iana_id)` |

### Verification (Windows zones)

- **Oracle**: `tools/windows_zones_oracle.rb` — **1,102 cases**: the 142
  zone defaults, the 505 territory entries, 6 fallback probes, 2 unknown
  zone names, the 445 `windows_zone_name` ids and 2 unknown ids — plus
  the whole registry. Consumed as `windows-zones-oracle.json` by
  `rhoella-rs/tests/windows_zones.rs`,
  `rhoella-ts/test_windows_zones.ts`, and
  `rhoella-py/test_windows_zones.py`.
- **Fixture**: all ports sync their cldr fixture all-from-tag at
  rhoella-cldr **v0.2.30**.

## The Fluent `DATETIME` builtin (rhoella/rhoella#441)

`Functions::DEFAULT["DATETIME"]` is the Fluent default-function
`DATETIME()` implemented over the sealed data: the CLDR date-formats
patterns and availableFormats skeletons plus the calendar symbols,
day-period rules and time-zone formats. The engine is
`Rhoella::DateFormat.format_intl` (`reference/ruby/rhoella/date_format.rb`);
the contract every leg reproduces is pinned by the oracle
`testsuite/semantics/expected/fluent-functions.json` (`datetime`
family, 133 cases).

### Input

An ISO-8601 date (`YYYY-MM-DD`) or date-time
(`YYYY-MM-DDTHH:MM[:SS[.fff]][Z|±HH:MM]`). The instant is rendered in
UTC: an explicit offset converts the instant (`2026-12-30T23:30:00-05:00`
→ `2026-12-31T04:30:00Z`), a value without an offset is read as UTC,
fractional digits beyond milliseconds are ignored. Any other shape — a
free string, an invalid calendar date, an hour above 23, a space
separator, a timestamp number — raises `FunctionError` and renders the
`DATETIME()` fallback. The sealed package carries zone names and the
zone → metazone map, not transition rules, so UTC is the only
representable zone: `timeZone` accepts `"UTC"` / `"Etc/UTC"`; anything
else is a `FunctionError`.

### Options

Unknown option NAMES are ignored (Fluent's `values(opts, ALLOWED)`); an
invalid VALUE for a known option is a `FunctionError` (`DATETIME()`
fallback); a `locale:` the package lacks raises `CldrError` naming the
carried set.

| option | values | notes |
|---|---|---|
| `locale` | a baked locale | default `"en-US"`; calendar symbols, patterns and skeletons resolve through the subtag ladder |
| `dateStyle` / `timeStyle` | `full`, `long`, `medium`, `short` | the locale's CLDR date/time pattern for the style (`date-formats` artifacts); both together compose through the locale's datetime glue pattern for the **date** style (`{1}, {0}`; `{1}` date, `{0}` time) |
| `weekday` / `era` | `long`, `short`, `narrow` | era `narrow` is the calendar's `eras.narrow`; weekday `narrow` renders the abbreviated table (the package bakes no narrow weekday table) |
| `year` | `numeric`, `2-digit` | |
| `month` | `numeric`, `2-digit`, `long`, `short`, `narrow` | `narrow` aliases the abbreviated table (not baked); a numeric-width pattern field is kept as-is (ja/zh `y年M月d日` already carry the 月 literal) |
| `day` / `hour` / `minute` / `second` | `numeric`, `2-digit` | `2-digit` doubles the matched pattern's field; `numeric` keeps the pattern's width (Intl's rule: en `h:mm a` renders `3:04 PM`; de `HH:mm` renders `05:04`; `minute` alone has no skeleton → fallback) |
| `fractionalSecondDigits` | `1`, `2`, `3` | needs `second`; the fraction follows the seconds with the locale's decimal mark (`15:04:05,12` in de) |
| `dayPeriod` | `narrow`, `short`, `long` | needs `hour`; the flexible day period (pattern `B`) from day-period-rules.json's period name and the wide day-period table (`3 in the afternoon`, `12 noon`); where the locale's availableFormats has no `B` skeleton the am/pm skeleton is used (de `09 Uhr`) |
| `hour12` | `true`, `false` (also `1`, `0`) | overrides `hourCycle`; `false` picks the 24-hour skeleton family |
| `hourCycle` | `h11`, `h12`, `h23`, `h24` | the hour mapping: h11 0–11, h12 1–12, h23 0–23, h24 1–24 (`24:04` at midnight) |
| `timeZoneName` | `short`, `long`, `shortOffset`, `longOffset`, `shortGeneric`, `longGeneric` | needs a time component; the text follows the time (`3:04 PM UTC`, `15:04 Koordinierte Weltzeit`); `short`/`long` are Etc/UTC's standard names, `*Offset` the zero-offset `gmt_format` over `hour_format` (`GMT+0`, `GMT+00:00`), `*Generic` falls to the offset form (the package has no generic UTC name) |
| `timeZone` | `UTC`, `Etc/UTC` | allowed with styles and components; anything else → `FunctionError` |

`dateStyle` / `timeStyle` cannot combine with component options
(`FunctionError`). With no date or time option at all the shape is
Intl's default: year, month and day numeric (skeleton `yMd`).

### Component patterns (availableFormats skeletons)

The component options build a CLDR skeleton in canonical order
(`G y M E d B h/H m s`; numeric widths share one key — `yMd`, `hm`,
`Hm`, `hms`) and look it up in the locale's availableFormats: the
exact skeleton, then width-normalised variants (`MMMM`→`MMM`,
`EEEE`/`EEEEE`→`E`, `G`-runs→`G`), then the same with the day-period
`B` dropped, the locale first and en-US second. The matched pattern's
requested field widths are then applied (month/day/year/weekday/era
widths, hour `2-digit` doubling, `h`↔`H` through the skeleton letter).
A request mixing date and time components has no combined skeleton:
the date and time halves are looked up as their own skeletons and
joined through the locale's **medium** datetime glue pattern. A shape
the package cannot express (for example `minute` alone — no `m`
skeleton — or `dateStyle` combined with a component) raises
`FunctionError` (the `DATETIME()` fallback); the oracle pins those
fallback shapes.

### Oracle

`testsuite/semantics/expected/fluent-functions.json` (`datetime`
family, 133 cases): date/time styles per locale, component matrices,
ISO inputs (offsets, Z, invalid shapes), fractional seconds, day
periods, the six `timeZoneName` values, the split date+time component
shapes and the fallback rows.

## Not in scope

- Arbitrary caller-supplied LDML pattern rendering or non-UTC zone arithmetic:
  the MF2 `:date`/`:time`/`:datetime` functions and the Fluent `DATETIME`
  builtin render the sealed patterns/skeletons for UTC instants; time zone
  offset computation, DST rules and non-UTC zone selection stay with the host
  (the package returns names, not transitions). The interval date arithmetic
  itself is the host's (rhoella owns the patterns).
- Time zone offset computation, DST rules, or locale-specific zone selection:
  the host picks the zone and computes the offset; rhoella returns the
  localized names, exemplar cities and format templates.
- Week-numbering arithmetic (the first-week-of-year/month computation itself),
  and the locale-identifier overrides of the first day (`-u-fw`, `-u-rg`,
  `-u-sd`, `-u-ca` — TR35's First Day Overrides): `week_data` resolves plain
  locales only; the host numbers the weeks.
