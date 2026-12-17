# Measurement Units and Currency Vocabularies

`rhoella#72` (units vocabulary), `rhoella#74` (currency vocabulary),
`rhoella#36` (the number-boundary law), `rhoella#193` (currency fraction
metadata). This document specifies the sealed CLDR units and currencies
artifact schemas, the six lookup and pattern-selection functions, the
per-currency fraction metadata (`currency_fraction`), the dual-mode `count`
resolution contract, the CLDR currency symbol fallback chain, exact error
messages, cross-leg signatures, and oracle gates.

## Boundary: vocabulary only, never number rendering

Under the number-boundary ruling (`rhoella#36`, 2026-12-03), **plurimath** owns
rendering numeric values (digits, grouping, rounding, decimal signs) and
substituting them into placeholders. Rhoella owns **only** the localized
vocabulary and templates:

- Patterns return literal `{0}` (and `{1}` for binary compounds `per` / `times`)
  unsubstituted: `unit_pattern("length-kilometer", count: 5, locale: "en-US")`
  returns `"{0} kilometers"`, never `"5 kilometers"`.
- Currency patterns return `"{0} US dollars"`, never `"$5.00"` or `"5 US dollars"`.
- Numeric formatting patterns (`"¤#,##0.00"`) live in `number_format(locale)`
  (see `number-format.md`), not in the currency vocabulary.

## Dual-mode `count` resolution (shared contract)

`unit_pattern`, `unit_compound_pattern` (for counted compounds), and
`currency_pattern` share one count-to-plural-category resolver
(`count_category(count, locale)`):

```ruby
PLURAL_CATEGORIES = %w[zero one two few many other].freeze

def count_category(count, locale)
  name = count.to_s
  if count.is_a?(Symbol) || !name.match?(/\A-?\d+(?:\.\d+)?\z/)
    unless PLURAL_CATEGORIES.include?(name)
      raise CldrError, "unknown plural category #{count.inspect}"
    end
    return name
  end
  PluralRules.category(name, locale)
end
```

Two input domains are accepted without ambiguity:

1. **Numeric value** (`Integer`, `Float`, `Rational`, or decimal string matching
   `/\A-?\d+(?:\.\d+)?\z/` such as `1`, `"1.0"`, `"-2.5"`): resolved through
   `PluralRules.category(name, locale, :cardinal)`. Fractional precision is
   preserved when passed as a string (`"1.0"` yields `v = 1` → `"other"` in
   English, whereas `"1"` yields `i = 1, v = 0` → `"one"`).
2. **Pre-computed CLDR category** (`Symbol` or `String` in
   `{"zero", "one", "two", "few", "many", "other"}`): accepted directly, letting
   a host that already evaluated plurals (or formatted rounded digits in
   plurimath) avoid re-evaluating rules on the unrounded number.
3. **Anything else** (e.g. `"many-ish"`, `:dual`, `""`, `"NaN"`): loud
   `CldrError`: `unknown plural category <inspect>`.

When selecting from a `patterns` map for the derived `category`:

```ruby
patterns[category] || patterns["other"]
```

If neither `category` nor `"other"` exists in the artifact's `patterns` map, the
engine raises a loud `CldrError` — never returns `nil` silently for a known unit
or currency.

---

## Part I: Measurement units (`data/units/<locale>.json`)

Baked offline by `tools/bake_units.rb` from `cldr-units-full/main/<loc>/units.json`
at CLDR 49.0.0: **97 files (96 baked locales + `manifest.json`), 7,059,867 bytes**.

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "forms": {
    "long": {
      "length-kilometer": {
        "displayName": "kilometers",
        "patterns": {
          "one": "{0} kilometer",
          "other": "{0} kilometers"
        },
        "perUnitPattern": "{0} per kilometer"
      },
      "area-square-meter": {
        "displayName": "square meters",
        "patterns": {
          "one": "{0} square meter",
          "other": "{0} square meters"
        },
        "perUnitPattern": "{0} per square meter"
      }
    },
    "short": {
      "length-kilometer": {
        "displayName": "km",
        "patterns": { "one": "{0} km", "other": "{0} km" },
        "perUnitPattern": "{0}/km"
      }
    },
    "narrow": {
      "length-kilometer": {
        "displayName": "km",
        "patterns": { "one": "{0}km", "other": "{0}km" }
      }
    }
  },
  "compound": {
    "long": {
      "per": "{0} per {1}",
      "times": "{0}-{1}",
      "power2": "square {0}",
      "power2_counts": { "one": "square {0}", "other": "square {0}" },
      "power3": "cubic {0}",
      "power3_counts": { "one": "cubic {0}", "other": "cubic {0}" }
    },
    "short": {
      "per": "{0}/{1}",
      "times": "{0}⋅{1}",
      "power2": "{0}²",
      "power3": "{0}³"
    },
    "narrow": {
      "per": "{0}/{1}",
      "times": "{0}⋅{1}",
      "power2": "{0}²",
      "power3": "{0}³"
    }
  },
  "duration_patterns": {
    "hm": "h:mm",
    "hms": "h:mm:ss",
    "ms": "m:ss"
  },
  "coordinate_unit": {
    "long": {
      "displayName": "cardinal direction",
      "east": "{0} east",
      "north": "{0} north",
      "south": "{0} south",
      "west": "{0} west"
    },
    "short": {
      "displayName": "direction",
      "east": "{0} E",
      "north": "{0} N",
      "south": "{0} S",
      "west": "{0} W"
    },
    "narrow": {
      "displayName": "direction",
      "east": "{0}E",
      "north": "{0}N",
      "south": "{0}S",
      "west": "{0}W"
    }
  }
}
```

Schema invariants:
- **Unit identifiers** are canonical CLDR `<category>-<unit>` strings (e.g.
  `"length-meter"`, `"length-kilometer"`, `"mass-kilogram"`, `"temperature-celsius"`,
  `"duration-second"`, `"acceleration-meter-per-square-second"`).
- **Forms**: closed set `UNIT_FORMS = ["long", "short", "narrow"]`.
- **Compounds**: closed set `UNIT_COMPOUNDS = ["per", "times", "power2", "power3"]`.
- **Duration patterns** (`rhoella#168`): the closed
  `DURATION_TYPES = ["hm", "hms", "ms"]` each mapping to the locale's TR35
  `durationUnitPattern` (`"h:mm"`, `"h:mm:ss"`, `"m:ss"`); all 96 locales carry
  all three.
- **Coordinate units** (`rhoella#168`): per form, the `displayName`
  (`"cardinal direction"` / `"direction"`) and the closed
  `COORDINATE_DIRECTIONS = ["east", "north", "south", "west"]` as `{0}`
  templates (`"{0} east"`, `"東経{0}"`); all 96 locales carry all three forms.
- **Counted compounds**: `COUNTED_COMPOUNDS = ["power2", "power3"]`. Some
  inflected languages (e.g. Russian, French, German) inflect `"square {0}"` /
  `"cubic {0}"` by plural category; these live in `power2_counts` /
  `power3_counts` maps alongside the default `power2` / `power3` fallback.

### Unit lookup functions

#### 1. `unit_name(unit, locale: "en-US", form: "long")`

Returns the unit's `displayName` string (e.g. `"kilometers"`, `"km"`).

Resolution pipeline:
1. Validate `form.to_s` ∈ `{"long", "short", "narrow"}`; else raise `CldrError`:
   `unknown unit form <inspect> (long, short, narrow)`.
2. Resolve `locale` through the subtag ladder against `unit_locales`. If `nil`
   → return `nil` (lookup miss).
3. Load sealed `units/<key>.json` and look up `forms[form][unit.to_s]`. If
   absent → raise `CldrError`:
   `no unit "<unit>" in the package (form "<form>", locale "<key>")`.
4. Return `entry["displayName"]`.

#### 2. `unit_pattern(unit, count:, locale: "en-US", form: "long")`

Returns the plural-selected measurement pattern (`"{0} kilometer"`, `"{0} km"`).

1. Run `unit_entry(unit, locale, form)` (same validation + locale-miss `nil` +
   missing-unit loud error).
2. Derive `category = count_category(count, locale)`.
3. Return `entry["patterns"][category] || entry["patterns"]["other"]`, else
   raise `CldrError`:
   `no "<category>" pattern for unit "<unit>" (locale "<key>")`.

#### 3. `unit_compound_pattern(compound, count: nil, locale: "en-US", form: "long")`

Returns a compound composition template (`"{0} per {1}"`, `"{0}⋅{1}"`,
`"square {0}"`, `"{0}²"`).

1. Validate `compound.to_s` ∈ `{"per", "times", "power2", "power3"}`; else raise
   `CldrError`:
   `unknown unit compound <inspect> (per, times, power2, power3)`.
2. Validate `form` ∈ `{"long", "short", "narrow"}`.
3. If `count` is non-nil AND `compound` ∉ `{"power2", "power3"}` → raise
   `CldrError`:
   `unit compound "<name>" takes no count`.
4. Resolve `locale` through the subtag ladder; if `nil` → return `nil`.
5. Look up `compound[form]` table in `units/<key>.json`; if absent → raise
   `CldrError`:
   `no unit compound "<name>" in the package (form "<form>", locale "<key>")`.
6. If `count.nil?`: return `table[name]`.
7. Otherwise derive `category = count_category(count, locale)` and return:
   `table["#{name}_counts"]&.[](category) || table["#{name}_counts"]&.[]("other") || table[name]`.

#### 4. Composed-unit vocabulary (`rhoella#168`)

TR35 *Unit Sequences (Mixed Units)*: a mixed-unit sequence composes the
already-localized individual quantities with the locale's unit list pattern —
`<listPattern type="unit">` (long), `unit-short` (short), `unit-narrow`
(narrow). Those three tables live in `list-patterns.json` (see
`locale-surfaces.md`); the remaining per-locale templates come from
`units.json`.

- **`unit_sequence(items, locale: "en-US", form: "long")`** — joins
  already-localized quantity strings (`["1 h", "2 min", "3 s"]`) with the unit
  list pattern at the width `form` names: `long` → list style `standard` over
  the `unit` type, `short` → `unit-short`, `narrow` → `unit-narrow`. The
  `{0}`/`{1}` placeholders are the host's to fill: the host localizes each
  quantity (`unit_pattern` + plurimath) and passes the strings in. The list
  law holds: 0 items → `""`, 1 item → the item, a locale miss → the bare
  `", "` join, and a variant the locale lacks falls to the base `unit` type.
  An unknown form is a loud
  `CldrError`: `unknown unit form "<f>" (long, short, narrow)`.

  ```ruby
  Rhoella::Cldr.unit_sequence(["1 h", "2 min", "3 s"], locale: "de")
  # => "1 h, 2 min und 3 s"
  Rhoella::Cldr.unit_sequence(["1 m", "30 cm"], locale: "en-US", form: "short")
  # => "1 m, 30 cm"        (en unit-short 2: "{0}, {1}")
  ```

- **`duration_pattern(type, locale = "en-US")`** — the `durationUnit` pattern
  for a skeleton type: `"hm"` → `"h:mm"`, `"hms"` → `"h:mm:ss"`, `"ms"` →
  `"m:ss"` (the `h`/`m`/`s` field letters are the same LDML skeleton letters as
  `date_skeleton`; the host fills the digits). Unknown type is loud:
  `unknown duration type "<t>" (hm, hms, ms)`; locale miss → `nil`.

- **`coordinate_unit_name(locale = "en-US", form: "long")`** — the
  `coordinateUnit` display name (en long `"cardinal direction"` / short
  `"direction"`, ja `"方位"`).

- **`coordinate_unit_pattern(direction, locale = "en-US", form: "long")`** —
  the direction template: `east`/`north`/`south`/`west` → `"{0} east"` (en
  long), `"{0} E"` (en short), `"{0}E"` (en narrow), ja `"東経{0}"` long/short
  and `"{0}E"` narrow. The host composes the degree-minute-second sequence
  (`unit_sequence` over `angle-degree`/`angle-arc-minute`/`angle-arc-second`)
  and substitutes it for `{0}`. Unknown direction is loud:
  `unknown coordinate direction "<d>" (east, north, south, west)`; unknown
  form → the unit form error; locale miss → `nil`.

### Worked unit composition trace (plurimath integration)

Goal: localize `25 m/s²` in `en-US` (`short`) and `ru` (`long`).

1. **English short**:
   - `unit_pattern("length-meter", count: 25, locale: "en-US", form: "short")`
     → `"{0} m"`
   - `unit_name("duration-second", locale: "en-US", form: "short")` → `"s"`
   - `unit_compound_pattern("power2", locale: "en-US", form: "short")`
     → `"{0}²"` → host fills `"s"` → `"s²"`
   - `unit_compound_pattern("per", locale: "en-US", form: "short")`
     → `"{0}/{1}"` → host fills `"{0} m"` and `"s²"` → `"{0} m/s²"`
   - Plurimath formats `25` and fills `{0}` → `"25 m/s²"`.
2. **Russian long (`count: 2` → `few`)**:
   - `PluralRules.category("2", "ru")` → `"few"` (`n % 10 = 2..4 and n % 100 != 12..14`).
   - `unit_pattern("length-kilometer", count: 2, locale: "ru", form: "long")`
     → `"{0} километра"`.
   - `unit_pattern("length-kilometer", count: 5, locale: "ru", form: "long")`
     → `"{0} километров"` (`many`).

---

## Part II: Currencies (`data/currencies/<locale>.json`)

Baked offline by `tools/bake_currencies.rb` from
`cldr-numbers-full/main/<loc>/currencies.json` at CLDR 49.0.0: **97 files (96
locales + `manifest.json`), 3,406,235 bytes**.

### Artifact schema

```json
{
  "locale": "en-US",
  "inherited_from": "en",
  "currencies": {
    "USD": {
      "name": "US Dollar",
      "patterns": {
        "one": "{0} US dollar",
        "other": "{0} US dollars"
      },
      "symbol": "$",
      "narrow": "$"
    },
    "CAD": {
      "name": "Canadian Dollar",
      "patterns": {
        "one": "{0} Canadian dollar",
        "other": "{0} Canadian dollars"
      },
      "symbol": "CA$",
      "narrow": "$"
    },
    "EUR": {
      "name": "Euro",
      "patterns": { "one": "{0} euro", "other": "{0} euros" },
      "symbol": "€",
      "narrow": "€"
    },
    "TRY": {
      "name": "Turkish Lira",
      "patterns": { "one": "{0} Turkish lira", "other": "{0} Turkish liras" },
      "narrow": "₺"
    },
    "ADP": {
      "name": "Andorran Peseta",
      "patterns": { "one": "{0} Andorran peseta", "other": "{0} Andorran pesetas" }
    }
  }
}
```

Key design notes:
- Currency codes are uppercase 3-letter **ISO 4217** strings (`"USD"`, `"EUR"`,
  `"JPY"`, `"TRY"`, `"RUB"`, historical codes like `"ADP"`). Lookup is exact
  (case-sensitive): `"usd"` is a missing currency and raises `CldrError`.
- `symbol` (standard symbol) and `narrow` (narrow symbol) are BOTH optional on
  the JSON record because CLDR omits them when identical to the ISO code or
  unassigned (notably `TRY` and `RUB` dropped their standard `symbol` in CLDR
  49 while keeping `narrow`).
- `patterns` are pre-composed as `"{0} <displayName-count-X>"` at bake time so
  consumers get the exact same `{0}` contract as `unit_pattern`.

### Currency lookup functions

Closed form set: `CURRENCY_FORMS = ["standard", "narrow"]`.

#### 1. `currency_name(code, locale: "en-US")`

Returns the standalone display name (`"US Dollar"`, `"dollar des États-Unis"`).
- Locale miss → `nil`.
- Unknown currency code in a present locale → loud `CldrError`:
  `no currency "<code>" in the package (locale "<key>")`.

#### 2. `currency_symbol(code, locale: "en-US", form: "standard")`

Returns the localized currency symbol applying **CLDR's normative 3-step
fallback chain** (matching ICU):

```ruby
form = currency_form(form) # validates "standard" | "narrow"
entry = currency_entry(code, locale)
return nil unless entry

symbol = form == "narrow" ? (entry["narrow"] || entry["symbol"]) : entry["symbol"]
symbol || code.to_s
```

Fallback truth table:

| `form` | `entry["narrow"]` | `entry["symbol"]` | Result | Real CLDR 49 example (`en-US`) |
|---|---|---|---|---|
| `"standard"` | any | present | `entry["symbol"]` | `CAD` → `"CA$"`, `USD` → `"$"` |
| `"standard"` | any | absent | `code` (ISO 4217) | `TRY` → `"TRY"`, `ADP` → `"ADP"` |
| `"narrow"` | present | any | `entry["narrow"]` | `CAD` → `"$"`, `TRY` → `"₺"` |
| `"narrow"` | absent | present | `entry["symbol"]` | `AED` → `"AED"` |
| `"narrow"` | absent | absent | `code` (ISO 4217) | `ADP` → `"ADP"` |

An invalid `form` (anything outside `"standard"` / `"narrow"`) raises
`CldrError`: `unknown currency form <inspect> (standard, narrow)` BEFORE locale
resolution (validation precedes lookup across all four legs).

#### 3. `currency_pattern(code, count:, locale: "en-US")`

Returns the plural-selected currency amount pattern (`"{0} US dollar"`,
`"{0} euros"`).

1. Look up `currency_entry(code, locale)` (locale miss → `nil`; missing code →
   loud `CldrError`).
2. Derive `category = count_category(count, locale)` (same dual-mode
   number-or-category resolver).
3. Return `entry["patterns"][category] || entry["patterns"]["other"]`, else
   raise `CldrError`:
   `no "<category>" pattern for currency "<code>" (locale "<key>")`.

## Part III: Currency fraction metadata (`data/currency-fractions.json`)

`rhoella#193`, TR35 Part 3 (Numbers) — Supplemental Currency Data: Currency
Fraction Digits and Rounding. A global artifact (5,062 bytes at CLDR 49):

```json
{ "cldr_release": "49.0.0",
  "default": { "digits": 2, "rounding": 0, "cash_digits": 2, "cash_rounding": 0 },
  "fractions": {
    "ADP": { "digits": 0, "rounding": 0, "cash_digits": 0, "cash_rounding": 0 },
    "CAD": { "digits": 2, "rounding": 0, "cash_digits": 2, "cash_rounding": 5 },
    "DKK": { "digits": 2, "rounding": 0, "cash_digits": 2, "cash_rounding": 50 },
    "HUF": { "digits": 0, "rounding": 0, "cash_digits": 0, "cash_rounding": 5 },
    "JPY": { "digits": 0, "rounding": 0, "cash_digits": 0, "cash_rounding": 0 },
    "MRU": { "digits": 2, "rounding": 0, "cash_digits": 2, "cash_rounding": 20 },
    … } }
```

- 75 listed ISO-4217 codes, sorted; the `DEFAULT` entry is the top-level
  `default` record, not a key of `fractions`.
- The bake applies TR35's defaults: `digits` (the decimal-digit count, 0–4)
  and `rounding` (the rounding increment in units of 10^-digits, 0) come from
  the `fractions` entry; `cash_digits` falls to `digits` and `cash_rounding`
  to `rounding` when `_cashDigits` / `_cashRounding` are absent.
- `cash_rounding` values in CLDR 49: 0, 5, 20 (MRU), 50 (DKK).

### `currency_fraction(code)`

```ruby
Rhoella.currency_fraction("JPY")  # { "digits" => 0, "rounding" => 0, "cash_digits" => 0, "cash_rounding" => 0 }
Rhoella.currency_fraction("CAD")  # { "digits" => 2, "rounding" => 0, "cash_digits" => 2, "cash_rounding" => 5 }
Rhoella.currency_fraction("USD")  # the default record — USD is not in the fractions list
```

Returns the resolved fraction record — `digits`, `rounding`, `cash_digits`,
`cash_rounding` — for a currency code. A code the table does not list falls to
the `default` record (TR35: a currency absent from the fractions list takes
the defaults); the lookup is exact and case-sensitive (`usd` → the default
record). Never `nil` — the function has no miss tier.

### Verification (currency fractions)

- **Oracle**: `tools/currency_fractions_oracle.rb` — **82 cases**: the 75
  listed codes plus seven unlisted probes (`USD EUR GBP USN ZZZ DEFAULT usd`).
  Consumed as `currency-fractions-oracle.json` by
  `rhoella-rs/tests/currency_fractions.rs`,
  `rhoella-ts/test_currency_fractions.ts`, and
  `rhoella-py/test_currency_fractions.py`.
- **Fixture**: all ports sync their cldr fixture all-from-tag at
  rhoella-cldr **v0.2.20**.

## Part IV: Unit preferences (`data/unit-preferences.json`)

`rhoella#202` — the CLDR supplemental `unitPreferenceData`: for each
territory the ranked list of preferred units when displaying a quantity of a
given category and usage (TR35 unit preferences). A global artifact
(226,717 bytes at CLDR 49): 96 baked locales, 15 categories, 41
category-usage pairs — every locale carries the full table, resolved to its
territory record.

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": {
      "length": {
        "default": [ { "unit": "mile" }, { "unit": "foot" }, { "unit": "inch" } ],
        "road": [ { "unit": "mile", "geq": 0.5 }, { "unit": "foot", "geq": 100.0 },
                  { "unit": "foot", "geq": 10.0 }, { "unit": "foot" } ],
        "person-height": [ { "unit": "foot-and-inch", "geq": 3.0 }, { "unit": "inch" } ] },
      "temperature": { "default": [ { "unit": "fahrenheit" } ],
                       "weather": [ { "unit": "fahrenheit" } ] },
      … } } }
```

- **Categories (15)**: `area concentration consumption duration energy force
  length mass mass-density power pressure speed temperature volume
  year-duration`.
- **Category-usage pairs (41)**: `area` → default, floor, geograph, land;
  `concentration` → blood-glucose, default; `consumption` → default,
  vehicle-fuel; `duration` → default, media; `energy` → default, food;
  `force` → default; `length` → default, focal-length, person, person-height,
  rainfall, road, snowfall, vehicle, visiblty; `mass` → default, person;
  `mass-density` → default; `power` → default, engine; `pressure` → baromtrc,
  default; `speed` → default, rainfall, snowfall, wind; `temperature` →
  default, weather; `volume` → default, fluid, oil, vehicle; `year-duration`
  → default, person-age.
- **Rank list**: ordered largest first; each entry is `{"unit": ...}` and
  carries `"geq": <number>` when CLDR gives a threshold — the entry applies
  when the quantity is at least `geq` of the previous unit. The final entry
  has no `geq`. Numbers are JSON floats where CLDR gives decimals
  (`0.5`, `0.9`, `2.5`, `300.0`).
- **Territory resolution** mirrors weekData: the explicit region subtag of
  the locale, else the likelySubtags region, else `001`; the usage table's
  entry for that region, falling to its `001` default when the region has no
  entry. The locale lookup is the usual subtag ladder (`fr-FR` → `fr`,
  `zh-Hant-TW` → `zh-Hant`, `sr-Latn-RS` → `sr`, `en-GB-x` → `en-GB`).

### `unit_preferences(locale = "en-US")`

```ruby
Rhoella.unit_preferences("en")["length"]["default"]
# => [{"unit"=>"mile"}, {"unit"=>"foot"}, {"unit"=>"inch"}]
Rhoella.unit_preferences("en-GB")["length"]["road"]
# => [{"unit"=>"mile", "geq"=>0.5}, {"unit"=>"yard", "geq"=>100.0}, ...]
Rhoella.unit_preferences("en-001")["length"]["default"]
# => [{"unit"=>"kilometer"}, {"unit"=>"meter"}, {"unit"=>"centimeter"}]
Rhoella.unit_preferences("xx")  # nil
```

Returns the locale's territory-resolved record — `category => usage => rank
list` — or `nil` for an unknown locale (the subtag ladder miss).

### `unit_preference(category, locale = "en-US", usage: "default")`

```ruby
Rhoella.unit_preference("length", "en")
# => [{"unit"=>"mile"}, {"unit"=>"foot"}, {"unit"=>"inch"}]
Rhoella.unit_preference("length", "en", usage: "road")
# => [{"unit"=>"mile", "geq"=>0.5}, {"unit"=>"foot", "geq"=>100.0}, ...]
Rhoella.unit_preference("area", "en", usage: "land")       # => [{"unit"=>"acre"}]
Rhoella.unit_preference("volume", "en", usage: "fluid").map { |e| e["unit"] }
# => ["gallon", "quart", "pint", "cup", "fluid-ounce", "tablespoon", "teaspoon"]
Rhoella.unit_preference("length", "xx")                    # nil
```

Returns the ranked list for a category and usage; `nil` for an unknown
locale.

- **Usage fallback (TR35)**: a usage name the record does not carry is
  truncated at its last dash until a known usage or `default`:
  `land-agriculture-grain` → `land-agriculture` → `land`;
  `person-height-imperial` → `person-height`; `unknown-usage-name` →
  `unknown-usage` → `unknown` → `default`.
- **Unknown category is loud** before locale resolution:
  `unknown unit category "bogus" (area, concentration, consumption, duration,
  energy, force, length, mass, mass-density, power, pressure, speed,
  temperature, volume, year-duration)`.

### Verification (unit preferences)

- **Oracle**: `tools/unit_preferences_oracle.rb` — **3,972 cases**: 18
  `unit_preferences` records (10 record locales, six ladder locales, two
  unknown), the 96-locale × 41-pair `unit_preference` grid (3,936), ten
  fallback probes, six ladder rows and two unknown-locale rows. Consumed as
  `unit-preferences-oracle.json` by `rhoella-rs/tests/unit_preferences.rs`,
  `rhoella-ts/test_unit_preferences.ts`, and
  `rhoella-py/test_unit_preferences.py`.
- **Fixture**: all ports sync their cldr fixture all-from-tag at
  rhoella-cldr **v0.2.23**.

## Part V: Measurement system and paper size (`data/measurement-data.json`)

`rhoella#212` — the CLDR supplemental `measurementData`: for each
territory the measurement system (`metric`, `US`, `UK`), the
temperature-category override and the standard paper size. Per baked
locale (96) the territory-resolved record (13,400 bytes at CLDR 49):

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "en": { "cldr_release": "49.0.0", "locale": "en", "region": "US",
            "measurement_system": "US", "temperature_system": "US",
            "paper_size": "US-Letter" },
    … } }
```

- **`measurement_system`** — the region's measurementSystem: the table
  carries `001` metric, `GB` UK, `LR` US, `MM` UK, `US` US; every other
  region falls to the `001` `metric` default.
- **`temperature_system`** — the temperature-category override
  (`measurementSystem-category-temperature`: BS/BZ/KY/PR/PW US; LR/MM
  metric) when the region has one, else the general `measurement_system`
  (`my` → MM: `UK` overall, `metric` for temperature).
- **`paper_size`** — the region's paperSize: `001` A4, the US-Letter
  territories (US, CA, MX, CO, PH, …).
- **Region resolution** mirrors weekData: explicit region subtag →
  likelySubtags region → `001`.

### `measurement_data(locale = "en-US")`

```ruby
Rhoella.measurement_data("en")["measurement_system"]     # "US"
Rhoella.measurement_data("en-GB")["measurement_system"]  # "UK"
Rhoella.measurement_data("en-001")["measurement_system"] # "metric"
Rhoella.measurement_data("en-CA")["paper_size"]          # "US-Letter"
Rhoella.measurement_data("my").slice("region", "measurement_system", "temperature_system")
# => {"region" => "MM", "measurement_system" => "UK", "temperature_system" => "metric"}
Rhoella.measurement_data("xx")                           # nil
```

Returns the locale's resolved record — `region`, `measurement_system`,
`temperature_system`, `paper_size` — through the subtag ladder; `nil`
for an unknown locale.

**Oracle**: `tools/measurement_data_oracle.rb` — **105 cases**: the 96
baked-locale records, seven ladder rows (`fr-FR`, `es-ES`, `de-DE`,
`pt-BR`, `zh-Hant-TW`, `en-GB-x`, `sr-Latn-RS`) and two unknown-locale
rows. Consumed as `measurement-data-oracle.json` by
`rhoella-rs/tests/measurement_data.rs`,
`rhoella-ts/test_measurement_data.ts`, and
`rhoella-py/test_measurement_data.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.26**.

## Validation order and error contract

Every leg MUST validate closed-set arguments BEFORE locale resolution, so an
invalid `form`, `compound`, or counted-compound call is always loud even when
`locale` is `"xx"`:

| Condition | Result | Exact message pattern |
|---|---|---|
| Unknown unit `form` | `CldrError` | `unknown unit form "<f>" (long, short, narrow)` |
| Unknown unit `compound` | `CldrError` | `unknown unit compound "<c>" (per, times, power2, power3)` |
| `count` passed to `per`/`times` | `CldrError` | `unit compound "<c>" takes no count` |
| Unknown duration type | `CldrError` | `unknown duration type "<t>" (hm, hms, ms)` |
| Unknown coordinate direction | `CldrError` | `unknown coordinate direction "<d>" (east, north, south, west)` |
| Unknown currency `form` | `CldrError` | `unknown currency form "<f>" (standard, narrow)` |
| Unknown unit preference category | `CldrError` | `unknown unit category "<c>" (area, concentration, consumption, duration, energy, force, length, mass, mass-density, power, pressure, speed, temperature, volume, year-duration)` |
| Unknown locale (subtag ladder miss) | `nil` / `None` / `null` | — |
| Missing unit in resolved locale | `CldrError` | `no unit "<u>" in the package (form "<f>", locale "<k>")` |
| Missing currency in resolved locale | `CldrError` | `no currency "<code>" in the package (locale "<k>")` |
| Invalid plural category name | `CldrError` | `unknown plural category "<cat>"` |
| Missing pattern for category & `other` | `CldrError` | `no "<cat>" pattern for unit/currency "<id>" (locale "<k>")` |

## Cross-leg API surface

| Surface | Ruby (`Rhoella` / `Rhoella::Cldr`) | Rust (`rhoella::cldr_data`) | TypeScript (`rhoella`) | Python (`rhoella`) |
|---|---|---|---|---|
| Unit name | `unit_name(unit, locale: "en-US", form: "long")` | `unit_name(unit, locale, form) -> Result<Option<String>>` | `unitName(unit, locale?, form?)` → `string \| null` | `unit_name(unit, locale="en-US", form="long")` → `str \| None` |
| Unit pattern | `unit_pattern(unit, count:, locale: "en-US", form: "long")` | `unit_pattern(unit, count, locale, form)` | `unitPattern(unit, count, locale?, form?)` | `unit_pattern(unit, count, locale="en-US", form="long")` |
| Unit compound | `unit_compound_pattern(compound, count: nil, locale: "en-US", form: "long")` | `unit_compound_pattern(compound, count: Option<&str>, locale, form)` | `unitCompoundPattern(compound, count?, locale?, form?)` | `unit_compound_pattern(compound, count=None, locale="en-US", form="long")` |
| Unit sequence | `unit_sequence(items, locale: "en-US", form: "long")` | `unit_sequence(items: &[&str], locale, form) -> Result<String>` | `unitSequence(items, locale?, form?)` | `unit_sequence(items, locale="en-US", form="long")` |
| Duration pattern | `duration_pattern(type, locale = "en-US")` | `duration_pattern(kind, locale) -> Result<Option<String>>` | `durationPattern(type, locale?)` | `duration_pattern(type, locale="en-US")` |
| Coordinate unit name | `coordinate_unit_name(locale = "en-US", form: "long")` | `coordinate_unit_name(locale, form)` | `coordinateUnitName(locale?, form?)` | `coordinate_unit_name(locale="en-US", form="long")` |
| Coordinate unit pattern | `coordinate_unit_pattern(direction, locale = "en-US", form: "long")` | `coordinate_unit_pattern(direction, locale, form)` | `coordinateUnitPattern(direction, locale?, form?)` | `coordinate_unit_pattern(direction, locale="en-US", form="long")` |
| Currency name | `currency_name(code, locale = "en-US")` | `currency_name(code, locale)` | `currencyName(code, locale?)` | `currency_name(code, locale="en-US")` |
| Currency symbol | `currency_symbol(code, locale = "en-US", form: "standard")` | `currency_symbol(code, locale, form)` | `currencySymbol(code, locale?, form?)` | `currency_symbol(code, locale="en-US", form="standard")` |
| Currency pattern | `currency_pattern(code, count:, locale: "en-US")` | `currency_pattern(code, count, locale)` | `currencyPattern(code, count, locale?)` | `currency_pattern(code, count, locale="en-US")` |
| Currency fraction | `currency_fraction(code)` | `currency_fraction(code) -> Result<Value>` | `currencyFraction(code)` | `currency_fraction(code)` |
| Unit preferences record | `unit_preferences(locale = "en-US")` | `unit_preferences(locale) -> Result<Option<Value>>` | `unitPreferences(locale?)` | `unit_preferences(locale="en-US")` |
| Unit preference list | `unit_preference(category, locale = "en-US", usage: "default")` | `unit_preference(category, locale, usage) -> Result<Option<Value>>` | `unitPreference(category, locale?, usage?)` | `unit_preference(category, locale="en-US", usage="default")` |
| Measurement data | `measurement_data(locale = "en-US")` | `measurement_data(locale) -> Result<Option<Value>>` | `measurementData(locale?)` | `measurement_data(locale="en-US")` |

**TypeScript napi routing invariant (`src/native-methods.ts`):** Every host
export above is listed in `NATIVE_CLDR_METHODS` mapping JS names (`unitName`,
`currencySymbol`, etc.) to napi's camelCase exports (`cldrUnitName`,
`cldrCurrencySymbol`). `test_native_cldr.ts` asserts 100% routing coverage so
exports can never silently bypass the native addon.

## Verification and oracle gates

1. **Units oracle** (`rhoella/tools/units_oracle.rb`): generates **7,882
   flat value-cases** spanning `unit_name`, `unit_pattern` (numeric + category
   counts across multi-category locales `ar`, `ru`, `pl`, `en`, `ja`, `fr`, `de`),
   and `unit_compound_pattern` (`per`, `times`, `power2`, `power3` counted and
   uncounted) across all three forms plus subtag-ladder misses. Verified in
   `rhoella-rs/tests/units.rs`, `rhoella-ts/test_units.ts`, and
   `rhoella-py/test_units.py`.
2. **Currency oracle** (`rhoella/tools/currencies_oracle.rb`): verifies
   `currency_name`, `currency_symbol` (both `standard` and `narrow`, explicitly
   pinning `CAD`, `TRY`, `RUB`, `ADP` fallback transitions), and
   `currency_pattern` across locales and plural categories in all four legs.
3. **Mixed-units oracle** (`rhoella/tools/mixed_units_oracle.rb`): **882**
   value-cases across the `unit_sequence` composition (0/1/2/3/4 items × 3 forms ×
   locales), the duration patterns, the coordinate-unit names and direction
   templates, the subtag ladder and the misses. Verified in
   `rhoella-rs/tests/mixed_units.rs`, `rhoella-ts/test_mixed_units.ts`, and
   `rhoella-py/test_mixed_units.py`.
4. **Native parity** (`spec/native_parity_spec.rb`): exercises both Ruby
   reference and magnus Rust binding on identical inputs, asserting byte-for-byte
   output and error-message equality.
5. **Currency-fractions oracle** (`rhoella/tools/currency_fractions_oracle.rb`):
   **82** value-cases — the 75 listed codes and seven unlisted probes
   (including lowercase `usd`) against `currency_fraction`. Verified in
   `rhoella-rs/tests/currency_fractions.rs`,
   `rhoella-ts/test_currency_fractions.ts`, and
   `rhoella-py/test_currency_fractions.py`.
6. **Unit-preferences oracle** (`rhoella/tools/unit_preferences_oracle.rb`):
   **3,972** value-cases — the 18 preference records (record, ladder and
   unknown locales), the 96-locale × 41-pair grid, the TR35 usage-truncation
   fallbacks, ladder and unknown-locale rows. Verified in
   `rhoella-rs/tests/unit_preferences.rs`,
   `rhoella-ts/test_unit_preferences.ts`, and
   `rhoella-py/test_unit_preferences.py`.
7. **Measurement-data oracle** (`rhoella/tools/measurement_data_oracle.rb`):
   **105** value-cases — the 96 baked-locale records, seven ladder rows and
   two unknown-locale rows against `measurement_data`. Verified in
   `rhoella-rs/tests/measurement_data.rs`,
   `rhoella-ts/test_measurement_data.ts`, and
   `rhoella-py/test_measurement_data.py`.

## Not in scope

- Unit conversion, SI prefix arithmetic, or dimensional analysis (plurimath /
  host domain).
- Substituting numbers into `{0}` / `{1}` or currency symbols into `¤`
  (plurimath).
- Currency exchange rates, or accounting-style parenthesized negative
  formatting. (The fraction metadata — digits and rounding increments,
  regular and cash — is baked as `currency-fractions.json`; see Part III.)
