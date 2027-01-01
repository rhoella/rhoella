# Migrating from twitter_cldr to rhoella

A migration guide for Ruby applications and gems on
[twitter_cldr](https://github.com/twitter/twitter-cldr-rb) 6.x moving to
`rhoella` + the sealed `rhoella-cldr` data package. Metanorma's localization
layer made this move — from twitter_cldr to rhoella with rhoella-cldr — and
this repository's equivalence sweep (`ruby tools/verify_cldr.rb --twitter`,
local; twitter_cldr is not a dependency) pins the retirement evidence: for
the gate locales, RBNF spellout/ordinals, calendar symbols, plural
categories and list patterns are byte-identical against twitter_cldr 6.14
(the gate exit code is 1 on any byte difference; the sweep skips locales
twitter_cldr does not carry).

Two things change in kind, not just in API:

1. **The data is a sealed package, not code.** twitter_cldr embeds
   CLDR-derived resource files in the gem; rhoella ships code only and reads
   locale data from the optional `rhoella-cldr` gem (any sealed package
   directory: `Rhoella::Cldr.data_path =`, the `RHOELLA_CLDR_DATA`
   environment variable, or the installed `rhoella-cldr` gem, resolved in
   that order). Every artifact is SHA-256 verified against `manifest.json` on
   read; a tampered or missing package raises `Rhoella::CldrError`. No ICU
   is needed at runtime.
2. **The number boundary (rhoella/rhoella#36).** Numbers *render* in
   [plurimath](https://github.com/plurimath/plurimath) (the STEM algorithm
   and the publication conventions). Rhoella owns the CLDR number *config*
   (`number_symbols`, `number_format`, `number_patterns`, the numbering
   systems, the compact-decimal formats) and the localized vocabulary
   (units, currencies, dates, names, collation, transforms, segmentation,
   unit conversion), and it renders numbers **inside messages** through the
   Fluent `NUMBER`/`DATETIME`/`SPELLOUT`/`ORDINAL`/`LIST` functions and the
   MessageFormat 2 `:number`/`:currency`/`:date`/… functions. twitter_cldr's
   number formatters (`1337.localize(:es).to_s`, `to_currency`, `to_percent`,
   `to_decimal`, and `LocalizedNumber` in general) therefore have **no
   one-to-one rhoella replacement**: the formatting call moves to plurimath,
   and the locale data that renderer needs comes from rhoella.

## Install and wire the data

```ruby
# Gemfile
gem "rhoella"
gem "rhoella-cldr"   # the sealed CLDR 49.1 package (optional until you need locale data)
```

```ruby
require "rhoella"

# Optional explicit package directory (otherwise the installed rhoella-cldr
# gem or RHOELLA_CLDR_DATA is used):
# Rhoella::Cldr.data_path = "/path/to/a/rhoella-cldr/data"
```

The published platform gems carry the Rust core (magnus extension,
precompiled for Ruby 3.2–4.1); without the extension the pure-Ruby
reference runs. `RHOELLA_ENGINE=ruby` forces the reference.

## API correspondence

The twitter_cldr column names the public API of twitter_cldr 6.x; the
rhoella column names the surface verified in this repository's reference
(`reference/ruby/rhoella.rb`, `docs/*.md`).

### Numbers (config — rendering moves to plurimath)

| twitter_cldr 6.x | rhoella |
|---|---|
| `1337.localize(:es).to_s`, `.to_decimal.to_s`, `.to_currency.to_s`, `.to_percent.to_s`, `TwitterCldr::Localized::LocalizedNumber` | **plurimath** renders the number. Rhoella supplies the data: `Rhoella.number_symbols("es")` (decimal, group, minus/plus, percent), `Rhoella.number_format("es")` (grouping sizes, `patterns.{decimal,percent,currency}`), `Rhoella.number_patterns("es")` (scientific, rational, misc), `Rhoella.number_symbols_for(locale, numbering_system)`, `Rhoella.default_numbering_system(locale)`, `Rhoella.numbering_systems` |
| `2337.localize.to_decimal.to_s(format: :short)` (compact) | `Rhoella.compact_decimal_formats(locale)`, `Rhoella.compact_decimal_pattern(locale, magnitude, count:, style: "short"\|"long")` |
| `123.localize.spellout` (`LocalizedNumber#spellout`) | `Rhoella.spellout(123, locale: "en-US")` — `"one hundred twenty-three"` |
| `123.localize.to_rbnf_s("SpelloutRules", "spellout-ordinal")` | `Rhoella.ordinal(123, locale: "en-US")` or `Rhoella.spellout(123, locale: "en-US", ruleset: "spellout-ordinal")`; discover rulesets with `Rhoella.rbnf_rulesets(locale)` |
| `TwitterCldr::Shared::Currencies` | `Rhoella.currency_name(code, locale)`, `Rhoella.currency_symbol(code, locale, form: "standard")` (e.g. `"€"` for EUR), `Rhoella.currency_pattern(code, count:, locale:)`, `Rhoella.currency_fraction(code)`, `Rhoella.currency_spacing(locale)` |
| Unsupported | currency *rendering* the same way as all numbers — plurimath; rhoella supplies names/symbols/patterns/fractions |

Inside messages, the same rules apply:

```ruby
# Fluent
pattern = "total = { NUMBER($n, locale: \"es\", style: \"currency\", currency: \"EUR\") }"
# or let the locale come from NUMBER($n, locale: ...) / the MF2 :currency function
```

### Plural rules and plurals

| twitter_cldr 6.x | rhoella |
|---|---|
| `1.localize(:ru).plural_rule` → `:one` | `Rhoella.plural_category(1, "ru")` → `"one"` (`"few"` for 2, `"many"` for 5; pass `:ordinal` as the third argument for ordinals) |
| `TwitterCldr::Formatters::Plurals::Rules.rule_for(1, :ru)` | `Rhoella.plural_category(1, "ru")` |
| `TwitterCldr::Formatters::Plurals::Rules.all_for(:ru)` | the categories come from `Rhoella::Cldr.plural_rules(locale, type: :cardinal\|:ordinal)` (the baked CLDR rule table); `Rhoella::PluralRules.category(number, locale, type)` is the engine |
| `1.localize(:de).pluralize(...)` (ICU-style plural strings) | write the message in Fluent (`{ $count -> [one] … *[other] … }`) or MessageFormat 2 (`.input {$count :number} .match $count …`); an ICU MessageFormat 1 string can be converted with `Rhoella::Migrate.icu_mf1(source, format: :mf2)` / the `rhoella migrate icu-mf1` CLI (`docs/icu-mf1-migration.md`) — or convert the catalog directly |
| — | plural *ranges*: `Rhoella.plural_range(start, stop, locale)` (no twitter_cldr equivalent) |

```ruby
require "rhoella"

bundle = Rhoella::Bundle.new(locales: ["ru"]).add_resource(<<~FTL)
  items = { $count ->
      [one] { $count } предмет
      [few] { $count } предмета
     *[other] { $count } предметов
  }
FTL
bundle.format("items", "count" => 1)   # => "1 предмет"
```

(The bundle's `use_isolating:` defaults to `false`; hosts that want fluent's
bidi isolation pass `use_isolating: true`.)

### Lists

| twitter_cldr 6.x | rhoella |
|---|---|
| `["a", "b", "c"].localize(:en).to_sentence` | `Rhoella.list(["a", "b", "c"], locale: "en-US")` → `"a, b, and c"` |
| `TwitterCldr::Formatters::ListFormatter.new(:en)` | `Rhoella.list(items, locale:, conj: "and"\|"or", style: "standard"\|"short"\|"narrow")`; in Fluent `LIST($items, locale: …, type: "conjunction"\|"disjunction", style: …)` |

### Dates, times, relative time, time zones

rhoella carries the CLDR date/time *data* and renders dates inside messages
through the Fluent `DATETIME` builtin and the MF2 `:date`/`:time`/`:datetime`
functions; it is not a general date-formatting library for arbitrary Ruby
`Time` objects outside messages.

| twitter_cldr 6.x | rhoella |
|---|---|
| `DateTime.now.localize(:es).to_short_s`, `.to_long_s` …, `TwitterCldr::Localized::LocalizedDateTime` | `Rhoella.date_pattern(locale, kind: "date"\|"time"\|"datetime", format: "short"\|"medium"\|"long"\|"full")` gives the locale's CLDR pattern (placeholders for the host to fill); `Rhoella.date_skeleton(locale, "yMMMd")` resolves a skeleton; in a message `DATETIME("2026-12-30", dateStyle: "medium")` (Fluent, UTC ISO-8601 input) or `{$d :date}` / `{$d :time}` in MF2 |
| Calendar data (`TwitterCldr.get_locale_resource(:en, "calendars")`) | `Rhoella.calendar_symbols(locale, calendar: :gregorian)` and the sixteen non-gregorian calendars (`calendar: :buddhist` …); `Rhoella.calendar_preference(locale)`, `Rhoella.week_data(locale)`, `Rhoella.day_period_rules(locale)`, `Rhoella.day_period(time, locale:)`, `Rhoella.time_data(locale)` (hour cycles) |
| `(DateTime.now - 1).localize.ago.to_s` → `"1 day ago"`, `.until` | `Rhoella.relative_date("day", "-1")` → `"yesterday"`, `Rhoella.relative_date("day", "0")` → `"today"` (the exact relative words); `Rhoella.relative_time_pattern("day", count: 1, locale: "en-US", direction: :future)` → `"in {0} day"` (a template with `{0}`); `Rhoella.date_field_name(field, locale)` |
| Date interval formatting | `Rhoella.date_interval_patterns(locale, skeleton)`, `Rhoella.date_interval_pattern(locale, skeleton, greatest_difference)`, `Rhoella.interval_format_fallback(locale)` |
| `with_timezone` / `TwitterCldr::Timezones::Timezone` | `Rhoella.time_zone_name(zone, locale:, width:, kind:)`, `Rhoella.time_zone_exemplar_city(zone, locale:)`, `Rhoella.metazone_name(metazone, locale:, width:, kind:)`, `Rhoella.time_zone_formats(locale)`, `Rhoella.time_zone_metazone(zone)`; in a message, `DATETIME(…, timeZoneName: "short")` renders the UTC zone name |

### Units

| twitter_cldr 6.x | rhoella |
|---|---|
| CLDR unit formatting (units resource; `LocalizedNumber` units) | `Rhoella.unit_name(unit, locale:, form: "long"\|"short"\|"narrow")` → `"kilometers"`, `Rhoella.unit_pattern(unit, count:, locale:, form:)` → `"{0} kilometers"`, `Rhoella.unit_compound_pattern`, `Rhoella.unit_sequence(items, locale:, form:)`, `Rhoella.duration_pattern(type, locale)`, `Rhoella.coordinate_unit_name` / `coordinate_unit_pattern`; unit ids are CLDR ids (`"length-kilometer"`), with the `unit_gender` / `unit_grammatical_pattern` vocabulary |
| — | `Rhoella.unit_preferences(locale)` / `Rhoella.unit_preference(category, locale:, usage:)` (territory-preferred units), `Rhoella.convert_unit(value, from:, to:)`, `Rhoella.convert_unit_to_parts(...)`, `Rhoella.convert_unit_to_preferred(value, from:, locale:, usage:)`, `Rhoella.unit_quantity(unit)` (no twitter_cldr equivalent) |

### Collation

| twitter_cldr 6.x | rhoella |
|---|---|
| `TwitterCldr::Collation::Collator.new(:en).compare(a, b)` | `Rhoella::Collation.compare(a, b, locale: "en")` → `-1 \| 0 \| 1` (e.g. `compare("résumé", "resume", locale: "en")` → `1`) |
| `.sort(array)` | `array.sort { \|a, b\| Rhoella::Collation.compare(a, b, locale: locale) }` |
| `.get_sort_key(string)` | `Rhoella::Collation.sort_key(str, locale: locale)` → binary `String` |
| — | `Rhoella::Collation.search(haystack, needle, locale: …)` (collation-based search); runtime options (`strength`, `case_first`, `case_level`, `numeric`, `ignore_punctuation`) on `compare` / `sort_key` / `search` (`docs/collation.md`) |

### Transliteration, segmentation, Unicode sets

| twitter_cldr 6.x | rhoella |
|---|---|
| `TwitterCldr::Transforms::Transliterator.transliterate(text, source, target)` | `Rhoella.transliterate(text, "Cyrillic-Latin")` → `"Privet"` for `"Привет"` (CLDR transform ids); `Rhoella.transform_lookup(id)`, `Rhoella.transforms`; 285 of CLDR's 380 transforms are supported, the rest are documented (`docs/transforms.md`) |
| `TwitterCldr::Segmentation` (grapheme / word / line / sentence) | `Rhoella.grapheme_boundaries(text, locale:)`, `word_boundaries`, `sentence_boundaries`, `line_break_opportunities`, `segment(text, kind, locale:)` — UAX #29/#14 over the sealed CLDR 49.1 rules and UCD 18.0.0 properties (`docs/segmentation.md`) |
| TwitterCldr Unicode regular expressions (`UnicodeRegex`) | not a general-purpose regex engine: rhoella's UnicodeSet subset is internal to transforms and segmentation (`docs/segmentation.md`, "The UnicodeSet subset and UTS #61"). Keep a regex gem for Unicode regular expressions |

### Names and locale data

| twitter_cldr 6.x | rhoella |
|---|---|
| Language / territory / script names, `TwitterCldr::Shared::Territories`, `Languages` | `Rhoella.display_name(code, locale:, kind: :language\|:script\|:territory\|:currency\|:key\|:type)` → `"French"` for `fr`; `Rhoella.subdivision_names(locale)` / `subdivision_name(code, locale:)`; `Rhoella.locale_display_pattern(locale)`, `Rhoella.territory_contains(code)`, `Rhoella.territory_containers(code)`, `Rhoella.language_matching`, `Rhoella.canonical_locale(locale)`, `Rhoella.maximize_locale` / `minimize_locale`, `Rhoella.parent_locale(locale)` |
| `TwitterCldr::Shared::PostalCodes`, `PhoneCodes` | not provided — the sealed package does not bake postal-code or phone-code rules |
| `TwitterCldr::Tokenizers` / `Parsers` / `DataReaders` (internals) | no replacement needed; rhoella's surfaces are the public API above plus the message engine |

## Before / after

```ruby
# Before — twitter_cldr 6.x
require "twitter_cldr"
1.localize(:ru).plural_rule                       # => :one
123.localize.spellout                             # => "one hundred twenty-three"
["a", "b", "c"].localize(:en).to_sentence         # => "a, b, and c"
TwitterCldr::Collation::Collator.new(:en).compare("résumé", "resume") # => 1
1337.localize(:es).to_currency.to_s(currency: "EUR")  # number rendering — now plurimath

# After — rhoella + rhoella-cldr
require "rhoella"
Rhoella.plural_category(1, "ru")                  # => "one"
Rhoella.spellout(123, locale: "en-US")            # => "one hundred twenty-three"
Rhoella.list(["a", "b", "c"], locale: "en-US")    # => "a, b, and c"
Rhoella::Collation.compare("résumé", "resume", locale: "en") # => 1
Rhoella.currency_symbol("EUR", "en")              # => "€"  (the config; plurimath renders the amount)
```

Message catalogs: move to Fluent (`.ftl`) or MessageFormat 2. ICU
MessageFormat 1 strings convert mechanically:

```ruby
Rhoella::Migrate.icu_mf1("{count, plural, one {# item} other {# items}}").text
# => ".input {$count :number}\n.match $count\none {{$count} item}\n* {{$count} items}"
```

(or `rhoella migrate icu-mf1 catalog.json --format mf2` from the command
line; `rhoella-rs` 0.3.80 and later carries the same subcommand in the
standalone binary).

## Migration checklist

1. Add `rhoella` (and `rhoella-cldr` when locale data is needed) to the
   Gemfile; remove `twitter_cldr`.
2. Replace `localize(...)` number formatting with plurimath, feeding it the
   locale's number config from rhoella (`number_symbols`, `number_format`,
   `compact_decimal_formats`, `currency_*`, `unit_*`).
3. Replace `plural_rule` / `Rules.rule_for` with `Rhoella.plural_category`;
   replace pluralized message strings with Fluent selects or MF2 `.match`
   (convert ICU MF1 with `Rhoella::Migrate.icu_mf1` / `rhoella migrate icu-mf1`).
4. Replace list / RBNF spellout / ordinal calls with `Rhoella.list`,
   `Rhoella.spellout`, `Rhoella.ordinal`.
5. Replace date/time/interval/timezone data lookups with `date_pattern` /
   `date_skeleton` / `calendar_symbols` / `relative_date` /
   `time_zone_name` (or render inside messages with `DATETIME` / `:date`).
6. Replace `Collator` with `Rhoella::Collation.compare` / `sort_key` /
   `search`; transliteration with `Rhoella.transliterate`; segmentation with
   the `*_boundaries` surfaces.
7. Pin the retirement evidence locally: `ruby tools/verify_cldr.rb --twitter`
   (needs the `twitter_cldr` gem installed temporarily, 6.14) compares the
   gate locales byte-for-byte before you delete the old dependency.

## Related

- [locale-data-package.md](locale-data-package.md) — the sealed package,
  resolution order and checksum model.
- [number-format.md](number-format.md) — the number-boundary ruling and the
  `NUMBER`/`DATETIME`/`SPELLOUT`/`ORDINAL`/`LIST` registry.
- [collation.md](collation.md), [transforms.md](transforms.md),
  [segmentation.md](segmentation.md), [units-and-currencies.md](units-and-currencies.md),
  [dates.md](dates.md), [locale-surfaces.md](locale-surfaces.md).
- [icu-mf1-migration.md](icu-mf1-migration.md) and
  [mf2-migration.md](mf2-migration.md) — the message-format migration
  guides.
