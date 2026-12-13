# Runtime contract

The Ruby reference (`reference/ruby/rhoella.rb`) is the arbiter. This is the
public surface each runtime exposes; the conformance vectors pin behavior.

## Core

| Surface | Ruby | Rust | TypeScript | Python |
|---|---|---|---|---|
| `parse(source)` → messages | `Rhoella::Parser.parse` | `rhoella::parse` | `parse` | `parse` |
| `parseWithJunk(source)` → `{messages, junk}` | — (reference drops junk) | — (reference-shaped) | `parseWithJunk` | `parse_with_junk` |
| `Message` | `id`, `pattern`, `attributes`, `references` | `id`, `pattern`, `attributes`, `references` | `id`, `pattern`, `attributes`, `references()` | `id`, `pattern`, `attributes`, `references` |
| `Bundle` | `add_resource`, `register`, `format(id, vars, attr)` | `Bundle::new/add_resource/format` | `Bundle` | `Bundle` |
| raw pattern format | `Rhoella.format(pattern, vars, messages, options)` | `format`, `format_with_locale`, `format_with_options` | `format` (engine), napi raw entry points | `format` (engine), PyO3 raw entry points |
| options | `locale`, `use_isolating` | `locale`, `use_isolating` | engine options; native raw options | engine options; native raw options |
| `Budget` | `Budget` | `Budget` | `Budget` | bounded resolution |

Junk metadata is port-side introspection of the reference's silent drop; the
reference does not export it. Positional and named call arguments are parsed
internally by every runtime (the function registry receives them rendered);
they are not a public accessor.

## Locale layer

`spellout`, `ordinal`, `calendar_symbols`, `display_name`, `number_symbols`,
`number_format`, `plural_category`, `list`, `unit_name`, `unit_pattern`,
`unit_compound_pattern`, `currency_name`, `currency_symbol`,
`currency_pattern`, `date_pattern`, `date_skeleton`, `date_field_name`,
`relative_date`, `relative_time_pattern`, `rbnf_rulesets`, and
`Collation.sort_key` / `compare` exist in all four runtimes.

The RBNF discovery surface: `rbnf_rulesets(locale)` lists a locale's public
rulesets (the single-% entries of the baked groups, prefix stripped — the
names `spellout`/`ordinal` accept) and the roles map (the citation
cardinal/ordinal as bare names, null where CLDR has none). Private %%
rulesets stay out of the table; a locale the package lacks raises the
family's loud `CldrError`; the fractional-number message is the same across
the pure and native lanes (`not an integer: 1.5`). The reference-generated
oracle (14,920 cases: discovery tables for all 90 baked rbnf locales and a
render per public ruleset × integer sample) pins the surface in the ports'
suites; its headline finding: the evaluator's documented subset covers
every public ruleset the package carries.

The unit vocabulary (the units-domain model) reads the sealed
`units/<locale>.json` artifacts: display names, per-count patterns (the
count derives the plural category through the package's rules), and the
compound patterns (per/times/power2/power3, counted powers). The number
itself renders on the host (plurimath, rhoella#36) — a pattern's `{0}` is
the host's to fill. `nil`/`None`/`null` through the subtag ladder for a
locale the package lacks; `CldrError` for an unknown form, compound or
category, and a unit the package does not carry — no English fallback. The Rust core is the engine when the
binding is installed; the pure readers remain the fallback and the arbiter's
implementation. The sealed `rhoella-cldr` package resolves through the
explicit path, the installed package, or `RHOELLA_CLDR_DATA`; the native legs
receive the resolved directory from the host loader.

`Rhoella.punctuation(locale, variant:)` (rhoella#90) and
`Rhoella::Punctuation` (`locales`, `variants`, `profile`, `verify!`) are
**reference-only** today: the construct-typed punctuation profiles are a new
rhoella-owned artifact family (CLDR carries no punctuation artifacts), and the
sibling runtimes close to them in their own repositories. The shape to
reproduce is `docs/punctuation-profile.md`; the data is
`profiles/punctuation/` under `manifest.json`, the seal.

## Engines

- Ruby: Magnus extension (`Rhoella::Native`); `RHOELLA_ENGINE=ruby` forces the
  reference (the vector generator does).
- TypeScript: napi binding behind `useNodeCldrData`; pure readers otherwise.
- Python: PyO3 binding after `load_cldr_data`; pure readers otherwise.
- Rust: the core itself.
