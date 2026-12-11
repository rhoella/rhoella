# Benchmarks — rhoella vs the Fluent reference runtimes

One identical workload across every engine: **parse** the 39-file upstream
fixture corpus as a single concatenated resource (16.4 KB, junk-heavy by
design), then **format** the 22-message shared catalog (`catalog.ftl`) with
string-typed variables. fluent's isolation is disabled everywhere
(`useIsolating: false`); rhoella ships the same switch and its Ruby
bench leg passes `use_isolating: false`, so this stays the honest
common-subset comparison.
Every reported run is the **best of 3** in-process loops after warmup; the
format sink (total bytes emitted) must agree across engines before a run
counts — a sink mismatch means one engine formatted different text, and the
number is discarded.

## Results (2026-12-11, darwin arm64, M-series, best of 3)

| engine | parse (µs / 16.4 KB) | parse MB/s | format (µs/op) | sink |
|---|---|---|---|---|
| rhoella-rs | 97.4 | 172.2 | 0.10 | 134400 |
| fluent-rs 0.16 | 64.2 | 261.2 | 0.10 | 134400 |
| rhoella-ts | 562 | 28.3 | 0.37 | 131400 |
| fluent.js 0.19 | 769 | 20.7 | 0.39 | 131400 |
| rhoella-py | 3103 | 5.1 | 1.63 | 131400 |
| python-fluent 0.4 | 22815 | 0.7 | 4.36 | 131400 |
| rhoella-ruby | 5204 | 3.1 | 1.49 | 131400 |

\* the rust pair was rerun 2026-12-11 after the single-pass parse
rewrite (the ts/js/py/ruby rows keep their 2026-11-30 numbers); the
rust sink stands apart because the rust pair ran with the
pre-catalog-fix term-attr lines included. Within a pair the sink
always agrees, which is the requirement.

## Verdict against "beat the reference runtimes everywhere"

- **rust**: fluent-rs still parses **~1.5× faster** than rhoella-rs
  (64.2 vs 97.4 µs); format is a tie (0.10 vs 0.10 µs/op). The
  2026-11-30 campaign closed most of the flagship gap (2.8× on the
  old table: 310 → 109 µs parse, 0.57 → 0.10 µs format) via lazy
  parse-failure construction, a deferred id index, a lazy line cursor,
  one-pass element construction and a zero-copy span store whose owned
  tree materializes on first format. The 2026-12-11 rewrite replaced
  the line machine itself with a single-pass cursor — one fused scan
  per line (end, indent, blankness, brace delta), sections as byte
  ranges with the indent minimum folded in as lines join, the
  interior-blank decision deferred to the next non-blank line instead
  of a forward rescan, and multi-line joins appended straight into the
  resource text (one copy): ~120 → ~98 µs on this corpus, criterion
  `parse/small` 4.29 → 2.87 µs and `parse/large-400-messages`
  181 → 137 µs, the parse surface byte-identical (rhoella-rs#33).
  What remains is the owned-text design itself — the resource copy and
  the per-pattern span vectors — against fluent-rs's zero-copy AST.
- **typescript**: rhoella-ts parses **1.4× faster** than fluent.js
  (562 vs 769 µs — the parse allocation churn is fixed: shared junk
  signal instead of per-entry Error construction, sticky regexes over
  cursor slices, bulk text runs, allocation-free blankness and brace
  balance); format is a tie (0.37 vs 0.39 µs/op).
- **python**: rhoella-py **wins both** — 7.4× faster parse, 2.7× faster
  format than python-fluent.
- **ruby**: no official Fluent runtime exists; rhoella-ruby stands alone
  (1.49 µs/op format is respectable for the reference).

## Reproduce

```sh
# rust pair (both engines in one binary)
cd bench/rs && cargo run --release --bin rhoella-fluent-bench -- \
  ../../testsuite/upstream/fixtures ../catalog.ftl 3000 300

# ruby
ruby bench/run.rb testsuite/upstream/fixtures bench/catalog.ftl 100 300

# ts + js pair (needs: npm install --prefix bench @fluent/bundle; tsx from rhoella-ts)
cd ../rhoella-ts && node --experimental-strip-types --import tsx \
  ../rhoella/bench/run.mjs ./src ../rhoella/testsuite/upstream/fixtures \
  ../rhoella/bench/catalog.ftl 100 300

# python pair (needs: pip install fluent.runtime; RHOELLA_PY points at the port)
RHOELLA_PY=../rhoella-py python3 bench/run_py.py \
  testsuite/upstream/fixtures bench/catalog.ftl 100 300
```

## The builtins workload (`catalog-builtins.ftl`)

The common-subset catalog above avoids the function registry, CLDR
plural selects and isolation so every engine could run it while the
ports were landing (rhoella#21). `catalog-builtins.ftl` is the other
end: NUMBER (with `minimumFractionDigits`), numeric SELECT arms
matching through the CLDR plural categories, and **isolation ON** —
the surface only builtins-carrying engines can format. Every leg was
that engine once; rhoella#21 is closed and the fleet runs all of it,
so the workload is now the builtins regression gate. The sink (total
bytes emitted) must agree across engines before a number counts.

```sh
# fluent.js + rhoella-ts (build rhoella-ts first: npm run build)
node bench/run_builtins.mjs ../rhoella-ts

# ruby (the reference; the sealed plural fixture attaches itself)
ruby bench/run_builtins.rb 400
```

Measured 2026-12-11 (format µs/op, isolation ON, sink 167 agreed
across all three): fluent.js 4.73, rhoella-ts 12.64, rhoella-ruby
5.63.

## Known measurement notes

- python-fluent's parser (0.4.0) classifies `{ -term.attr }` patterns as
  junk in the shipped grammar revision, so the catalog avoids term-attribute
  access; all engines then parse all 22 messages.
- fluent-rs hands the resource back even on fatal errors
  (`Err((resource, errors))` shape) — the harness accepts either, so the
  junk-heavy corpus is parsed by both engines.
- The rust pair lives in one binary on purpose: same process, same
  allocator, no cross-project clock skew.
