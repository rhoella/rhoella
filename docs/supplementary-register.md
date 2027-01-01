# CLDR supplementary register

`rhoella/rhoella#495`, `rhoella/rhoella#498` — the reference surfaces for
the six CLDR 49.1 supplemental register artifacts baked by
`rhoella-cldr` 0.2.58: script metadata, territory info, primary zones,
calendar data, code mappings and language groups. The artifact shapes
and bakers are specified in the `rhoella-cldr` `docs/supplementary-register.md`.

## Surfaces

| Surface | Returns |
|---|---|
| `Rhoella.script_metadata(script)` | the script's record or `nil` |
| `Rhoella.territory_info(territory)` | the territory's record or `nil` |
| `Rhoella.primary_zone(territory)` | the territory's primary IANA zone String or `nil` |
| `Rhoella.calendar_data(calendar)` | the calendar's record or `nil` |
| `Rhoella.code_mappings(code)` | the code's mapping record or `nil` |
| `Rhoella.language_group(group)` | the group's member codes (frozen Array of Strings) or `nil` |
| `Rhoella.language_groups(language)` | the groups containing the language code (frozen Array of Strings) or `nil` |

The lookups are plain, case-sensitive code lookups — **no subtag ladder,
no fallback**: an unknown code (or `nil`) returns `nil`. The records are
`Rhoella::Record`s (frozen, attribute-readable, hash-accessible) read
from the sealed artifacts in the Data layer (`Rhoella::Cldr.script_metadata`,
`territory_info`, `primary_zone`, `calendar_data`, `code_mappings`,
`language_group`, `language_groups` expose the same raw artifact
values); nested hashes and arrays are frozen too.

## Artifacts (`rhoella-cldr` 0.2.58)

- `data/script-metadata.json` — **184** scripts keyed by the 4-letter
  script code: `rank`, `age` (`"1.1"` …), `sample_char`, `id_usage`
  (`RECOMMENDED` / `LIMITED_USE` / `EXCLUSION` / `UNKNOWN`), `rtl`
  (`YES` / `NO` / `UNKNOWN`), `lb_letters`, `has_case`, `shaping_req`
  (`NO` / `MIN` / `YES` / `UNKNOWN`), `ime`, `density` (1–3, -1
  unknown), `origin_country`, `likely_language`. `Latn` → rank 2,
  `id_usage: "RECOMMENDED"`, `rtl: "NO"`, `has_case: "YES"`,
  `origin_country: "IT"`, `likely_language: "en"`; `Arab` → `rtl: "YES"`,
  `has_case: "NO"`, `shaping_req: "YES"`, `origin_country: "SA"`.
- `data/territory-info.json` — **258** territories keyed by the
  territory code: `population`, `gdp` (integers),
  `literacy_percent` (number), `languages` mapping the language code to
  `{ population_percent, official_status?, writing_percent?,
  literacy_percent? }` (`official_status`: `official`,
  `official_regional` or `de_facto_official`; 1,630 language records).
  `DE` → population 84,119,100, literacy 99.0, `languages.de` →
  `{ population_percent: 91.0, official_status: "official" }`; the
  unknown region `ZZ` carries `languages: {}`.
- `data/primary-zones.json` — **11** territories (CL, CN, DE, EC, ES,
  MH, MY, NZ, PT, UA, UZ) → their primary IANA time zone (`DE` →
  `Europe/Berlin`; `US` is absent → `nil`).
- `data/calendar-data.json` — **18** calendars keyed by calendar id:
  `calendar_system?` (`solar` / `lunar` / `lunisolar` / `other`),
  `inherit_eras?` (`{ "calendar": … }`; japanese inherits gregorian),
  `eras` (array of `{ code?, start?, end?, aliases? }`, 29 records in
  all; `generic` has an empty `eras`). `gregorian.eras` →
  `bce` ending `0-12-31` (alias `bc`), `ce` starting `1-01-01` (alias
  `ad`); `japanese.eras` → `meiji`, `taisho`, `showa`, `heisei`, `reiwa`.
- `data/code-mappings.json` — **492** codes keyed by the code:
  `{ alpha3?, fips10?, numeric? }` with the strings verbatim (the
  numeric strings are not zero-padded in CLDR: `AD` → `alpha3: "AND"`,
  `fips10: "AN"`, `numeric: "020"`; `ALL` → `numeric: "8"`). The
  2-letter keys are territories (309), the 3-letter keys currencies
  (183, numeric only); `EA` and `IC` carry an empty record.
- `data/language-groups.json` — **116** groups keyed by the group id →
  sorted member codes (languages and nested subgroup ids: `gem` →
  `["gme", "gmq", "gmw"]`, `aav` has 23 members, `6,278` distinct codes
  in all), plus `by_language` (the reverse index: `en` → `["gmw"]`,
  `de` → `["gmw"]`, `fr` → `["roa"]`).

## Oracle

`tools/register_oracle.rb` → `testsuite/fuzz/supplementary-register-oracle.json`
(**1,496 cases**, 387,116 bytes, sha256
`f83410bf3a17b16c424fb764c212f0fc86d171800e7eff69d730b439eb670e72`): every
row of the small families (all 184 scripts, all 11 primary zones, all 18
calendars, all 116 groups, all 492 code mappings), a deterministic sample
of the large `territory_info` and `by_language` maps plus unknown-code
probes, as `{surface, arg, want}` with `want` the plain JSON value (a
record as an object, `null` for an unknown code). The per-surface case
counts: `language_groups` 582, `code_mappings` 495, `script_metadata`
187, `language_group` 119, `territory_info` 77, `calendar_data` 21,
`primary_zone` 15. `ruby tools/register_oracle.rb --check` replays and
byte-compares the committed oracle (CI).
