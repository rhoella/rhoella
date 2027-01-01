# Catalog QA, diff and pseudo-localization

`rhoella/rhoella#495`, `rhoella/rhoella#497` — the localization workflow
toolkit: comparing a translation catalog with its source, diffing two
catalog versions, and pseudo-localizing a text string. The analysis runs
over the engine's own Fluent parser (`Rhoella::Parser` and
`Rhoella::CST.diagnostics`) and the plural rules of the target locale
(`Rhoella::Cldr.plural_rules`); nothing renders.

## Surfaces

| Surface | Returns |
|---|---|
| `Rhoella.qa_catalog(source_text, target_text, source_locale: nil, target_locale: nil)` | the deterministic Array of finding records |
| `Rhoella.diff_catalog(old_text, new_text)` | the deterministic Array of change records |
| `Rhoella.pseudo_localize(text)` | the pseudo-localized String |

Finding records are `Rhoella::Record`s (frozen hashes with attribute
access) with the keys `code`, `entry`, `attribute`, `detail`, `side`:

- `code` — one of the finding codes below;
- `entry` — the message id or term id (terms keep their leading `-`);
  `nil` on a `parse-error`;
- `attribute` — the attribute name for a finding inside an attribute,
  `nil` for the message value;
- `detail` — the variable name, term id, plural category or parser
  diagnostic message, `""` when the finding has no detail;
- `side` — `"source"` or `"target"` on a `parse-error`, `nil` otherwise.

Change records have the keys `code`, `entry`, `attribute`, `detail`
(no `side`).

## `qa_catalog` findings

The catalogs are parsed as Fluent resources (the first definition of a
duplicate id wins; terms have ids starting with `-`). The finding list
is ordered in three phases:

1. **Parser diagnostics** — every diagnostic of the source catalog, then
   every diagnostic of the target (`code: "parse-error"`, `side` names
   the catalog, `detail` is the diagnostic message, e.g.
   `junk line "???"` or `broken value on bad`).
2. **Every source entry, in source order**:
   - `missing-message` — the id is absent from the target;
   - `missing-attribute` — a source attribute the target lacks
     (`detail: ""`);
   - `extra-attribute` — a target attribute the source lacks;
   - then the value part (when both sides have a value pattern) and each
     attribute present on both sides (in source attribute order) are
     compared:
     - `identical-to-source` — the part's normalized element tree equals
       the source's (an untranslated value or attribute; never reported
       for terms);
     - `missing-variable` / `extra-variable` — a `$var` the source uses
       and the target does not (or vice versa), `detail` the variable
       name, sorted;
     - `missing-term` / `extra-term` — a term reference (`-term`,
       `-term.attr`) in one side only, `detail` the term id including
       its leading `-`, sorted.
3. **Every target entry, in target order**:
   - `extra-message` — the id is absent from the source;
   - `missing-plural-arm` — for every NUMBER select (`{ $n :NUMBER ->
     … }`) at any depth of the target entry's value and attributes, each
     CLDR cardinal category of the target locale that no arm covers,
     sorted, `detail` the category. The required categories are the
     keys of the target locale's sealed plural rules plus `other`. When
     the package has no rules for the `target_locale` (or it is `nil`)
     the check is skipped.

### Finding codes

| Code | Meaning |
|---|---|
| `parse-error` | a parser diagnostic on either side (`side`) |
| `missing-message` | a source entry the target lacks |
| `extra-message` | a target entry the source lacks |
| `missing-attribute` | a source attribute the target message lacks |
| `extra-attribute` | a target attribute the source message lacks |
| `missing-variable` | a `$var` in the source part absent from the target part |
| `extra-variable` | a `$var` in the target part absent from the source part |
| `missing-term` | a term reference in the source part absent from the target part |
| `extra-term` | a term reference in the target part absent from the source part |
| `missing-plural-arm` | a NUMBER select in the target lacks a CLDR category of the target locale (`detail` the category) |
| `identical-to-source` | the target value or attribute is structurally identical to the source |

Equality (`identical-to-source`) compares the normalized element tree:
adjacency and literal spans folded, text merged, named call arguments
sorted by name, selects compared by selector, arms in order and default.

## `diff_catalog` changes

Between two catalog versions, in this order:

1. **Every old entry, in old order**:
   - `removed` — the id is absent from the new catalog;
   - `changed-value` — the value part differs (the value was added,
     removed, or its normalized tree changed);
   - attributes, sorted by name: `removed-attribute` (old only),
     `added-attribute` (new only), `changed-attribute` (present on both
     sides with a different normalized tree);
   - for a changed value present on both sides and for each common
     attribute, the part diff: `variable-removed`, `variable-added`,
     `term-removed`, `term-added`, `arm-removed`, `arm-added` — sorted
     distinct set differences over the part's variables, term
     references, and NUMBER-select arm keys, `detail` the name or arm
     key.
2. **Every new entry the old catalog lacks, in new order**: `added`.

Parser diagnostics are not reported by the diff; only parsed entries
participate. `detail` is `""` on entry and attribute changes.

### Change codes

| Code | Meaning |
|---|---|
| `added` | an entry only the new catalog has |
| `removed` | an entry only the old catalog has |
| `changed-value` | the entry's value part differs |
| `changed-attribute` | an attribute present in both has a different value |
| `added-attribute` | an attribute only the new catalog has |
| `removed-attribute` | an attribute only the old catalog has |
| `variable-added` / `variable-removed` | a `$var` gained / lost in the part (`detail` the name) |
| `term-added` / `term-removed` | a term reference gained / lost in the part (`detail` the term id) |
| `arm-added` / `arm-removed` | a NUMBER-select arm key gained / lost in the part (`detail` the key) |

## `pseudo_localize`

A fixed accent map of the 52 ASCII letters — one code point for one,
everything else (digits, punctuation, placeables, non-ASCII text)
unchanged:

| | a | b | c | d | e | f | g | h | i | j | k | l | m | n | o | p | q | r | s | t | u | v | w | x | y | z |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| lower | á | ƀ | ç | ď | é | ƒ | ĝ | ĥ | í | ĵ | ķ | ļ | ḿ | ñ | ó | ṕ | ɋ | ŕ | ś | ť | ú | ṽ | ŵ | ẋ | ý | ź |
| upper | Á | Ƀ | Ç | Ď | É | Ƒ | Ĝ | Ĥ | Í | Ĵ | Ķ | Ļ | Ḿ | Ñ | Ó | Ṕ | Ɋ | Ŕ | Ś | Ť | Ú | Ṽ | Ŵ | Ẋ | Ý | Ź |

`"Hello, world!"` → `"Ĥéļļó, ŵóŕļď!"`. Because the transform is per code
point, `$name` becomes `$ñáḿé` in a raw FTL string — pseudo-localize the
extracted message values, not the FTL source.

## CLI

```
rhoella qa --source FILE --target FILE --source-locale L --target-locale L [--json]
rhoella diff OLD NEW [--json]
```

`qa` prints one line per finding, then `qa: N finding(s)`. Each line is
`CODE: entry` or `CODE: entry.attribute`, followed by ` (detail)` when
the detail is non-empty; a parse error prints `parse-error: side:
message`:

```
missing-variable: hello (name)
missing-message: greet
qa: 2 finding(s)
```

`diff` prints one line per change in the same format, then
`diff: N change(s)`:

```
changed-value: hello
variable-removed: hello (name)
removed: greet
diff: 3 change(s)
```

`--json` prints one pretty-printed JSON document instead:

- `qa`: `{"source", "target", "findings": [{"code", "entry", "attribute",
  "detail", "side"}], "summary": {"findings": N}}`
- `diff`: `{"old", "new", "changes": [{"code", "entry", "attribute",
  "detail"}], "summary": {"changes": N}}`

Exit codes: `qa` — `0` clean, `1` at least one finding, `2` usage error
or missing file; `diff` — `0` (a diff is informational; the changes are
printed), `2` usage error or missing file. Usage errors: `qa needs
--source FILE`, `qa needs --target FILE`, `qa needs --source-locale
LOCALE`, `qa needs --target-locale LOCALE`, `diff needs OLD and NEW
files`, `unknown option X`, `qa takes no positional arguments: X`; a
missing file prints `rhoella: no such file X`. `qa` and `diff` are in
the gem executable (`Rhoella::CLI`); the standalone binary mirrors the
same output lines and exit codes.

## Oracle

`tools/workflow_oracle.rb` → `testsuite/fuzz/catalog-workflow-oracle.json`
(14 `qa` + 6 `diff` + 5 `pseudo` cases, 11,888 bytes, sha256
`779eba367fc4109555d4fa82b03661b7000666a4671b2ee14ea483b91db02209`):
curated catalogs with the expected finding and change records —
missing and extra messages, attributes, variables and terms, identical
values and attributes, plural-arm coverage across en/pl/ar/ru and
multiple selects, an unknown target locale (check skipped), parse errors
on both sides, term entries, and diffs across versions (added/removed,
changed values and attributes, variables, terms, plural arms).
`ruby tools/workflow_oracle.rb --check` replays and byte-compares the
committed oracle (CI).
