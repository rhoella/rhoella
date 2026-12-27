# MessageFormat 2 conformance — the official suite

The Unicode MessageFormat 2 conformance suite ([unicode-org/message-format-wg](https://github.com/unicode-org/message-format-wg)
at commit `f7de92a0593b` — 16 files, 462 cases) run through
`Rhoella.mf2_format` on the Ruby reference engine, rhoella 0.3.88, 2026-12-27.
Rhoella's MF2 is the **v1 core subset** ([the scope decision](messageformat2.md)); every case is run, and the cases
that use what the subset does not cover are classified **out of scope** rather than dropped, so the score is honest
about both the distance to the standard and the distance to the subset's own contract.

## The score

| measure | cases |
|---|---|
| suite cases | 462 |
| in scope for the v1 subset — pass | **54 / 84 (64.3%)** |
| out of scope for the v1 subset (pass anyway) | 378 (159) |
| error-behaviour cases (an error is the expected outcome) — pass | 153 / 174 |
| not evaluated (fallback part annotations, `expParts`) | 29 |

## What is out of scope, by feature

| feature (the subset does not cover it yet) | cases |
|---|---|
| bidi isolation | 215 |
| unquoted literals | 209 |
| function calls beyond the mapped registry | 173 |
| .match selection | 84 |
| attributes | 23 |
| markup placeables | 18 |
| u-options | 13 |

## Per file

| file | scenario | cases | in scope | in scope pass | out of scope | error cases | error pass |
|---|---|---|---|---|---|---|---|
| `bidi.json` | Bidi support | 27 | 0 | 0 | 27 | 3 | 3 |
| `data-model-errors.json` | Data model errors | 23 | 0 | 0 | 23 | 22 | 13 |
| `fallback.json` | Fallback | 8 | 2 | 2 | 6 | 0 | 0 |
| `pattern-selection.json` | Pattern selection | 22 | 0 | 0 | 22 | 0 | 0 |
| `syntax-errors.json` | Syntax errors | 133 | 0 | 0 | 133 | 133 | 130 |
| `syntax.json` | Syntax | 114 | 47 | 39 | 67 | 0 | 0 |
| `u-options.json` | u: Options | 10 | 0 | 0 | 10 | 0 | 0 |
| `functions/currency.json` | Currency function | 12 | 0 | 0 | 12 | 4 | 2 |
| `functions/date.json` | Date function | 7 | 0 | 0 | 7 | 0 | 0 |
| `functions/datetime.json` | Datetime function | 7 | 0 | 0 | 7 | 0 | 0 |
| `functions/integer.json` | Integer function | 13 | 0 | 0 | 13 | 0 | 0 |
| `functions/number.json` | Number function | 41 | 35 | 13 | 6 | 2 | 0 |
| `functions/offset.json` | Offset function | 16 | 0 | 0 | 16 | 7 | 2 |
| `functions/percent.json` | Percent function | 13 | 0 | 0 | 13 | 0 | 0 |
| `functions/string.json` | String function | 10 | 0 | 0 | 10 | 3 | 3 |
| `functions/time.json` | Time function | 6 | 0 | 0 | 6 | 0 | 0 |

## The in-scope failures

30 cases inside the subset's contract do not pass — the subset's own bugs or
gaps, listed first (all 30 in the JSON beside this report):

- `syntax.json`: `hello {$place-.}` — expected `"hello world"`; raised SyntaxError: unclosed expression at 6`
- `syntax.json`: `{0e1}` — expected `"0e1"`; raised SyntaxError: unclosed expression at 0`
- `syntax.json`: `{0E1}` — expected `"0E1"`; raised SyntaxError: unclosed expression at 0`
- `syntax.json`: `{0E-1}` — expected `"0E-1"`; raised SyntaxError: unclosed expression at 0`
- `syntax.json`: `{0E-1}` — expected `"0E-1"`; raised SyntaxError: unclosed expression at 0`
- `syntax.json`: `{$one} et {$two}` — expected `"1,3 et 4,2"`; got "1.3 et 4.2"`
- `syntax.json`: `.input {$Ḍ̇} {{{$Ḍ̇}}}` — expected `"foo"`; raised SyntaxError: expected an identifier at 9`
- `syntax.json`: `.input {$Ḍ̇} {{{$Ḍ̇}}}` — expected `"foo"`; raised SyntaxError: unclosed expression at 7`
- `functions/number.json`: `hello {|0.42e+1| :number}` — expected `"hello 4.2"`; got "hello {|0.42e+1| :number}"`
- `functions/number.json`: `hello {00 :number}` — expected `"hello {|00|}"`; got "hello 0"`
- `functions/number.json`: `hello {042 :number}` — expected `"hello {|042|}"`; got "hello 42"`
- `functions/number.json`: `hello {1. :number}` — expected `"hello {|1.|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1e :number}` — expected `"hello {|1e|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1E :number}` — expected `"hello {|1E|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1.e :number}` — expected `"hello {|1.e|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1.2e :number}` — expected `"hello {|1.2e|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1.e3 :number}` — expected `"hello {|1.e3|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1e+ :number}` — expected `"hello {|1e+|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1e- :number}` — expected `"hello {|1e-|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `hello {1.0e2.0 :number}` — expected `"hello {|1.0e2.0|}"`; raised SyntaxError: unclosed expression at 6`
- `functions/number.json`: `invalid number literal {|.1| :number}` — expected `"invalid number literal {|.1|}"`; got "invalid number literal {|.1| :number}"`
- `functions/number.json`: `invalid number literal {|1.| :number}` — expected `"invalid number literal {|1.|}"`; got "invalid number literal {|1.| :number}"`
- `functions/number.json`: `invalid number literal {|01| :number}` — expected `"invalid number literal {|01|}"`; got "invalid number literal 1"`
- `functions/number.json`: `invalid number literal {|+1| :number}` — expected `"invalid number literal {|+1|}"`; got "invalid number literal {|+1| :number}"`
- `functions/number.json`: `invalid number literal {|0x1| :number}` — expected `"invalid number literal {|0x1|}"`; got "invalid number literal {|0x1| :number}"`

## Reproduce

```sh
ruby tools/mf2_conformance.rb                      # rewrites docs/messageformat2-conformance.md
ruby tools/mf2_conformance.rb /tmp/report.md /tmp/score.json   # the machine-readable score beside it
```

The suite is fetched at the pinned commit (override the cache with `RHOELLA_MF2_SUITE_DIR`);
move `SUITE_COMMIT` forward deliberately and re-run — a new suite commit is a new score.
