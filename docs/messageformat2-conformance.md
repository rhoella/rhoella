# MessageFormat 2 conformance — the official suite

The Unicode MessageFormat 2 conformance suite ([unicode-org/message-format-wg](https://github.com/unicode-org/message-format-wg)
at commit `f7de92a0593b` — 16 files, 462 cases) run through
`Rhoella.mf2_format` and `Rhoella.mf2_format_parts` on the Ruby reference engine, rhoella 0.3.104,
2026-12-31. Every case runs with the suite's own assertions: the formatted
string (`exp`), the structured parts (`expParts`), and the emitted errors in order (`expErrors` — and
none when the suite expects none). The suite's test-only functions (`:test:function`, `:test:select`,
`:test:format`) are provided by the runner, not the library.

The machine-readable report beside this page is `docs/messageformat2-conformance.json`
(schema `rhoella-mf2-conformance/1`): per-test pass/fail, per file, per leg, and the totals — deterministic,
so CI regenerates it and requires the committed file byte-identical (`--check`).

## The score

| measure | cases |
|---|---|
| suite cases — pass | **462 / 462 (100.0%)** |
| string assertions (`exp`) — pass | 259 / 259 |
| parts assertions (`expParts`) — pass | 20 / 20 |
| error assertions (`expErrors`, in order) — pass | 462 / 462 |

## Per file

| file | scenario | cases | pass | string pass | parts pass | error pass |
|---|---|---|---|---|---|---|
| `bidi.json` | Bidi support | 27 | 27 | 24/24 | 0/0 | 27 |
| `data-model-errors.json` | Data model errors | 23 | 23 | 1/1 | 0/0 | 23 |
| `fallback.json` | Fallback | 8 | 8 | 8/8 | 3/3 | 8 |
| `pattern-selection.json` | Pattern selection | 22 | 22 | 22/22 | 0/0 | 22 |
| `syntax-errors.json` | Syntax errors | 133 | 133 | 0/0 | 0/0 | 133 |
| `syntax.json` | Syntax | 114 | 114 | 114/114 | 10/10 | 114 |
| `u-options.json` | u: Options | 10 | 10 | 10/10 | 6/6 | 10 |
| `functions/currency.json` | Currency function | 12 | 12 | 1/1 | 0/0 | 12 |
| `functions/date.json` | Date function | 7 | 7 | 2/2 | 0/0 | 7 |
| `functions/datetime.json` | Datetime function | 7 | 7 | 3/3 | 0/0 | 7 |
| `functions/integer.json` | Integer function | 13 | 13 | 13/13 | 0/0 | 13 |
| `functions/number.json` | Number function | 41 | 41 | 39/39 | 1/1 | 41 |
| `functions/offset.json` | Offset function | 16 | 16 | 9/9 | 0/0 | 16 |
| `functions/percent.json` | Percent function | 13 | 13 | 4/4 | 0/0 | 13 |
| `functions/string.json` | String function | 10 | 10 | 7/7 | 0/0 | 10 |
| `functions/time.json` | Time function | 6 | 6 | 2/2 | 0/0 | 6 |

## Per leg

| leg | runner | suite |
|---|---|---|
| ruby | `tools/mf2_conformance.rb` (rhoella/rhoella) | computed by this report — 462/462 |
| rust | `tests/mf2_suite.rs` (rhoella/rhoella-rs) | testsuite/mf2 — run by that leg’s CI |
| typescript | `test_mf2_suite.ts` (rhoella/rhoella-ts) | testsuite/mf2 — run by that leg’s CI |
| python | `test_mf2_suite.py` (rhoella/rhoella-py) | testsuite/mf2 — run by that leg’s CI |

## The failures

None.

## Reproduce

```sh
ruby tools/mf2_conformance.rb              # rewrites docs/messageformat2-conformance.md and .json
ruby tools/mf2_conformance.rb --json       # prints the deterministic JSON report
ruby tools/mf2_conformance.rb --check      # regenerate and require the committed JSON unchanged
ruby tools/mf2_conformance.rb /tmp/report.md /tmp/score.json   # the report and score elsewhere
```

The suite is vendored at `testsuite/mf2/` (every read seal-verified against its `manifest.json`);
`ruby tools/vendor_mf2_suite.rb` re-vendors at `SUITE_COMMIT` — a new suite commit is a new score.
