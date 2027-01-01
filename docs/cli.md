# The `rhoella` Command Line

The `rhoella` command line has one contract and two distributions:

* the Ruby gem's executable (`exe/rhoella`, `Rhoella::CLI`) — `lint`,
  `validate`, `qa`, `diff`, `migrate icu-mf1`, `xliff export` /
  `xliff import`, `cldr verify`, `cldr locales`, `doctor`;
* the standalone Rust binary (`rhoella-rs`, `src/bin/rhoella.rs`) — the
  same commands with identical output lines and exit codes (including
  `migrate icu-mf1` from rhoella-rs 0.3.80 and later; `qa` and `diff`
  are in the gem executable first and mirror these exact lines and
  exit codes once the rhoella-rs port lands), plus the
  canonical formatter `fmt` and the catalog stub `extract`. It needs no
  Ruby host: `cargo install rhoella` builds it, and every
  rhoella-rs GitHub Release carries per-platform archives
  (`rhoella-<version>-<target>.tar.gz` for linux x86_64/aarch64
  gnu+musl, macOS x86_64/aarch64, Windows x86_64/aarch64, each with a
  `.sha256` beside it and a combined `SHA256SUMS`).

The engine boundary holds: `lint` / `validate` never render.

    Usage: rhoella <command> [options] [files...]

Exit codes: `0` success; `1` findings (lint/validate errors, `qa`
findings, failed seal, files a `fmt --check` would change); `2` usage
errors (unknown command, missing file).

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

### `qa --source FILE --target FILE --source-locale L --target-locale L [--json]` *(gem executable)*

Compares a translation catalog with its source
([catalog-qa.md](catalog-qa.md)): one line per finding
(`CODE: entry` or `CODE: entry.attribute`, plus ` (detail)` when the
detail is non-empty; a parser diagnostic prints as `parse-error: side:
message`), then `qa: N finding(s)`. The target locale's CLDR plural
rules drive the `missing-plural-arm` check. `--json` prints one
pretty-printed JSON document (`source`, `target`, `findings`:
`{code, entry, attribute, detail, side}`, `summary`: `{findings: N}`).
Exit 1 when there is at least one finding, 0 clean, 2 on a usage error
or a missing file.

### `diff OLD NEW [--json]` *(gem executable)*

Lists the changes between two catalog versions
([catalog-qa.md](catalog-qa.md)): one line per change in the same line
format, then `diff: N change(s)`. `--json` prints one pretty-printed JSON
document (`old`, `new`, `changes`: `{code, entry, attribute, detail}`,
`summary`: `{changes: N}`). Exit 0 (a diff is informational), 2 on a
usage error or a missing file.

### `migrate icu-mf1 FILE... [--format mf2|ftl] [--id ID] [--locale LOCALE] [--out FILE] [--json]` *(gem executable; standalone binary from rhoella-rs 0.3.80)*

Converts ICU MessageFormat 1 messages to MessageFormat 2 (default) or
Fluent (FTL), one FILE per message, with a loss report for every
construct that cannot be carried over exactly. The converted text goes to
standard output (`--out FILE` writes it to a file instead); the loss
records (`FILE: severity [category]: message`) and the summary
`migrate: N file(s), M loss(es), K error(s)` go to standard error.
`--format ftl` takes the message id from the file's basename unless
`--id` is given; `--locale` adds the `locale:` option to the FTL
`NUMBER`/`DATETIME` calls; `--json` prints one JSON document (`files`:
path, format, id, text, arguments, losses; `summary`) instead of the
text. Exit 0 when every file converted (losses are reported, not
failures), 1 when a message could not be parsed or converted (the other
files still convert), 2 on a usage error or a missing file. The
converter contract (grammar, mapping tables, loss categories) is
[icu-mf1-migration.md](icu-mf1-migration.md).

### `xliff export FILE [--format ftl|mf2] [--source-locale L] [--target-locale L] [--out FILE] [--json]` *(gem executable and standalone binary)*

Writes an XLIFF 2.2 document (Core + the Plural, Gender, and Select module
`pgs:1.0`) from a Fluent resource (default) or one MessageFormat 2 message,
one `<unit>` per message / attribute / term, selects mapped to `pgs:switch` /
`pgs:case` where exact (an opaque `<ph>` plus a `:note` loss otherwise). The
XML goes to standard output (`--out FILE` writes a file); losses
(`FILE: severity [category]: message`) and the summary `xliff export: 1
file(s), M loss(es), K error(s)` go to standard error. `--source-locale`
sets `srcLang` (default `en`), `--target-locale` sets `trgLang`; `--json`
prints the JSON document instead of the XML. Exit 0 on success (losses are
reported, not failures), 1 when the source could not be exported, 2 on a
usage error or a missing file.

### `xliff import FILE [--format ftl|mf2] [--out FILE] [--source] [--json]` *(gem executable and standalone binary)*

Reads an XLIFF 2.2 document back into FTL (default) or MessageFormat 2 source
— a segment's `<target>` when present (a returned translation), else its
`<source>`; `--source` forces `<source>`. The imported source formats
identically to the exported one. Same output, loss, `--json`, `--out` and
exit-code conventions as `xliff export` (the summary line is `xliff import:
1 file(s), …`). The full contract is [xliff.md](xliff.md).

### `fmt [--check] [--stdin] FILE...` *(standalone binary)*

Canonical pretty-printing of FTL resources — semantics-preserving and
idempotent. `rhoella fmt FILE...` rewrites the files in place; `--check` prints
each file that would change and exits 1 when any would; `--stdin` reads the
source from standard input and writes the canonical form to standard output
(`--check --stdin` exits 1 when the input is not canonical).

The canonical form: LF line endings and one trailing newline; `id = value`
with one space either side of `=`; attributes as `    .name = value` at a
four-space indent; runs of blank lines between entries collapse to one
(leading/trailing blank lines drop); placeables `{ $var }`, `{ msg.attr }`,
`{ -term(K: v) }`; selects laid out multiline with the arms indented four
spaces and the default arm marked `*`:

    count = { $n ->
        [one] One item
       *[other] { $n } items
    }

Pattern text is never reflowed — continuation-line indentation is part of the
Fluent value — and literals are re-emitted as `{"..."}` with `\\`, `\"` and
control characters escaped. Every formatted message is re-parsed and compared
with the original message tree before it is accepted, so the formatter never
changes semantics; a value whose canonical layout would not re-parse to the
same tree keeps the next-line dedent form (`key =` followed by indented lines)
or its original block. Files with parse errors are refused with the parser
diagnostics on standard error and are not rewritten.

### `extract FILE...` *(standalone binary)*

Emits a JSON catalog stub on standard output: per file, per message — `id`
(terms keep their leading `-`), `attributes` (source order), `variables` (the
`$var` names the message uses, first occurrence order) and `references` (the
message and term ids it references). Diagnostics for a broken file go to
standard error; the valid messages are still emitted.

### `cldr verify [PATH]`

Verifies the sealed CLDR data package: every artifact's SHA-256 seal against
`manifest.json`. Prints `cldr: verified <N> locales, release <version>`. Exit 1
on a mismatch or a path that carries no manifest.

### `cldr locales [PATH]`

Lists the sealed package's locales (space-separated).

### `doctor [--cldr PATH]` *(the standalone binary accepts `--cldr PATH`)*

Prints the engine and package diagnostics: the version, the engine and
platform (the standalone binary reports `engine: rust (rhoella-rs core)` and
`platform: os/arch`; the gem also prints the Ruby version and the native
extension's build info), the resolved CLDR package directory and the seal
check (`seal: verified (<release>, <N> locales)`, or `seal: FAILED — <reason>`
and exit 1; `cldr package: none (…)` when no package is configured).

### `version`, `help`

`rhoella version` prints `rhoella <VERSION>`; `rhoella help` prints the usage
above. `--version` / `-v` and `--help` / `-h` are accepted.

## Package resolution

When `PATH` is omitted, the package resolves through the normal loader order:
an explicit path set by the caller, the installed `rhoella-cldr` gem, then
`RHOELLA_CLDR_DATA`. The standalone binary resolves `--cldr PATH`, then
`RHOELLA_CLDR_DATA`. A `PATH` argument must carry `manifest.json` (a sealed
package).
