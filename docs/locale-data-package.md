# The sealed CLDR data package (`rhoella-cldr`)

`rhoella#24` (the architecture decision), `rhoella#33` (the delta), `rhoella-cldr#1`
(the plurimath reader surface). This document specifies the package layout, the
manifest schema, the seal, the loader resolution order, locale resolution, the
two-tier error law, and the bake/embed pipeline that keeps the four legs
byte-identical. It is the consumer contract for every artifact family under
`data/`; the per-family reading rules live in the sibling specs
(`number-format.md`, `dates.md`, `units-and-currencies.md`, `collation.md`,
`locale-surfaces.md`) and `punctuation-profile.md`.

## Boundary

- **The engine ships code only.** `rhoella` (the Ruby gem), the `rhoella` crate,
  the npm package and the PyPI package contain no CLDR data. Core Fluent
  resolution never reads the package; a pattern without locale surfaces resolves
  with the data source completely absent.
- **The data is optional and sealed.** `rhoella-cldr` is a separate package on
  each registry (RubyGem, npm, PyPI, crates.io) carrying baked, checksum-sealed
  JSON. A consumer without it gets loud errors only on the locale surfaces —
  never silent en-US substitution.
- **A render never generates data.** Every artifact is committed and verified;
  nothing is computed at load time, nothing is written at runtime. The bake
  happens offline, deliberately, at a pinned release.
- **Numbers render in plurimath** (rhoella#36, owner ruling 2026-12-03). The
  package carries the number CONFIG — symbols, patterns, grouping sizes — and
  the vocabulary whose `{0}` placeholders stay the host's to fill. It carries no
  number renderer, and the 0.3.0 removal of the number-profile renderer
  (`render_number`, `Rhoella::Profiles`, `resolve*`) must not be reintroduced.

## Package anatomy

```
rhoella-cldr/
├── data/
│   ├── manifest.json          # the seal (schema below)
│   ├── delta.json             # machine-readable delta vs the previous tag
│   ├── plural-rules.json      # 1 file, all locales
│   ├── plural-ranges.json     # 1 file, all locales
│   ├── week-data.json         # 1 file, all locales
│   ├── currency-fractions.json # 1 file, all codes
│   ├── calendar-preferences.json # 1 file, all locales
│   ├── time-data.json         # 1 file, all locales
│   ├── day-period-rules.json  # 1 file, all locales
│   ├── unit-preferences.json  # 1 file, all locales
│   ├── parent-locales.json    # 1 file, global
│   ├── likely-subtags.json    # 1 file, global
│   ├── measurement-data.json  # 1 file, all locales
│   ├── locale-aliases.json    # 1 file, global
│   ├── numbering-systems.json # 1 file, global
│   ├── territory-containment.json # 1 file, global
│   ├── windows-zones.json     # 1 file, global
│   ├── subdivision-containment.json # 1 file, global
│   ├── character-fallbacks.json # 1 file, global
│   ├── language-matching.json # 1 file, global
│   ├── grammatical-features.json # 1 file, global
│   ├── number-symbols.json    # 1 file, all locales
│   ├── list-patterns.json     # 1 file, all locales
│   ├── calendars/<locale>.json        # 96 files (17 calendar tables each)
│   ├── rbnf/<locale>.json             # 90 files
│   ├── collation/root.json            # UCA 16 root (DUCET)
│   ├── collation/<locale>.json        # 65 tailorings
│   ├── display-names/<locale>.json    # 97 files
│   ├── annotations/<locale>.json      # 79 files (78 locales + family manifest)
│   ├── person-names/<locale>.json     # 96 files (95 locales + family manifest)
│   ├── annotations-derived/<locale>.json # 78 files (77 locales + family manifest)
│   ├── segmentations.json            # 1 file, all locales
│   ├── units/<locale>.json            # 97 files
│   ├── currencies/<locale>.json       # 97 files
│   ├── date-formats/<locale>.json     # 97 files
│   ├── date-fields/<locale>.json      # 97 files
│   ├── date-intervals/<locale>.json   # 97 files
│   ├── time-zones/<locale>.json       # 97 files
│   ├── time-zone-metazones.json       # 1 file, all zones
│   └── delimiters/<locale>.json       # 97 files
├── schemas/                   # JSON Schema 2020-12 per artifact family (rhoella/rhoella#265)
├── tools/                     # the offline bake + verify tooling
└── python/ rust/ …            # the per-registry wrapper packages
```

At CLDR 49.1.0 the inventory is **1,332 artifacts, 92,734,839 bytes** (67
family schemas; plus the 727 baked binaries). The table below records
the core CLDR 49.0.0 families; the authoritative per-family listing —
including the later additions (normalization, casing, the supplementary
register, segmentation rules, transforms, unit conversion, Unicode
properties, the break DFA) — is `rhoella-cldr`'s README:

| family | files | bytes | baked by |
|---|---|---:|---:|
| `collation/` | 66 | 8,299,382 | `tools/bake_collation.rb` |
| `annotations/` | 79 | 17,831,591 | `tools/bake_annotations.rb` |
| `units/` | 97 | 8,405,540 | `tools/bake_units.rb` |
| `currencies/` | 97 | 3,406,235 | `tools/bake_currencies.rb` |
| `display-names/` | 97 | 2,948,899 | `tools/bake_display_names.rb` |
| `time-zones/` | 97 | 2,924,348 | `tools/bake_time_zones.rb` |
| `calendars/` | 96 | 1,959,237 | `tools/bake_cldr.rb` |
| `rbnf/` | 90 | 885,927 | `tools/bake_cldr.rb` |
| `date-intervals/` | 97 | 264,463 | `tools/bake_date_intervals.rb` |
| `date-fields/` | 97 | 226,336 | `tools/bake_date_fields.rb` |
| `date-formats/` | 97 | 171,525 | `tools/bake_date_formats.rb` |
| `list-patterns.json` | 1 | 83,186 | `tools/bake_cldr.rb` |
| `number-symbols.json` | 1 | 28,017 | `tools/bake_cldr.rb` |
| `plural-rules.json` | 1 | 15,906 | `tools/bake_cldr.rb` |
| `delimiters/` | 97 | 28,320 | `tools/bake_delimiters.rb` |
| `time-zone-metazones.json` | 1 | 13,222 | `tools/bake_time_zones.rb` |
| `plural-ranges.json` | 1 | 9,260 | `tools/bake_plural_ranges.rb` |
| `week-data.json` | 1 | 17,841 | `tools/bake_week_data.rb` |
| `currency-fractions.json` | 1 | 5,062 | `tools/bake_currency_fractions.rb` |
| `calendar-preferences.json` | 1 | 2,497 | `tools/bake_calendar_preferences.rb` |
| `time-data.json` | 1 | 4,752 | `tools/bake_time_data.rb` |
| `day-period-rules.json` | 1 | 43,498 | `tools/bake_day_periods.rb` |
| `unit-preferences.json` | 1 | 226,717 | `tools/bake_unit_preferences.rb` |
| `parent-locales.json` | 1 | 98,025 | `tools/bake_parent_locales.rb` |
| `likely-subtags.json` | 1 | 159,315 | `tools/bake_likely_subtags.rb` |
| `measurement-data.json` | 1 | 13,400 | `tools/bake_measurement_data.rb` |
| `locale-aliases.json` | 1 | 70,351 | `tools/bake_locale_aliases.rb` |
| `numbering-systems.json` | 1 | 19,281 | `tools/bake_numbering_systems.rb` |
| `territory-containment.json` | 1 | 3,855 | `tools/bake_territory_containment.rb` |
| `windows-zones.json` | 1 | 18,009 | `tools/bake_windows_zones.rb` |
| `subdivision-containment.json` | 1 | 39,934 | `tools/bake_subdivision_containment.rb` |
| `character-fallbacks.json` | 1 | 2,940 | `tools/bake_character_fallbacks.rb` |
| `language-matching.json` | 1 | 24,884 | `tools/bake_language_matching.rb` |
| `grammatical-features.json` | 1 | 10,928 | `tools/bake_grammatical_features.rb` |
| `bcp47-keywords.json` | 1 | 83,100 | `tools/bake_bcp47_keywords.rb` |
| `subdivision-zone-aliases.json` | 1 | 10,762 | `tools/bake_subdivision_zone_aliases.rb` |
| `person-names/` | 96 | 353,680 | `tools/bake_person_names.rb` |
| `annotations-derived/` | 78 | 35,581,743 | `tools/bake_annotations_derived.rb` |
| `segmentations.json` | 1 | 17,388 | `tools/bake_segmentations.rb` |
| `layout.json` | 1 | 6,855 | `tools/bake_layout.rb` |
| `context-transforms.json` | 1 | 20,808 | `tools/bake_context_transforms.rb` |
| `character-labels.json` | 1 | 351,206 | `tools/bake_character_labels.rb` |
| `typographic-names.json` | 1 | 247,014 | `tools/bake_typographic_names.rb` |
| `exemplar-characters.json` | 1 | 212,610 | `tools/bake_exemplar_characters.rb` |
| `compact-decimals.json` | 1 | 138,147 | `tools/bake_compact_decimals.rb` |
| `currency-spacing.json` | 1 | 21,639 | `tools/bake_currency_spacing.rb` |
| `numbering-system-symbols.json` | 1 | 22,029 | `tools/bake_numbering_system_symbols.rb` |
| `rg-scope.json` | 1 | 1,566 | `tools/bake_rg_scope.rb` |
| `delta.json` | 1 | 215 | `tools/bake_delta.rb` |

The locale set is `BAKE_LOCALES` in `tools/bake_cldr.rb` — THE checked-in
constant, the union of three named tiers:

```ruby
CORE_LOCALES     = %w[en ja zh zh-Hant fr de es ru ar ko it pt]  # the audited engine surface
CONSUMER_LOCALES = [ … ]   # the fleet's consumer set
PLURIMATH_LOCALES = [ … ] # the plurimath number-symbols migration set
BAKE_LOCALES     = (CORE_LOCALES + CONSUMER_LOCALES + PLURIMATH_LOCALES).uniq  # 96
```

Extending the package is one edit to `BAKE_LOCALES` plus a re-bake and a delta;
it is never a hand-edited artifact.

### `manifest.json` — the seal

```json
{
  "cldr_release": "49.0.0",
  "locales": ["en", "ja", "zh", "zh-Hant", "…96 total"],
  "artifacts": {
    "calendars/en-US.json": { "sha256": "…64 hex…", "bytes": 1157 },
    "collation/root.json":  { "sha256": "…", "bytes": 2331620 }
  }
}
```

- `cldr_release` — the pinned CLDR release every artifact was baked from.
- `locales` — the package's advertised locale set (used to render the remedy in
  loud errors: `"package carries: en, ja, …"`).
- `artifacts` — path → `{sha256, bytes}`. Paths are package-relative POSIX. The
  manifest carries itself-adjacent families only via explicit entries; a file
  on disk that is NOT in the manifest is invisible to the loaders (the seal is
  closed: manifest ⊇ disk is not required, but disk ⇒ manifest is enforced by
  `tools/verify_cldr.rb`'s inventory sweep).

### `delta.json` — the release delta

`tools/bake_delta.rb <previous-tag>` diffs the current tree against the
previous package tag and writes a compact delta (added locales, added/
removed/changed artifacts per family). CI fails when the committed
`delta.json` is stale relative to `manifest.json` — the release notes render
the human view with `tools/delta_report.rb`. **Trap:** a release's version
bump changes a file the delta records (`to` versions), so after every gem
release the delta must be re-baked on main by the follow-up PR, or the next
CI run fails on staleness.

### `schemas/` — the machine-readable contract

One JSON Schema (draft 2020-12) per artifact family, shipped alongside the
data (`rhoella/rhoella#265`): `schemas/manifest.schema.json` and
`schemas/delta.schema.json` for the top-level seal and delta,
`schemas/family-manifest.schema.json` for every `<family>/manifest.json`,
`schemas/collation-root.schema.json` for `collation/root.json`, and
`schemas/<family>.schema.json` for each family — validating both
`<family>/<locale>.json` and `<family>.json`, 48 families in all. The
shared definitions (the release string, locale codes, string maps/arrays,
a sealed manifest entry) live in `schemas/cldr-common.schema.json`,
referenced file-relative (`"$ref": "cldr-common.schema.json#/$defs/…"`).

`ruby tools/schema_check.rb` validates every sealed artifact against its
family schema with a stdlib-only draft-2020-12 subset validator (`type`,
`$ref`, `required`, `properties` / `additionalProperties` /
`patternProperties` / `propertyNames`, `items`, `oneOf` / `anyOf` /
`allOf` / `not`, `const` / `enum`, bounds, patterns). `tools/verify_cldr.rb`
embeds the same check as its third gate — THE SEAL, THE INVENTORY, THE
SCHEMA — so a schema violation fails the seal gate exactly like a
checksum mismatch. The schemas state the JSON shape; the lookup laws and
fallback rules remain in the specimen prose above. The Ruby gem, the npm
wrapper and the PyPI wheel ship `schemas/` next to `data/`; the Rust
crate embeds only the sealed data payload.

## The loader contract

### Resolution order (fixed, everywhere)

Both `Rhoella::Cldr` and `Rhoella::Collation` resolve their data in the same
fixed order; the first candidate that exists wins:

```ruby
# Rhoella::Cldr.resolved_package_dir
@data_path ||                    # explicit: Rhoella::Cldr.data_path = dir
gem_data_path ||                 # the installed rhoella-cldr gem's data/
ENV["RHOELLA_CLDR_DATA"]         # environment
```

Semantics per candidate (`check_candidate`):

1. `nil` candidate → skipped (falls through).
2. Nonexistent path → `nil`, **falls through to the next source** (an absent
   override is not an error).
3. Exists but carries no `manifest.json` → **loud**:

   ```
   the CLDR data path "/tmp/broken" carries no manifest.json — not a sealed
   package (point data_path:/RHOELLA_CLDR_DATA at the package directory, or
   reinstall the rhoella-cldr gem)
   ```

   A source that exists but is broken must never silently substitute different
   data — the loudness is the point.
4. Exists with a manifest → the package directory, memoized (`reset!` clears;
   `data_path=` resets and re-seeds the native core).

Nothing resolves → the first locale-surface call raises:

```
no CLDR data package found — install the rhoella-cldr gem (or set
RHOELLA_CLDR_DATA, or pass Rhoella::Cldr.data_path = ...)
```

Gem discovery (`gem_data_path`) is deliberately cheap: the
`Rhoella::Cldr::Data::PATH` constant when the companion is already loaded,
else `Gem.loaded_specs`, else a `$LOAD_PATH` probe for
`rhoella/cldr/data.rb`, else (outside Bundler) a max-version glob over
`Gem.path`'s `gems/rhoella-cldr-[0-9]*/data`. A full RubyGems stub scan is
avoided because it costs seconds outside Bundler.

Collation mirrors this with `RHOELLA_COLLATION_DATA` and one difference: its
explicit-path candidate may be a **bare `root.json` file** (a table without a
package → no tailorings, root sorting only) or a package directory
(`check_root_candidate` accepts either; `sealed_package_dir` walks up two
directories looking for a `manifest.json`).

### Artifact loading (the seal, on every read)

```ruby
def load_artifact(path)
  entry = manifest.dig("artifacts", path) or
    raise CldrError, "artifact #{path.inspect} is not in the package manifest"
  raw = File.binread(File.join(dir, path))
  actual = Digest::SHA256.hexdigest(raw)
  unless actual == entry["sha256"]
    raise CldrError, "checksum mismatch for #{path.inspect}: expected " \
                     "#{entry['sha256']}, got #{actual} — the sealed package " \
                     "was modified; re-run tools/bake_cldr.rb"
  end
  deep_freeze(JSON.parse(raw.force_encoding(Encoding::UTF_8)))
end
```

Properties the ports must reproduce:

- **Verify on load, not on install.** Any tampered byte under `data/` fails the
  FIRST read of that artifact — there is no separate "trust on first use".
- **Memoize per (directory, path)**; parsed artifacts are deep-frozen
  (`Hash`/`Array`/leaf all `.freeze`) so a consumer cannot mutate the shared
  cache into a lie.
- **Manifest-missing is loud** even when the file exists on disk — an unsealed
  file is not data.

`Rhoella::Cldr.verify!` loads every manifest entry (the CI gate; the same
`tools/verify_cldr.rb` sweep also checks disk ⊇ manifest so an orphaned file
fails the inventory).

### Locale resolution — the subtag ladder

```ruby
def resolve(locale, available)
  parts = locale.to_s.tr("_", "-").split("-")
  until parts.empty?
    candidate = parts.join("-")
    return candidate if available.include?(candidate)
    parts.pop
  end
  nil
end
```

Exact match first, then subtags stripped from the right: `"en-AU"` → `"en"`;
`"zh-Hant-TW"` → `"zh-Hant"` → `"zh"`; `"no"` → `nil` (the package carries no
Norwegian unless baked). `_` normalizes to `-` on entry. A miss is a **lookup
miss**, not an error — see the error law. Every family keeps its own locale
index (grep over `manifest["artifacts"]` keys: `rbnf/` has 90 locales,
`calendars/` 96, the rest 97 because `root` is included where CLDR defines it).

### The CLDR parent-locale overrides (`data/parent-locales.json`)

`rhoella#206` — the CLDR `parentLocales` supplemental data: the overrides
CLDR applies to the default inheritance (remove the last subtag). A global
artifact (98,025 bytes at CLDR 49):

```json
{ "cldr_release": "49.0.0",
  "parent_locales": { "en-AU": "en-001", "es-AR": "es-419", "hi-Latn": "en-IN",
                      "zh-Hant": "und", "zh-Hant-MO": "zh-Hant-HK", "nb": "no", … },
  "collations": { "yue": "zh-Hant", "yue-CN": "zh-Hans", … },
  "nonlikely_script": "und",
  "likely_scripts": { "en": "Latn", "ru": "Cyrl", "zh": "Hans", … } }
```

- **`parent_locales`** — 198 main-component overrides (sorted): `en-AU` →
  `en-001`, `en-GB` → `en-001`, `es-AR` → `es-419`,
  `pt-AO` → `pt-PT`, `hi-Latn` → `en-IN`, `zh-Hant` → `und`,
  `zh-Hant-MO` → `zh-Hant-HK`, `nb`/`nn`/`no-NO` → `no`. `und` is the root
  parent (CLDR's XML writes `root`; the bake normalizes).
- **`collations`** — 5 collation-component overrides: `yue` → `zh-Hant`,
  `yue-Hant` → `zh-Hant`, `yue-CN` → `zh-Hans`, `yue-Hans` → `zh-Hans`,
  `yue-Hans-CN` → `zh-Hans`.
- **`nonlikely_script`** — `und`: the `nonlikelyScript` rule — a `lang-script`
  locale whose script is not the language's likely script parents to the root.
- **`likely_scripts`** — 7,284 languages → the script component of their
  base-language likely subtag (derived from `likelySubtags.json`), the rule's
  input.

#### `parent_locale(locale = "en-US")`

```ruby
Rhoella.parent_locale("en-AU")      # "en-001"  (explicit override)
Rhoella.parent_locale("es-AR")      # "es-419"
Rhoella.parent_locale("zh-Hant")    # "und"
Rhoella.parent_locale("zh-Hant-MO") # "zh-Hant-HK"
Rhoella.parent_locale("hi-Latn")    # "en-IN"
Rhoella.parent_locale("en-US")      # "en"     (default truncation)
Rhoella.parent_locale("en-Latn-US") # "en-Latn"
Rhoella.parent_locale("en-Latn")    # "en"     (script is the likely script)
Rhoella.parent_locale("ru-Latn")    # "und"    (nonlikelyScript rule)
Rhoella.parent_locale("en")         # "und"
```

The CLDR parent of the locale, per the TR35 inheritance:

1. the explicit `parent_locales` override when the package carries one
   (exact id; `_` normalizes to `-`);
2. else the `nonlikelyScript` rule: a two-subtag `lang-script` locale (the
   second subtag is four letters) whose script is not the language's likely
   script → `und`;
3. else the default: the last subtag is removed (`en-US` → `en`,
   `en-Latn-US` → `en-Latn`, `zh-Hant-TW` → `zh-Hant`); a single-subtag
   locale's parent is `und`.

Always a string — the chain always reaches `und`. Structural, not a lookup:
unknown ids still truncate (`xx-YY` → `xx`, `xx` → `und`).

#### `collation_parent(locale = "en-US")`

```ruby
Rhoella.collation_parent("yue")         # "zh-Hant"
Rhoella.collation_parent("yue-CN")      # "zh-Hans"
Rhoella.collation_parent("yue-Hant-CN") # nil
Rhoella.collation_parent("en")          # nil
```

The collation-component override (`collations`) or `nil` — exact id lookup
only (`_` normalizes to `-`).

**Oracle**: `tools/parent_locales_oracle.rb` — **359 cases**: the 96 baked
locales, the 198 override keys, 55 probes (truncation, likely-script,
nonlikelyScript, underscore, unknown) and 10 collation probes. Consumed as
`parent-locales-oracle.json` by `rhoella-rs/tests/parent_locales.rs`,
`rhoella-ts/test_parent_locales.ts`, and `rhoella-py/test_parent_locales.py`;
the port fixtures are all-from-tag at rhoella-cldr **v0.2.24**.

### The likely subtags (`data/likely-subtags.json`)

`rhoella#209` — the CLDR likely-subtags table: the input of TR35's Add
Likely Subtags (maximize) and Remove Likely Subtags (minimize). A global
artifact (159,315 bytes at CLDR 49): 7,868 sorted partial locale ids
mapped to their most likely full `lang-Script-Region` form.

```json
{ "cldr_release": "49.0.0",
  "likely_subtags": { "aa": "aa-Latn-ET", "en": "en-Latn-US",
                      "zh-Hant": "zh-Hant-TW", "zh-TW": "zh-Hant-TW",
                      "und-Arab-AF": "fa-Arab-AF", … } }
```

#### `maximize_locale(locale = "en-US")`

```ruby
Rhoella.maximize_locale("en")          # "en-Latn-US"
Rhoella.maximize_locale("zh-TW")       # "zh-Hant-TW"
Rhoella.maximize_locale("und-TW")      # "zh-Hant-TW"
Rhoella.maximize_locale("und-Arab-AF") # "fa-Arab-AF"
Rhoella.maximize_locale("en-ZZ")       # "en-Latn-US"  (ZZ stripped)
Rhoella.maximize_locale("en-Latn-US")  # "en-Latn-US"  (unchanged)
Rhoella.maximize_locale("xx")          # nil (no lookup entry)
```

TR35 Add Likely Subtags: normalize the subtags to canonical case
(language lowercase, script Title, region UPPER), strip the `Zzzz`
script and the `ZZ` region, and — unless the language is not `und` and
both script and region are present (then the id is returned as-is) —
look up `lang-script-region`, `lang-script`, `lang-region`, `lang` in
that order; the first match fills the missing components (an `und`
language also takes the match's language). `nil` when no entry matches.

#### `minimize_locale(locale = "en-US", favor: "region")`

```ruby
Rhoella.minimize_locale("zh-Hant")                # "zh-TW"
Rhoella.minimize_locale("zh-TW")                  # "zh-TW"
Rhoella.minimize_locale("zh-Hant-TW")             # "zh-TW"
Rhoella.minimize_locale("zh-TW", favor: "script") # "zh-Hant"
Rhoella.minimize_locale("sr-ME")                  # "sr-ME"
Rhoella.minimize_locale("de-Latn-DE")             # "de"
Rhoella.minimize_locale("xx")                     # nil
```

TR35 Remove Likely Subtags: maximize first; then the first trial of
`lang`, `lang-region`, `lang-script` (the default, region-favoring
order) — or `lang`, `lang-script`, `lang-region` with
`favor: "script"` — that maximizes back to the maximum wins; otherwise
the maximum itself. An unknown favor is loud:
`unknown minimize favor "x" (region, script)`.

**Oracle**: `tools/likely_subtags_oracle.rb` — **1,156 cases**: 96
baked locales × (maximize, minimize region, minimize script), 584 dashed
keys + 203 sampled language keys maximized, 27 probes × 3. Consumed as
`likely-subtags-oracle.json` by `rhoella-rs/tests/likely_subtags.rs`,
`rhoella-ts/test_likely_subtags.ts`, and
`rhoella-py/test_likely_subtags.py`; the port fixtures are all-from-tag
at rhoella-cldr **v0.2.25**.

### The locale aliases (`data/locale-aliases.json`)

`rhoella#215` — the CLDR alias tables, preprocessed per TR35 Annex C
(LocaleId Canonicalization) into the ordered Alias Rules and the BCP47
legacy rules. A global artifact (70,351 bytes at CLDR 49):

```json
{ "cldr_release": "49.0.0",
  "legacy": { "i-mingo": "see-x-i-mingo", "zh-cmn-hans": "zh-Hans", … },
  "rules": [
    { "type": {"l": ["sh"], "s": [], "r": [], "v": []},
      "repl": {"l": ["sr"], "s": ["Latn"], "r": [], "v": []} },
    … 813 ordered rules … ] }
```

- **`rules`** — the 813 Alias Rules in the TR35 order: the multimap
  `type`/`repl` field sets over language (`l`), script (`s`), region
  (`r`) and variants (`v`); the language rules (`iw` → `he`, `sh` →
  `sr-Latn`, `zh-guoyu` → `zh`), the script rule (`Qaai` → `Zinh`),
  the region rules (`UK` → `GB`; the 23 multi-replacement territories
  like `SU` carry their replacement set — resolved by the Territory
  Exception) and the variant rules (`heploc` → `alalc97`). The alpha-3
  territory types are discarded per TR35.
- **`legacy`** — the 27 BCP47 legacy rules: the invalid-languageId
  languageAlias types (`i-mingo` → `see-x-i-mingo`, `zh-cmn-Hans` →
  `zh-Hans`, `no-bok` → `nb`, `en-GB-oed` → `en-GB-oxendict`), keyed
  lowercase for a case-insensitive exact match.

### `canonical_locale(locale = "en-US")`

```ruby
Rhoella.canonical_locale("iw")                 # "he"
Rhoella.canonical_locale("sh-RS")              # "sr-Latn-RS"
Rhoella.canonical_locale("en-UK")              # "en-GB"
Rhoella.canonical_locale("zh-guoyu")           # "zh"
Rhoella.canonical_locale("ru-SU")              # "ru-RU"  (Territory Exception)
Rhoella.canonical_locale("und-hepburn-heploc") # "und-alalc97" (rule order)
Rhoella.canonical_locale("zh-cmn-Hans")        # "zh-Hans" (legacy rule)
Rhoella.canonical_locale("EN-us")              # "en-US"  (syntax)
Rhoella.canonical_locale("en-scouse-fonipa")   # "en-fonipa-scouse"
```

The canonicalized locale id per TR35 Annex C:

1. the syntax canonicalization — `_` → `-`, language lowercase, script
   Title, region UPPER, variants lowercase and sorted; an initial
   four-letter subtag is a script (`Latn-US` → `und-Latn-US`); `und`
   is the empty language;
2. the BCP47 legacy replacement — an exact (case-insensitive) match
   against the 27 legacy keys returns the replacement;
3. the ordered Alias Rules loop — the first rule whose type fields are
   all present in the id is applied (field set replacement), repeating
   until no rule matches (bounded);
4. the Territory Exception — a multi-replacement territory resolves to
   the language's likely territory (via the likely-subtags table) when
   that territory is in the replacement set, else the first.

The plain language-script-region-variants id; extensions (and the
`subdivisionAlias`/`zoneAlias` tables) are out of scope.

**Oracle**: `tools/locale_aliases_oracle.rb` — **891 cases**: the 813
rule types, the 27 legacy keys and 51 probes (the Territory Exception,
the rule order, chained rules, syntax). Consumed as
`locale-aliases-oracle.json` by `rhoella-rs/tests/locale_aliases.rs`,
`rhoella-ts/test_locale_aliases.ts`, and
`rhoella-py/test_locale_aliases.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.27**.

### The territory containment (`data/territory-containment.json`)

`rhoella#221` — the CLDR territory containment hierarchy, one global
artifact (3,855 bytes at CLDR 49) baked by
`tools/bake_territory_containment.rb` from `cldr-core` supplemental
`territoryContainment.json`: the 35 container records, keyed by
territory code.

```json
{ "cldr_release": "49.0.0",
  "containers": {
    "001": { "contains": ["019", "002", "150", "142", "009"],
             "grouping": ["EU", "EZ", "UN"], "deprecated": ["QU"] },
    "021": { "contains": ["BM", "CA", "GL", "PM", "US"] },
    "003": { "contains": ["021", "013", "029"], "is_grouping": true },
    "EU":  { "contains": ["AT", "BE", … ], "is_grouping": true },
    … 35 containers … } }
```

- **`contains`** — the hierarchical children of the container (`001`
  World → `019 002 150 142 009`; `019` Americas → `021 013 029 005`;
  `021` Northern America → `BM CA GL PM US`).
- **`is_grouping`** — the six grouping containers that are not part of
  the containment tree: `003` (North America), `202` (Sub-Saharan
  Africa), `419` (Latin America and the Caribbean), `EU`, `EZ`, `UN`.
- **`grouping`** / **`deprecated`** — the status child lists where CLDR
  gives them: the grouping children (`001` → `EU EZ UN`, `002` → `202`,
  `019` → `003 419`) and the deprecated children (`001` → `QU`, `017` →
  `ZR`, `029` → `AN`, `035` → `BU TP`, `039` → `CS YU`, `145` →
  `NT YD`, `151` → `SU`, `155` → `DD FX`).

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.territory_containment("001")
# { "contains" => %w[019 002 150 142 009], "grouping" => %w[EU EZ UN], "deprecated" => ["QU"] }
Rhoella.territory_containment("003")
# { "contains" => %w[021 013 029], "is_grouping" => true }
Rhoella.territory_contains("021")        # %w[BM CA GL PM US]
Rhoella.territory_containers("US")       # %w[021 UN]
Rhoella.territory_containers("005")      # %w[019 419]
Rhoella.territory_containers("001")      # []
Rhoella.territory_containment("US")      # nil
```

- `territory_containment(code)` — the container record; nil for a code
  that is not a container (a leaf region, an unknown code).
- `territory_contains(code)` — the record's `contains` list; nil for a
  non-container.
- `territory_containers(code)` — the inverse: the containers whose
  `contains` lists include the code, sorted (`US` → `021`, `UN`; `005`
  → `019`, `419`; `019` → `001`); an empty array for a root or an
  unknown code.

**Oracle**: `tools/territory_containment_oracle.rb` — **371 cases**: the
35 container records, the 35 contains lists, the 292 known codes'
inverse containers and 3 unknown-code probes. Consumed as
`territory-containment-oracle.json` by
`rhoella-rs/tests/territory_containment.rs`,
`rhoella-ts/test_territory_containment.ts`, and
`rhoella-py/test_territory_containment.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.29**.

### The subdivision containment (`data/subdivision-containment.json`)

`rhoella#227` — the CLDR subdivision containment hierarchy, one global
artifact (39,934 bytes at CLDR 49) baked by
`tools/bake_subdivision_containment.rb` from `cldr-core` supplemental
`subdivisionContainment.json`: 413 container codes (200 upper-case
region codes and 213 lower-case subdivision containers), each mapped to
its contained subdivision codes — 5,046 subdivisions in all, each in
exactly one container.

```json
{ "cldr_release": "49.0.0",
  "containers": {
    "AD": ["ad02", "ad03", "ad04", "ad05", "ad06", "ad07", "ad08"],
    "AZ": ["azabs", …, "aznx", …],
    "aznx": ["azbab", "azcul", "azkan", "aznv", "azord", "azsad", "azsah", "azsar"],
    "GB": ["gbeng", "gbnir", "gbsct", "gbwls"],
    "US": ["usak", "usal", …, "uswy"],
    … 413 containers … } }
```

- The region-level containers (`US` → 57 subdivisions; `GB` → the four
  nations) and the nested subdivision containers (`AZ` → `aznx`; `aznx`
  → `azbab …`; `BD` → `bda … bdh` → `bd01 …`).
- Every subdivision code appears in exactly one container's list (the
  reverse is single-valued).

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.subdivision_contains("GB")        # ["gbeng", "gbnir", "gbsct", "gbwls"]
Rhoella.subdivision_contains("aznx")      # ["azbab", "azcul", "azkan", "aznv", "azord", "azsad", "azsah", "azsar"]
Rhoella.subdivision_contains("Nope")      # nil
Rhoella.subdivision_container("usak")     # "US"
Rhoella.subdivision_container("azbab")    # "aznx"
Rhoella.subdivision_container("US")       # nil
Rhoella.subdivision_containment.size      # 413
```

- `subdivision_contains(code)` — the contained subdivision codes for a
  container code (a region or a subdivision container); nil for an
  unknown code.
- `subdivision_container(code)` — the container of a subdivision code
  (the unique reverse lookup); nil for a code no container carries.
- `subdivision_containment` — the whole 413-container map.

**Oracle**: `tools/subdivision_containment_oracle.rb` — **5,464 cases**:
the 413 container contains lists, the 5,046 subdivision container
lookups, 3 unknown-contains probes and 2 unknown-container probes — plus
the whole map. Consumed as `subdivision-containment-oracle.json` by
`rhoella-rs/tests/subdivision_containment.rs`,
`rhoella-ts/test_subdivision_containment.ts`, and
`rhoella-py/test_subdivision_containment.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.31**.

### The character fallbacks (`data/character-fallbacks.json`)

`rhoella#230` — the CLDR character fallback data, one global artifact
(2,940 bytes at CLDR 49) baked by `tools/bake_character_fallbacks.rb`
from `cldr-core` supplemental `characterFallbacks.json`
(`supplemental.characters.character-fallback`): the 169 code points
mapped to their ordered substitute strings — the fallback rendering when
the character cannot be displayed.

```json
{ "cldr_release": "49.0.0",
  "fallbacks": {
    "U+00AD": ["-"],
    "U+2015": ["—", "-"],
    "U+2019": ["'"],
    "U+00A9": ["(C)"],
    "U+058F": ["AMD"],
    "U+FF9E": ["゛"],
    "U+3000": ["  "],
    … 169 code points … } }
```

- 179 substitute strings in all (160 single, 8 pairs, 1 triple: `U+20B5`
  → `¢`, `Ȼ`, `GHS`); the keys are the `U+XXXX` code point form.
- `U+0000`/`U+0041`/`U+1F600` are not in the map (nil).

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.character_fallback("U+00AD")     # ["-"]
Rhoella.character_fallback("U+2015")     # ["—", "-"]
Rhoella.character_fallback("U+00A9")     # ["(C)"]
Rhoella.character_fallback("U+0000")     # nil
Rhoella.character_fallbacks.size         # 169
```

- `character_fallback(code)` — the ordered substitute strings for a
  `U+XXXX` code point; nil for an unknown code point.
- `character_fallbacks` — the whole 169-entry map.

**Oracle**: `tools/character_fallbacks_oracle.rb` — **173 cases**: the
169 code point lookups and 4 unknown-code probes — plus the whole map.
Consumed as `character-fallbacks-oracle.json` by
`rhoella-rs/tests/character_fallbacks.rs`,
`rhoella-ts/test_character_fallbacks.ts`, and
`rhoella-py/test_character_fallbacks.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.32**.

### The language matching (`data/language-matching.json`)

`rhoella#233` — the CLDR written language-matching data, one global
artifact (24,884 bytes at CLDR 49) baked by
`tools/bake_language_matching.rb` from `cldr-core` supplemental
`languageMatching.json` (`written-new`): the 381-rule matching table
(349 oneway), the 6 paradigm locales and the 4 match variables.

```json
{ "cldr_release": "49.0.0",
  "paradigm_locales": ["en", "en-GB", "es", "es-419", "pt-BR", "pt-PT"],
  "match_variables": { "$americas": "019", "$cnsar": "HK+MO",
                       "$enUS": "AS+CA+GU+MH+MP+PH+PR+UM+US+VI",
                       "$maghreb": "MA+DZ+TN+LY+MR+EH" },
  "match_variable_regions": { "$americas": ["003", "005", …, "US", "419"], … },
  "language_match": [
    { "desired": "nb", "supported": "no", "distance": 1 },
    { "desired": "gsw", "supported": "de", "distance": 4, "oneway": true },
    … 381 rules in table order …,
    { "desired": "*-*-*", "supported": "*-*-*", "distance": 4 } ] }
```

- **`language_match`** — the 381 rules in table order: `desired` →
  `supported` with a `distance` (1–80); the 349 `oneway: true` rules
  apply in the desired → supported direction only; patterns carry `*`
  wildcards and `$variable` / `$!variable` region sets; the level
  (language, script, region) is the pattern's field count
  (`*`, `*-*`, `*-*-*`).
- **`match_variable_regions`** — the variables expanded recursively over
  the territory containment (grouping children included): `$americas`
  (019) → 64 regions incl. `419`; `$enUS` → 10; `$maghreb` → 6;
  `$cnsar` → 2.
- **`paradigm_locales`** — the 6 paradigm locales.

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.language_match_distance("en-AU", "en-GB")     # 3
Rhoella.language_match_distance("en-US", "en-GB")     # 5
Rhoella.language_match_distance("es-419", "es-AR")    # 4
Rhoella.language_match_distance("zh-Hant", "zh-Hans") # 54
Rhoella.language_match_distance("nb", "no")           # 1
Rhoella.language_match_distance("und", "en")          # 134
Rhoella.language_matching["language_match"].length    # 381
```

- `language_match_distance(desired, supported)` — TR35's matching
  distance (MD): maximize both locales (Likely Subtags; `und` is not
  maximized), then per differing subtag in {language, script, region}
  add the first matching rule's distance (`*` wildcards; the variables
  expanded; oneway rules desired → supported). An Integer.
- `language_matching` — the whole baked record.

**Oracle**: `tools/language_matching_oracle.rb` — **2,601 cases**: the
51-locale probe set's ordered pairs (desired, supported) — plus the
whole record. Consumed as `language-matching-oracle.json` by
`rhoella-rs/tests/language_matching.rs`,
`rhoella-ts/test_language_matching.ts`, and
`rhoella-py/test_language_matching.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.33**.

### The grammatical features (`data/grammatical-features.json`)

`rhoella#236` — the CLDR grammatical-feature data, one global artifact
(10,928 bytes at CLDR 49) baked by `tools/bake_grammatical_features.rb`
from `cldr-core` supplemental `grammaticalFeatures.json`
(`grammaticalData`) and `gender.json` (`personList`): the 61
nominal-target locale records (49 with feature value lists; 12 listed
with no features), the 3 derivation records (root `und`, `de`, `fr`)
and the 55-locale person-list gender policy.

```json
{ "cldr_release": "49.0.0",
  "locales": {
    "de": { "grammatical_case": ["nominative", "genitive", "dative", "accusative"],
            "grammatical_gender": ["masculine", "feminine", "neuter"] },
    "ru": { "grammatical_case": [ … ],
            "grammatical_gender": ["masculine", "feminine", "neuter"],
            "units": { "grammatical_case": ["nominative", "accusative",
                                            "dative", "genitive",
                                            "prepositional", "instrumental"] } },
    "en": {},
    … 61 locale records … },
  "derivations": {
    "und": { "derive_compound": { "gender": { "per": "0", "power": "0",
                                              "prefix": "0", "times": "1" } },
             "derive_component": { "case": { "per": { "value0": "compound",
                                                      "value1": "nominative" }, … },
                                   "plural": { … } } },
    "de": { … }, "fr": { … } },
  "person_list_gender": { "af": "neutral", …, "el": "mixedNeutral", …,
                          "es": "maleTaints", … } }
```

- **`locales`** — the 61 nominal-target records: `grammatical_case`,
  `grammatical_gender`, `grammatical_definiteness` value lists (the
  CLDR `grammaticalCase` / `grammaticalGender` /
  `grammaticalDefiniteness` elements), the `scope="units"` restricted
  lists nested under `units` (present only where CLDR carries a
  scope=units element — an empty list where CLDR gives none; `de` and
  many others carry no `units` key). The 12 featureless locales (`af`,
  `en`, `fil`, `ja`, `ko`, `lo`, `ms`, `my`, `ne`, `th`, `vi`, `zh`)
  are the empty record `{}`.
- **`derivations`** — the `grammaticalDerivations` records for the root
  (`und`) and the two locale overrides (`de`, `fr`): `derive_compound`
  (the compound's gender derives from the first element `"0"` or second
  `"1"`, per `per`/`times`/`power`/`prefix`) and `derive_component`
  (the components' plural / case derive from `value0` / `value1`: the
  compound's own value `"compound"` or a literal category).
- **`person_list_gender`** — the `gender.json` `personList` policy per
  locale: `neutral` (28 locale keys), `mixedNeutral` (2: `el`, `is`),
  `maleTaints` (25; includes `zh` and `zh-Hant`).

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.grammatical_features("de")
# => {"grammatical_case" => ["nominative", "genitive", "dative", "accusative"],
#     "grammatical_gender" => ["masculine", "feminine", "neuter"]}
Rhoella.grammatical_features("ru")["units"]["grammatical_case"].length  # 6
Rhoella.grammatical_features("en")               # {}
Rhoella.grammatical_features("xx")               # nil
Rhoella.grammatical_derivations("de")["derive_compound"]["gender"]["times"]  # "1"
Rhoella.grammatical_derivations("es")            # == the root und record
Rhoella.person_list_gender("es")                 # "maleTaints"
Rhoella.person_list_gender("is")                 # "mixedNeutral"
Rhoella.person_list_gender("en")                 # "neutral"
Rhoella.person_list_gender("zh-Hant-TW")         # "maleTaints" (ladder)
```

- `grammatical_features(locale = "en-US")` — the locale's nominal
  grammatical-feature record through the subtag ladder (`de-AT` → `de`,
  `fil-PH` → `fil`, `zh-Hant-TW` → `zh`). `nil` for a locale the
  package lacks; `{}` for the featureless locales.
- `grammatical_derivations(locale = "en-US")` — the derivation record
  for the locale: its own record where CLDR carries one (`de`, `fr`),
  else the root `und` record. Never nil.
- `person_list_gender(locale = "en-US")` — the gender-list policy
  (`neutral` / `mixedNeutral` / `maleTaints`) through the ladder
  (`zh-Hant` carried separately). `nil` for a locale the table lacks.
- `grammatical_data` — the whole baked record.

**Oracle**: `tools/grammatical_features_oracle.rb` — **154 cases**: 76
`features` rows (the 61 baked locales + 15 ladder/probe locales), 11
`derivations` rows and 67 `person_list_gender` rows (the 55 baked + 12
probes) — plus the whole record. Consumed as
`grammatical-features-oracle.json` by
`rhoella-rs/tests/grammatical_features.rs`,
`rhoella-ts/test_grammatical_features.ts`, and
`rhoella-py/test_grammatical_features.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.34**.

### The emoji annotations (`data/annotations/<locale>.json`)

`rhoella#239` — the CLDR emoji annotation tables, the per-locale family
`data/annotations/<locale>.json` plus the family index
`data/annotations/manifest.json` (78 baked locales, 138,598 entries,
17,831,591 bytes at CLDR 49) baked by `tools/bake_annotations.rb` from
`cldr-annotations-full` (`annotations/<locale>/annotations.json`).

```json
{ "cldr_release": "49.0.0",
  "locale": "en",
  "annotations": {
    "😀": { "default": ["cheerful", "cheery", "face", "grin", "grinning",
                        "happy", "laugh", "nice", "smile", "smiling", "teeth"],
            "tts": ["grinning face"] },
    "👍": { "default": ["+1", "good", "hand", "like", "thumb", "up", "yes"],
            "tts": ["thumbs up"] },
    … 1,975 entries … } }
```

- **`annotations`** — emoji → `default` (the search keywords) and/or
  `tts` (the text-to-speech name); either field may be absent in a
  locale's entry. 65 of the 78 baked locales carry the complete
  1,975-entry map; 13 carry partial override maps (`en-AU` 310,
  `en-001` 492, `de-CH` 188, `es-419` 1,405, `es-MX` 860, `es-US` 992,
  `fr-CA` 1,220, `en-GB` 184, `en-IN` 102, `en-CA` 271, `mt` 1,272,
  `pt-PT` 1,664, `xh` 1,263).
- **The family index** `annotations/manifest.json` lists the sealed
  files (`artifacts` → sha256 + bytes); the package `manifest.json`
  seals `annotations/<locale>.json` and `annotations/manifest.json`.
- **The lookup ladder** — the remaining baked locales are not stored:
  they resolve through the subtag ladder (`en-US` → `en`, `de-AT` → `de`,
  `es-AR` → `es`, `fr-BE` → `fr`); `bo`, `eo` and `nb` carry no
  annotation data (nil).
- **The derived annotations** (`cldr-annotations-derived-full` — the
  composed emoji sequences) are not in this family.

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.emoji_annotation("😀")            # {"default" => [...], "tts" => ["grinning face"]}
Rhoella.emoji_annotation("👍", "de")      # the German record
Rhoella.emoji_annotation("😀", "en-AU")   # 😀 is not in the en-AU override → falls back to en
Rhoella.emoji_annotation("😃", "en-AU")   # localized en-AU record
Rhoella.emoji_annotation("x")             # nil (unknown emoji)
Rhoella.emoji_annotations("en").length    # 1975
Rhoella.emoji_annotations("en-US")        # == emoji_annotations("en") (ladder)
Rhoella.emoji_annotations("en-AU").length # 310 (the partial override map)
Rhoella.emoji_annotations("xx")           # nil
```

- `emoji_annotation(emoji, locale = "en-US")` — the annotation record
  for one emoji, with per-key ladder fallback: the locale's own map
  first, then each parent subtag map (`en-AU` → `en`); nil when no
  candidate carries the key (or for an unknown emoji).
- `emoji_annotations(locale = "en-US")` — the locale's own annotation
  map through the subtag ladder (the partial override map where CLDR
  carries one); nil for a locale the package lacks.

**Oracle**: `tools/annotations_oracle.rb` — **385 cases**: 97 `count`
rows (the 78 baked locales + 19 ladder/unknown probes) and 288
`annotation` rows (9 probe emoji × 32 locales) — plus the whole `en`
and `en-AU` maps. Consumed as `annotations-oracle.json` by
`rhoella-rs/tests/annotations.rs`,
`rhoella-ts/test_annotations.ts`, and
`rhoella-py/test_annotations.py`; the port fixtures are all-from-tag at
rhoella-cldr **v0.2.35**.

### The BCP 47 keyword registry (`data/bcp47-keywords.json`)

`rhoella#242` — the CLDR `cldr-bcp47` extension keyword registry, one
global artifact (83,100 bytes at CLDR 49) baked by
`tools/bake_bcp47_keywords.rb` from `cldr-bcp47/bcp47/*.json`: the 29
`u` extension keywords (`ca` calendar, `co` collation, `nu` number,
`tz` timezone, …) and the 8 `t` extension keywords (`d0`, `h0`, `i0`,
`k0`, `m0`, `s0`, `t0`, `x0`) — 1,080 values in all.

```json
{ "cldr_release": "49.0.0",
  "keywords": {
    "u": {
      "ca": { "description": "Calendar algorithm key", "alias": "calendar",
              "value_type": "incremental",
              "values": {
                "buddhist": { "description": "Thai Buddhist calendar" },
                "dangi": { "description": "Traditional Korean calendar", "since": "22.1" },
                "ethioaa": { "description": "…", "alias": "ethiopic-amete-alem" },
                "islamicc": { "description": "…", "alias": "islamic-civil",
                              "deprecated": true, "preferred": "islamic-civil" },
                … } },
      … 29 keys … },
    "t": { "m0": { "description": "Transform extension mechanism: …", "values": { … } }, … 8 keys … } } }
```

- **keyword**: `description`, optional `alias`, `value_type`, `since`
  and `deprecated`; the **`values`** table maps the value name to
  `description` and optional `alias`, `since`, `deprecated`,
  `preferred`, `iana` and `region`.
- `bcp47_keyword(key)` — the keyword record (looked up across the `u`
  then `t` tables); nil for an unknown key.
- `bcp47_keywords` — the whole baked map (`u` and `t` tables).

### The subdivision and zone aliases (`data/subdivision-zone-aliases.json`)

`rhoella#242` — the two CLDR alias tables `canonical_locale` does not
carry, one global artifact (10,762 bytes at CLDR 49) baked by
`tools/bake_subdivision_zone_aliases.rb` from `cldr-core` supplemental
`aliases.json` (`supplemental.metadata.alias`): the 147
`subdivisionAlias` entries (`cn11` → `cnbj`, `lud` → `lucl ludi lurd
luvd luwi`; reasons `deprecated`/`overlong`) and the 41 flat
`zoneAlias` ids (`Africa/Timbuktu` → `Africa/Bamako`, `America/Montreal`
→ `America/Toronto`, `CST6CDT` → `America/Chicago`, `SystemV/PST8` → …).

```json
{ "cldr_release": "49.0.0",
  "subdivision_aliases": { "cn11": { "replacement": "cnbj", "reason": "deprecated" },
                           "lud": { "replacement": "lucl ludi lurd luvd luwi",
                                    "reason": "deprecated" }, … } ,
  "zone_aliases": { "Africa/Timbuktu": { "replacement": "Africa/Bamako",
                                         "reason": "deprecated" }, … } }
```

- `subdivision_alias(code)` — the alias record (`replacement`,
  `reason`) or nil.
- `zone_alias(zone_id)` — the alias record (`replacement`, `reason`)
  or nil.

**Oracle**: `tools/bcp47_oracle.rb` — **232 cases**: 40 `keyword` rows
(the 37 keys + 3 unknown probes), 149 `subdivision_alias` rows (the 147
codes + 2 probes) and 43 `zone_alias` rows (the 41 zones + 2 probes) —
plus the whole `bcp47_keywords` record. Consumed as `bcp47-oracle.json`
by `rhoella-rs/tests/bcp47.rs`, `rhoella-ts/test_bcp47.ts`, and
`rhoella-py/test_bcp47.py`; the port fixtures are all-from-tag at
rhoella-cldr **v0.2.36**.

### The person names (`data/person-names/<locale>.json`)

`rhoella#245` — the CLDR person-name formats, the per-locale family
`data/person-names/<locale>.json` plus the family index
`data/person-names/manifest.json` (95 baked locales — `en-US` ladders to
`en`; 353,680 bytes at CLDR 49) baked by `tools/bake_person_names.rb`
from `cldr-person-names-full` (`personNames.json`).

- **the record** — `givenFirst` / `surnameFirst` locale lists, the
  default `formality` (`informal`/`formal`) and `length`
  (`medium`/`short`/`long`), `nativeSpaceReplacement` /
  `foreignSpaceReplacement`, the `initial` / `initialSequence`
  patterns, the `personName` graph and `sampleName`.
- **`personName` graph** — `{order: {length: {usage: {formality:
  pattern}}}}`: orders `givenFirst`, `surnameFirst` (and `sorting`),
  lengths `long`, `medium`, `short`, usages `referring`, `addressing`,
  `monogram`, formalities `formal`, `informal` (plus alt variants).
  en `givenFirst/medium/referring/informal` → `{given-informal}
  {surname}`.

The surfaces (Ruby names; the ports camelCase them):

```ruby
Rhoella.person_names("en")["formality"]   # "informal"
Rhoella.person_names("en-US")             # == person_names("en") (ladder)
Rhoella.person_names("xx")                # nil
Rhoella.person_name_order("en")           # "givenFirst"
Rhoella.person_name_order("ja")           # "surnameFirst"
Rhoella.person_name_pattern("en")         # "{given-informal} {surname}"
Rhoella.person_name_pattern("en", order: "givenFirst", length: "short",
                                   usage: "addressing", formality: "formal")
                                          # "{title} {surname}"
Rhoella.person_name_pattern("en", usage: "nope")  # nil
```

- `person_names(locale = "en-US")` — the record through the subtag
  ladder; nil for a locale the package lacks.
- `person_name_order(locale = "en-US")` — `givenFirst` or
  `surnameFirst` (the record's own locale list); nil unknown.
- `person_name_pattern(locale = "en-US", order: nil, length: nil,
  usage: nil, formality: nil)` — one pattern; defaults resolve to the
  locale's default order, its `length`, its `formality` and the
  `referring` usage; nil for a missing combination.

**Oracle**: `tools/person_names_oracle.rb` — **287 cases**: 101 `names`
rows (95 baked locales + 6 probes), 101 `order` rows and 85 `pattern`
rows (14 locales × 6 combos + 1 unknown locale) — plus the whole `en`
record under `person_names_en`. Consumed as `person-names-oracle.json`
by `rhoella-rs/tests/person_names.rs`, `rhoella-ts/test_person_names.ts`,
and `rhoella-py/test_person_names.py`; the port fixtures are all-from-tag
at rhoella-cldr **v0.2.37**.

### The BCP 47 `-u-` keyword parser (`Rhoella.locale_keywords`)

`rhoella#248` — no artifact: the parser reads the Unicode locale
extension from a locale id and resolves through the sealed
`bcp47-keywords.json` registry (v0.2.36). `locale_keywords(locale)`
returns the keyword map — `de-u-co-phonebk` → `{"co" => "phonebk"}`,
`en-US-u-ca-gregory-nu-latn` → `{"ca" => "gregory", "nu" => "latn"}`,
`ja-u-ca-japanese-co-kana`, `en-u-ca-islamic-civil` (multi-subtag
values joined with `-`), a valueless key (`de-u-kr`) → `true`; `nil`
when the locale carries no `-u-` extension (or the first extension
singleton is not `u` — `en-x-u-foo` → nil).

### The segmentations (`data/segmentations.json`)

`rhoella#249` — the CLDR `cldr-segments-full` segmentation metadata,
one global artifact (17,388 bytes at CLDR 49) for the 12 locales:
per locale the break-type records — `SentenceBreak` / `LineBreak` /
`WordBreak` / `GraphemeClusterBreak` — with the `standard` SentenceBreak
suppression list (the abbreviations that do not end a sentence),
the `variables` and the `segment_rules`.

```ruby
Rhoella.sentence_suppressions("en").length  # 151 (L.P., Alt., E.G., ...)
Rhoella.sentence_suppressions("de-AT").length # 241 (ladder to de)
Rhoella.sentence_suppressions("ja")         # nil (no SentenceBreak standard list)
Rhoella.segmentations("ja").keys            # ["LineBreak", "WordBreak"]
Rhoella.segmentations("xx")                 # nil
```

- `segmentations(locale = "en-US")` — the per-locale segmentation
  record through the subtag ladder; nil unknown.
- `sentence_suppressions(locale = "en-US")` — the SentenceBreak
  `standard` suppression list through the ladder; nil when absent.

### The units grammatical variants (`unit_gender`, `unit_grammatical_pattern`)

`rhoella#250` — the `units/<locale>.json` entries widened with the
per-unit grammatical `gender` (long form; 45 locales) and the
case-qualified `grammatical` patterns (`{case => {count category =>
pattern}}` — 15 case values across the data).

```ruby
Rhoella.unit_gender("length-kilometer", "de")          # "masculine"
Rhoella.unit_gender("duration-hour", "de")             # "feminine"
Rhoella.unit_gender("length-kilometer", "en")          # nil
Rhoella.unit_grammatical_pattern("length-kilometer", count: "other",
                                 locale: "de", grammatical_case: "dative")
# => "{0} Kilometern"
Rhoella.unit_grammatical_pattern("length-kilometer", count: "other",
                                 locale: "de", grammatical_case: "nope")
# => nil
```

- `unit_gender(unit, locale = "en-US", form: "long")` — the unit's
  grammatical gender from the form's entry; nil when absent.
- `unit_grammatical_pattern(unit, count:, locale: "en-US",
  form: "long", grammatical_case:)` — the case-qualified pattern for a
  count (a number or plural-category name, as `unit_pattern`); the
  `other` category is the fallback; nil when the locale/unit carries
  no such case pattern.

### The derived emoji annotations (`data/annotations-derived/<locale>.json`)

`rhoella#251` — the emoji annotation tables for the derived emoji
(skin-tone and gender sequences), the per-locale family
`data/annotations-derived/<locale>.json` plus the family index
`data/annotations-derived/manifest.json` (77 baked locales, 167,512
entries, 35,581,743 bytes at CLDR 49) baked by
`tools/bake_annotations_derived.rb` from `cldr-annotations-derived-full`
— `👋🏻` → `waving hand: light skin tone`.

```ruby
Rhoella.emoji_derived_annotations("en").length  # 2386
Rhoella.emoji_derived_annotations("en-AU").length # 670 (partial override map)
Rhoella.emoji_derived_annotation("👋🏻")          # {"default" => [...], "tts" => ["waving hand: light skin tone"]}
Rhoella.emoji_derived_annotation("😀")          # nil (a base-only emoji)
```

- `emoji_derived_annotation(emoji, locale = "en-US")` — the record
  with the per-key subtag-ladder fallback over the derived maps; nil
  when no candidate carries the key.
- `emoji_derived_annotations(locale = "en-US")` — the locale's derived
  map through the subtag ladder; nil for a locale the package lacks.

**Oracle**: `tools/extensions_oracle.rb` — **123 cases**: 14 `keywords`
rows, 22 `segmentations`, 22 `sentence_suppressions`, 7 `unit_gender`,
9 `unit_grammatical`, 7 `derived_count` and 42 `derived_annotation`
rows — plus the `en` segmentations record. Consumed as
`extensions-oracle.json` by `rhoella-rs/tests/extensions.rs`,
`rhoella-ts/test_extensions.ts`, and `rhoella-py/test_extensions.py`;
the port fixtures are all-from-tag at rhoella-cldr **v0.2.38**.

### The locale layout (`data/layout.json`)

`rhoella#259` — the locale's text-direction facts, one global artifact
(6,855 bytes at CLDR 49) for the 96 baked locales, from cldr-misc-full
`layout.json` through the subtag ladder: `character_order`
(`left-to-right` / `right-to-left`) and `line_order`
(`top-to-bottom`).

```ruby
Rhoella.locale_layout("en")   # {"character_order" => "left-to-right", "line_order" => "top-to-bottom"}
Rhoella.locale_layout("ar")   # {"character_order" => "right-to-left", "line_order" => "top-to-bottom"}
Rhoella.locale_layout("en-US") == Rhoella.locale_layout("en") # true
Rhoella.locale_layout("xx")   # nil
```

- `locale_layout(locale = "en-US")` — the record through the subtag
  ladder; nil for a locale the package lacks.

### The context transforms (`data/context-transforms.json`)

`rhoella#256` — the capitalization transform rules, one global artifact
(20,808 bytes at CLDR 49) for the 96 baked locales, from cldr-misc-full
`contextTransforms.json` through the subtag ladder: the usage →
context → transform map (`titlecase-firstword` / `no-change`), snake_case
keys (`calendar_field`, `month_format_except_narrow`, … × `stand_alone`
/ `ui_list_or_menu`). The 48 locales whose ladder declares none take
`{}`.

```ruby
Rhoella.context_transforms("fr")["languages"]["ui_list_or_menu"] # "titlecase-firstword"
Rhoella.context_transform("fr", "languages", "ui_list_or_menu")   # "titlecase-firstword"
Rhoella.context_transforms("ja")  # {} (no transforms declared)
Rhoella.context_transform("ja", "languages", "stand_alone") # nil
Rhoella.context_transforms("xx")  # nil
```

- `context_transforms(locale = "en-US")` — the record through the
  ladder; `{}` where the locale declares none; nil unknown locale.
- `context_transform(locale, usage, context)` — one transform string;
  nil when unlisted.

### The character labels (`data/character-labels.json`)

`rhoella#257` — the character-name vocabulary, one global artifact
(351,206 bytes at CLDR 49) for the 96 baked locales, from cldr-misc-full
`characterLabels.json`: the `labels` map (86 keys for `en` — `digits` →
"digit", `emoji` → "emoji", `african_scripts` → "African script", …) and
the `patterns` map (`{0} — all`, `{0}: {1}`, the pluralized
`strokes_count_*` templates), keys snake_cased.

```ruby
Rhoella.character_labels("en")["labels"]["digits"]          # "digit"
Rhoella.character_label("de", "digits")                     # "Ziffern"
Rhoella.character_label_pattern("en", "strokes_count_one")  # "{0} stroke"
Rhoella.character_label("en", "bogus")                      # nil
```

- `character_labels(locale = "en-US")` — the `{labels, patterns}` record
  through the ladder; nil unknown.
- `character_label(locale, key)` — one label; nil unknown key.
- `character_label_pattern(locale, key)` — one pattern; nil unknown.

### The typographic names (`data/typographic-names.json`)

`rhoella#258` — the typography vocabulary, one global artifact
(247,014 bytes at CLDR 49) for the 96 baked locales, from cldr-misc-full
`typographic.json`: `axis_names` (`ital`, `opsz`, `slnt`, `wdth`,
`wght`), `style_names` (`ital-subtype-1` → cursive, `opsz-subtype-12` →
text, …) and `feature_names` (`afrc`, `cpsp`, `dlig`, `frac`, …) — the
OpenType code keys stay verbatim bytes.

```ruby
Rhoella.typographic_name("en", "ital")            # "italic"
Rhoella.typographic_name("en", "ital-subtype-1")  # "cursive"
Rhoella.typographic_name("de", "ital")            # "Kursivstellung"
Rhoella.typographic_name("en", "bogus")           # nil
```

- `typographic_names(locale = "en-US")` — the record through the
  ladder; nil unknown.
- `typographic_name(locale, code)` — an axis, style or feature name;
  nil unknown code.

### The exemplar characters (`data/exemplar-characters.json`)

`rhoella#255` — the locale's character sets, one global artifact
(212,610 bytes at CLDR 49) for the 96 baked locales, from cldr-misc-full
`characters.json` through the subtag ladder: the snake_cased characters
record — `exemplar_characters` (the main set), `auxiliary`, `index`,
`numbers`, `numbers_auxiliary`, `punctuation`, `punctuation_auxiliary`,
`punctuation_person`, `ellipsis`, `nested_bracket_replacement`,
`more_information`, the lenient/stricter scope sets and
`datetime_type_digit_digit` — as CLDR's bracketed UnicodeSet strings.

```ruby
Rhoella.exemplar_characters("en")["exemplar_characters"]
# => "[a b c d e f g h i j k l m n o p q r s t u v w x y z]"
Rhoella.exemplar_characters("en-US") == Rhoella.exemplar_characters("en") # true
Rhoella.exemplar_characters("xx")   # nil
```

- `exemplar_characters(locale = "en-US")` — the characters record
  through the ladder; nil unknown.

**Oracle**: `tools/cldr_misc_oracle.rb` — **3,681 cases**: whole-record
rows for every baked locale (layout, context_transforms,
character_labels, typographic_names, exemplar_characters — 105 each
across 96 locales + 7 ladder rows + 2 unknown rows), the per-locale
lookups (context_transform 444, character_label 769,
character_label_pattern 1,462, typographic_name 481), and the unknown
key nils — consumed as `cldr-misc-oracle.json` by
`rhoella-rs/tests/cldr_misc.rs`, `rhoella-ts/test_cldr_misc.ts`, and
`rhoella-py/test_cldr_misc.py`; the port fixtures are all-from-tag at
rhoella-cldr **v0.2.39**.

### The compact decimal formats (`data/compact-decimals.json`)

`rhoella#254` — the compact decimal patterns, one global artifact
(138,147 bytes at CLDR 49) for the 96 baked locales, from
cldr-numbers-full `numbers.json`'s `decimalFormats-numberSystem-latn`:
per style (`short` / `long`) the magnitude → count → pattern map
(`1000` → `{"one" => "0K", "other" => "0K"}` short; `1000` →
`{"one" => "0 thousand", "other" => "0 thousand"}` long). The count keys
stay CLDR's own — the plural categories plus the literal `"1"` exception
(`fr` long 1000 → `"mille"`).

```ruby
Rhoella.compact_decimal_formats("en")["short"]["1000"]  # {"one" => "0K", "other" => "0K"}
Rhoella.compact_decimal_pattern("en", 1000)              # "0K"
Rhoella.compact_decimal_pattern("en", "1000000", count: "other", style: "long") # "0 million"
Rhoella.compact_decimal_pattern("en", "1000", count: "few")  # "0K" (other fallback)
Rhoella.compact_decimal_pattern("fr", "1000", count: "1", style: "long") # "mille"
Rhoella.compact_decimal_pattern("en", "1000", style: "medium") # nil
```

- `compact_decimal_formats(locale = "en-US")` — the `{short, long}`
  record through the ladder; nil unknown.
- `compact_decimal_pattern(locale, magnitude, count: "other",
  style: "short")` — one pattern; the count falls back to `other` where
  the magnitude has no entry for it; nil for an unknown style, magnitude
  or locale. The pattern is config: the number itself renders on the
  host (plurimath).

### The currency spacing (`data/currency-spacing.json`)

`rhoella#260` — the currency spacing rules, one global artifact
(21,639 bytes at CLDR 49) for the 96 baked locales, from
cldr-numbers-full `numbers.json`'s
`currencyFormats-numberSystem-latn.currencySpacing`: `before_currency`
and `after_currency`, each `currency_match`, `surrounding_match` and
`insert_between`.

```ruby
Rhoella.currency_spacing("en")["before_currency"]
# => {"currency_match" => "[[:^S:]&[:^Z:]]", "surrounding_match" => "[:digit:]", "insert_between" => "\u00A0"}
Rhoella.currency_spacing("xx")   # nil
```

- `currency_spacing(locale = "en-US")` — the record through the ladder;
  nil unknown.

### The numbering-system symbols (`data/numbering-system-symbols.json`)

`rhoella#262` — the per-numbering-system symbol records, one global
artifact (22,029 bytes at CLDR 49): every `symbols-numberSystem-<ns>`
system each baked locale's numbers.json carries (112 system records
across the 96 locales; 16 locales carry two — `ar` arab + latn, `zh`
hanidec + latn, `hi` deva + latn, …), each in the number-symbols record
shape — the five symbols plus the decimal, percent and currency
standard patterns.

```ruby
Rhoella.number_symbols_for("en")["symbols"]["decimal"]      # "."
Rhoella.number_symbols_for("ar", "arab")["symbols"]["decimal"] # "٫"
Rhoella.number_symbols_for("hi", "deva")["decimal_pattern"]   # "#,##,##0.###"
Rhoella.number_symbols_for("en", "arab")   # nil
```

- `number_symbols_for(locale, numbering_system = "latn")` — the record
  through the ladder; nil for an unknown system or locale.

**Oracle**: `tools/numbers_families_oracle.rb` — **738 cases**:
compact_decimal_formats 105 (96 locales + 7 ladder + 2 unknown),
compact_decimal_pattern 406 (the other rows at 1000/1000000 × short/long
per locale, the fallback/fr samples, the nils), currency_spacing 105,
number_symbols_for 122 (every system record + the unknown system) —
consumed as `numbers-families-oracle.json` by
`rhoella-rs/tests/numbers_families.rs`, `rhoella-ts/test_numbers_families.ts`,
and `rhoella-py/test_numbers_families.py`; the port fixtures are
all-from-tag at rhoella-cldr **v0.2.40**.

### The regional-grouping scope (`data/rg-scope.json`)

`rhoella#261` — the CLDR regional-grouping scope table, one global
artifact (1,566 bytes at CLDR 49) from the CLDR repository's
`common/supplemental/rgScope.xml` — an **XML-only supplemental**, not
projected into cldr-json (the first source that requires the CLDR
repository XML; the bake reads it from the cache, `rgScope-<release>.xml`).
The 16 ordered `<rgPath>` XPath declarations name the region-grouped
value arrays (`currencyData/fractions`, `calendarPreferenceData`,
`weekData`, `timeData`, `measurementData`, `unitPreferenceData`).

```ruby
Rhoella.rg_scope.length   # 16
Rhoella.rg_scope.first
# => "//supplementalData/currencyData/fractions/info[@iso4217='#'][@digits='*'][@rounding='*'][@cashDigits='*'][@cashRounding='*']"
```

- `rg_scope` — the ordered path list (frozen). No locale dimension.

**Oracle**: `tools/rg_scope_oracle.rb` — the 16-path list, consumed as
`rg-scope-oracle.json` by `rhoella-rs/tests/rg_scope.rs`,
`rhoella-ts/test_rg_scope.ts`, and `rhoella-py/test_rg_scope.py`; the port
fixtures are all-from-tag at rhoella-cldr **v0.2.41**.

### The error law (two tiers, exactly)

| tier | condition | behavior |
|---|---|---|
| **nil** (lookup miss) | the locale (through the ladder) is not in the package; the code/unit-carrying accessor's specific value is absent (`date_skeleton` with an unknown skeleton, `relative_date` with an offset the locale lacks) | return `nil` / `None` / `null` |
| **loud `CldrError`** | no data package at all; a broken package (no manifest); a checksum mismatch; an artifact missing from the manifest; an unknown **form** (`long/short/narrow`, `standard/narrow`), **kind** (`date/time/datetime`, `full/long/medium/short`, display-name kind), **calendar** (anything outside the seventeen baked CLDR calendars), **time-zone width** (`long/short`) or **name kind** (`generic/standard/daylight`), **direction** (`future/past`), **style**, **conjunction**, **field** (date fields), **compound** (`per/times/power2/power3`), **plural category** name; a unit or currency the package does not carry; an unknown RBNF ruleset | raise `CldrError` naming the input and the valid set |

The shape of the law: **locateness is quiet, vocabulary is loud.** A consumer
passing locale `"xx"` gets `nil` (it may fall back however it likes); a
consumer passing `form: "compact"` gets an exception, because there is no
correct behavior to guess. Two deliberate exceptions sharpen the rule:

- `unit_name`/`unit_pattern` for a unit the package does not carry is **loud** —
  there is no English fallback for a missing unit; a silent nil would render an
  unlocalized pattern downstream.
- The Fluent functions (`NUMBER` with `locale:`) are loud for a locale the
  package lacks — inside a render there is no caller to hand a nil to.

### Port loader seams

The production core (`rhoella-rs`) reads the same directory through its own
loader (`src/cldr.rs`): `load_cldr_data(path)` seeds an explicit directory,
`RHOELLA_CLDR_DATA` is honored, and the Ruby binding's `Native.set_data_dir`
seeds it before a bound call because the core knows nothing of installed gems.
Every artifact read re-verifies the seal. The TS (`src/cldr.ts`) and Python
(`rhoella/cldr.py`) readers are **pure TS/Py, not bindings** — they mirror the
same resolution order, seal verification, ladder and error law against their
own registries (`useNodeCldrData(dir)` / `load_cldr_data(path)` /
`set_cldr_data(reader)`), because the browser build cannot load a napi addon
and pure-Python is a supported fallback lane.

## The bake pipeline

Baking is offline tooling run on the owner's machine; CI verifies only.

### The one-command re-bake (rhoella/rhoella#263)

```bash
cd rhoella-cldr
ruby tools/bake_all.rb                  # the entire pipeline, in the canonical order
ruby tools/bake_all.rb --report         # ... and print the delta summary
ruby tools/bake_all.rb --no-check       # a real re-bake (skip the clean-diff gate)
```

`bake_all.rb` runs `bake_cldr.rb` first (it rewrites `manifest.json` with
the base families), then every family bake tool in sorted order (each
merges its artifacts into the manifest), then `bake_delta.rb` **twice**
(the first run lists the just-dropped `delta.json` entry under removed;
the second settles it), then `bake_crate_payload.rb`, then
`verify_cldr.rb`. `bake_delta.rb` writes the manifest with its artifacts
sorted by path (the canonical order), so a re-bake of the pinned release
reproduces the committed seal byte for byte: the default run exits
non-zero when `git status --porcelain -- data rust/payload.tar.zst` is not
empty. The CI workflow `.github/workflows/bake-repro.yml` runs the same
rehearsal on a schedule (weekly) and on dispatch, fetching the pinned
CLDR 49 archives (cldr-json full zip, cldr-common zip, UCA allkeys +
UnicodeData, the rgScope XML) into the cache first.

The individual tools remain runnable for one family at a time; after ANY
bake run `ruby tools/bake_delta.rb`, then `ruby tools/verify_cldr.rb`.
Order is load-bearing: `bake_cldr.rb` rewrites `manifest.json` with **only
the base families** (plural-rules, calendars, rbnf, list-patterns,
number-symbols), so every family bake must re-run after it. The collation
bake needs the UCA `allkeys.txt`, `UnicodeData.txt` and the cldr-common
zip in the offline cache (`tools/cache_dir.rb` resolves
`RHOELLA_CACHE_DIR` → OS cache dir); `bake_rg_scope.rb` needs the CLDR
repository's `rgScope-<release>.xml`. Never hand-edit a file under
`data/`.

### The CLDR 50 migration checklist

1. Bump `CLDR_RELEASE` (the one constant, `tools/bake_cldr.rb`; env
   override) and the source pins the tools name (`UCA_VERSION`; the
   rgScope URL's release branch; the archive URLs in
   `.github/workflows/bake-repro.yml`).
2. Fetch the new release archives into the cache (cldr-json full zip,
   cldr-common zip, UCA allkeys / UnicodeData, rgScope.xml).
3. `ruby tools/bake_all.rb --no-check --report` — every tool re-bakes; a
   missing source file or a shape change fails loudly; `--report` prints
   the delta summary (added / removed / changed artifacts) against the
   previous release.
4. Read the delta: every removed / changed artifact is a behaviour
   change.
5. `ruby tools/verify_cldr.rb` must pass; commit `data/` +
   `rust/payload.tar.zst`.
6. Release `rhoella-cldr` (`next_version`), then the wrapper releases
   (crates / npm / PyPI) and the sync PR.
7. Re-vendor in `rhoella` (all-from-tag), regenerate the family oracles
   (`tools/*_oracle.rb`), bump the four legs, update the docs and the
   website versions page.

The named-collation-variant trap lives in `bake_collation.rb`:
`EXTRA_VARIANTS = %w[de-u-co-phonebk]` bakes German phonebook (DIN 5007-2,
ä = ae) alongside the per-locale default tailorings, addressable as locale
`"de-u-co-phonebk"`.

## The embed pipeline (how the four legs stay identical)

1. **Ruby reference** (`rhoella`): the monorepo vendors a dev/test fixture at
   `vendor/cldr/`, pinned to a `rhoella-cldr` tag via CI's `CLDR_PACKAGE_REF`
   (currently `v0.2.27`). The gate is `diff -r -x .git testsuite ../rhoella-testsuite`
   and a fixtures-verify against the vendor. **Trap:** the vendor must be
   ALL-FROM-TAG — the cldr release follow-up re-bakes `delta.json` on main
   after the tag, so main's manifest+delta differ from the tag's; vendor the
   tag's `manifest.json` AND `delta.json` together (a split vendor fails the
   seal locally AND the gate).
2. **Rust core** (`rhoella-rs`): integration tests point `load_cldr_data` at a
   fixture directory; family oracles are generated from the Ruby reference and
   committed under `tests/`.
3. **TS** (`rhoella-ts`): the pure reader resolves a directory; the napi addon
   shares the Rust core.
4. **Python** (`rhoella-py`): the pure reader plus the PyO3 addon; the addon is
   optional and `_native_call` falls back to pure Python when absent.
5. **Conformance** lives in ONE place: `rhoella-testsuite` (a published
   snapshot; `manifest.json` + `semantics/` vectors + `upstream/` Fluent
   fixtures). Sibling legs vendor it pinned to `TESTSUITE_REF` in CI; the
   vendored `testsuite/VERSION` must equal the snapshot's.

A family change therefore travels: bake in `rhoella-cldr` → tag the package →
re-vendor in `rhoella` (all-from-tag) → regenerate oracles from the Ruby
reference → port implementations + tests → releases bottom-up
(core → bindings/wrappers).

## Versioning and release

The package versions independently (`0.2.10` at the relative-dates wave). The
gem declares `rhoella-cldr >= 0.2.7` style floors in its docs (a runtime
dependency is NOT declared — the package is optional). Release flow
(trap chain, learned over the 0.2.7–0.2.10 waves): feature PR → release
dispatch → hand-open the `release/vX.Y.Z` PR (`GITHUB_TOKEN` cannot create
PRs) → merge (tag fires, OIDC trusted publishing) → ONE follow-up PR (delta
re-bake + crate manifest/lock + `package.json` + `pyproject.toml` version
syncs) → dispatch the npm/PyPI/crates releases → hand-create the GitHub
Release with the `delta_report.rb` section appended.

## Acceptance

1. `tools/verify_cldr.rb` passes: every manifest entry loads and hashes true;
   disk inventory ⊆ manifest; every artifact validates against its family
   JSON Schema in `schemas/` (`tools/schema_check.rb`).
2. Every loader read verifies the seal (the checksum-mismatch spec loads a
   corrupted fixture and asserts the exact message).
3. The resolution-order spec exercises: explicit path wins, ENV fallback, gem
   fallback, broken-path loudness, total absence → the install hint.
4. The ladder spec pins `"en-AU"→"en"`, `"zh-Hant-TW"→"zh-Hant"`, `"no"→nil`
   per family.
5. The ports' loaders reproduce messages byte-identically (`parse-errors.json`
   pins parser text; the cldr error vectors pin these).

## Not in scope

- Serving data over a network, partial packages, or per-family packages: the
  seal is one directory, one manifest, all-or-nothing.
- Mutable/user-supplied locale data: `RULES`-style override tables exist only
  where the domain model has a pluggability contract (`PluralRules::RULES`);
  the package itself is read-only by construction.
- CLDR's `root` calendar symbols and RBNF duration/numbering-system rulesets:
  not baked, not read, not specified here.
