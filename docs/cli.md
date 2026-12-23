# The `rhoella` Command Line

The `rhoella` executable (`exe/rhoella`, `Rhoella::CLI`) ships with the gem:
catalog lint, cross-reference validation over FTL resources, and the
sealed-package checks. The engine boundary holds: `lint` / `validate` never
render — a formatter is a CST concern, not part of this surface.

    Usage: rhoella <command> [options] [files...]

Exit codes: `0` success; `1` findings (lint/validate errors, failed seal);
`2` usage errors (unknown command, missing file).

## Commands

### `lint FILE...`

Parses every file and reports the parser's error records (junk lines,
degenerate entries, broken attributes): one `FILE: type: desc` line per record,
then `lint: N file(s), M error(s)`. Exit 1 when any record is reported.

### `validate FILE... [--locale LOCALE] [--cldr PATH]`

Cross-reference checks: undefined message / term / attribute references,
duplicate ids, and — with `--locale` and the sealed package (or `--cldr PATH`
to point at one) — select keys against the CLDR plural categories. Prints the
findings, then `validate: N file(s), M message(s), K error(s)`. Exit 1 on
errors.

### `cldr verify [PATH]`

Verifies the sealed CLDR data package: every artifact's SHA-256 seal against
`manifest.json`. Prints `cldr: verified <N> locales, release <version>`. Exit 1
on a mismatch or a path that carries no manifest.

### `cldr locales [PATH]`

Lists the sealed package's locales (space-separated).

### `version`, `help`

`rhoella version` prints `rhoella <VERSION>`; `rhoella help` prints the usage
above. `--version` / `-v` and `--help` / `-h` are accepted.

## Package resolution

When `PATH` is omitted, the package resolves through the normal loader order:
an explicit path set by the caller, the installed `rhoella-cldr` gem, then
`RHOELLA_CLDR_DATA`. A `PATH` argument must carry `manifest.json` (a sealed
package).
