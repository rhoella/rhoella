# Unit conversion

`Rhoella/rhoella#445` — conversion between CLDR unit identifiers and
the locale unit preferences applied to pick the preferred unit, over
the sealed `rhoella-cldr` `data/unit-conversion.json` (CLDR 49.1
`common/supplemental/units.xml`, an XML-only supplemental) and
`data/unit-preferences.json`.

## Surfaces

| Surface | Returns |
|---|---|
| `Rhoella.convert_unit(value, from:, to:)` | the converted value as a plain decimal String |
| `Rhoella.convert_unit_to_parts(value, from:, to:)` | the mixed-unit chain: an Array of `{ "unit", "value" }` records (`to:` a mixed unit id like `"foot-and-inch"` or an Array of unit ids) |
| `Rhoella.convert_unit_to_preferred(value, from:, locale: "en-US", usage: "default")` | `{ "unit" => chosen unit id, "parts" => [{ "unit", "value" }, …] }` — the locale preference applied |
| `Rhoella.unit_quantity(unit)` | the unit's CLDR quantity (`"length"`, `"speed"`, …) or `nil` |

Errors: `Rhoella::UnitConversion::UnknownUnitError` (an unknown unit
id), `Rhoella::UnitConversion::IncompatibleUnitsError` (different
dimensions, or an incoherent mixed chain), `Rhoella::UnitConversion::Error`
(the Beaufort scale on a negative force or speed), `ArgumentError`
(a mixed unit id as the `from:` of a single value, a mixed `to:` in
`convert_unit`, a non-numeric value).

`value` accepts an Integer, Rational, Float (through its shortest
round-trip decimal), BigDecimal (`to_r`) or a decimal String.

## Data artifact (`rhoella-cldr` 0.2.52)

- `data/unit-conversion.json` — the 32 SI/IEC prefixes (power10 /
  power2), the 19 unit constants, the 48 quantities (quantity → base
  unit) and their reverse `base_units` map, the 157 `convertUnit` rows
  (source unit → base unit: the evaluated decimal `factor`/`offset`,
  the raw CLDR `factor_expression`/`offset_expression`, the `systems`
  flags and the one `special` conversion `beaufort`), the unit-id
  component token lists (`per`, `and`, `power`, `prefix`, `suffix`) and
  the deprecated `unit_aliases` / `usage_aliases` replacements.
- `data/unit-preferences.json` — the territory-resolved
  `{category => {usage => ranked [{unit, geq?}]}}` records for the 96
  baked locales.

## Unit identifiers and conversion arithmetic

A unit id is parsed by the TR35 unit grammar: the deprecated ids are
resolved through the unit alias table first (`meter-per-second-squared`
→ `meter-per-square-second`, `inch-hg` → `inch-ofhg`, `metric-ton` →
`tonne`, …); a mixed id splits on `-and-`; a core id splits on `-per-`
(leading `per-` = a pure denominator) into numerator and denominator
product tokens; each token is a power token (`square`, `cubic`,
`powN`), a unit constant (`100`, `1e6`, `10e3`), or a single unit —
the longest hyphen-joined `convertUnit` row (`fluid-ounce`,
`pound-force`, `british-thermal-unit-it`), a plain row, or a prefixed
row (`kilometer` = `kilo` + `meter`, `kibibyte` = `kibi` + `byte`).
Every row is reduced to its base unit's dimension vector (the atoms
with integer exponents), its exact rational factor and its offset; two
units are convertible when their dimension vectors are equal.

The factor and offset are **exact rationals**: the raw CLDR expression
is evaluated as a rational (`*` binds tighter than `/`, numbers may
carry an `E` exponent, the named constants are evaluated from their own
expressions), falling back to the baked decimal. Conversion to the base
unit is `value × factor + offset`, back `(base − offset) / factor`.
A missing factor is 1 and a missing offset is 0 (the temperature rows
`celsius` / `fahrenheit` / `rankine` carry the offsets).

The one special conversion, **beaufort**, is the Beaufort wind scale
`v(m/s) = 0.836 × B^(3/2)` (the inverse `B = (v / 0.836)^(2/3)`),
evaluated in IEEE 754 double precision (`0.836 * B * sqrt(B)` and
`cbrt(v / 0.836)²`).

**Output**: a plain decimal string with no exponent and trailing zeros
stripped — the exact value rounded half-up to 15 significant digits
(12 significant digits for the floating-point Beaufort results). The
exact rational arithmetic makes the round conversions exact (32 °F →
0 °C, 1 mile → 1609.344 km-prefix, 1 hour → 3600 s, 0 °C → 32 °F).

## Mixed-unit chains

`convert_unit_to_parts(value, from:, to:)` decomposes the value through
the chain (largest unit first): every part but the last is the count
truncated toward zero, the last part carries the remaining exact value;
the sign applies to each part (`-5.5 foot` → `-5 foot`, `-6 inch`).
`to:` may be a mixed unit id (`foot-and-inch`, `minute-and-second`,
`pound-and-ounce`, `meter-and-centimeter`, `stone-and-pound`,
`degree-and-arc-minute`) or an Array of unit ids; a single unit id
returns a one-part chain. The chain units must share the dimension.

## Applying the unit preferences

`convert_unit_to_preferred` follows TR35 Part 6 (Unit Preferences):

1. The quantity of `from` is read from the conversion table (e.g.
   `kilometer` → `length`, `mile-per-hour` → `speed`). The `usage`
   alias table is applied first (`music-track` → `media`), then the
   baked locale record's ranked list for the quantity and usage (the
   existing `unit_preference` surface: the locale subtag ladder and the
   TR35 usage truncation toward `default`).
2. The ranked candidates are searched in order: each candidate's
   threshold is its `geq` (in the candidate's largest unit — the first
   part for a mixed candidate), or implicitly 1 for every candidate but
   the last and 0 for the last; the threshold is converted to the
   quantity's base unit and compared against the **absolute value** of
   the input in base units. The first candidate the value reaches wins.
3. A single-unit candidate converts the value; a mixed candidate
   (`foot-and-inch`, `pound-and-ounce`, `meter-and-centimeter`, …) is
   decomposed with `convert_unit_to_parts`.
4. When the locale has no record or the quantity has no preference list
   (or is not one of the 15 preference categories, e.g. acceleration),
   the base unit of the input measure is returned.

Example: `convert_unit_to_preferred(1.88, from: "meter", locale:
"en-US", usage: "person-height")` → `foot-and-inch` `[6 foot,
2.01574803149606 inch]`; the same in `fr` → `meter-and-centimeter`
`[1 meter, 88 centimeter]`; `70 kg` in `en-GB` `person` →
`stone-and-pound` `[11 stone, 0.323583529414307 pound]`.

**Scope**: currency units (`curr-*`) have no conversion factors in
CLDR and are not convertible; the locale keyword overrides (`-mu`,
`-ms`, `-rg`) are not applied — the locale resolves through the baked
per-locale preference records and the subtag ladder (so the region of
the locale id and its parent records drive the choice); the `special`
conversion table carries only `beaufort`.

## Oracle and gate

- **`tools/unit_conversion_oracle.rb`** — the cross-leg oracle
  (`cldr_release` embedded, deterministic): **600 cases** — every
  convertUnit row to its base unit (values 1 and 2.5) and to a sibling
  unit of the same base class (157 × 3), 44 curated prefixed /
  compound / alias conversions, 15 temperature conversions, 8 Beaufort
  conversions, 14 mixed-chain decompositions, 32 preferred-unit
  selections (locales en-US, en-GB, fr, de, ja, zh-Hant, ar, en-001,
  xx; usages default, person-height, road, person, weather, fluid,
  land, media, music-track, wind), 35 quantity lookups — and **11
  error cases** (`IncompatibleUnitsError`, `UnknownUnitError`, `Error`,
  `ArgumentError`). sha256
  `66e69e9e0a0b339a63465d76d86bc962e130494d27e108403e87b549e92eaad4`.
  The Rust, TypeScript and Python legs replay it byte-identically.
- **`tools/unit_conversion_gate.rb`** — the consistency gate: every
  convertUnit row and every same-base pair round-trips exactly,
  conversion is transitive (12 significant digits), every deprecated
  alias equals its replacement, 51 reference values derived from the SI
  and CLDR definitions (mile 1609.344 m, inch 0.0254 m, knot 1852/3600
  m/s, psi 6894.75729316836 Pa, horsepower 745.699871582270 W, the
  temperature offsets, Beaufort 10 → 26.436641239 m/s, …), and every
  baked locale preference record selects a unit of the category's
  dimension. Exit 1 on any failure; `UNIT_CONVERSION_GATE_SKIP=1`
  skips.
  **No CLDR unit-conversion test data exists to diff against**: the
  CLDR 49.1 `cldr-common` release archive's `common/testData/` carries
  decimal, rbnf and other suites but no `units` directory (the
  `unitConversionTest.txt` the issue names is not published in the CLDR
  repository at the 44–49 release refs), and the ICU CLI (`uconv`)
  exposes no unit converter — the gate therefore checks the invariants
  plus the reference table instead, as recorded here.
