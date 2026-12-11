// Builtins workload driver (the rhoella#21 gate — now closed: every
// runtime carries the function registry, so every leg runs).
//
//   node bench/run_builtins.mjs <rhoella-ts-repo>   (run `npm run build`
//                                                    in the repo first)
//   ruby bench/run_builtins.rb                      (the ruby leg)
//
// Formats bench/catalog-builtins.ftl (NUMBER + CLDR plural selects +
// isolation ON) with the same vars on every engine, compares the sink
// across engines, and reports best-of-3 format timings. The rhoella-ts
// leg imports the repo's BUILT ESM entry (dist/index.js) — the same
// artifact npm serves — and constructs its Bundle with useIsolating,
// the isolation option every leg carries.
//
// The parse leg is intentionally NOT re-measured here: parsing is
// unchanged by the builtins (the registry participates at format
// time), so catalog.ftl remains the parse-truth workload.

import { createRequire } from "node:module";
import * as fs from "node:fs";
import * as path from "node:path";

const require = createRequire(import.meta.url);
const { FluentBundle, FluentResource } = require("@fluent/bundle");
const catalogPath = path.join(import.meta.dirname ?? ".", "catalog-builtins.ftl");
const catalog = fs.readFileSync(catalogPath, "utf-8");
const ids = [...catalog.matchAll(/^([a-z][a-z0-9-]*) *=/gm)].map((m) => m[1]);
// The builtins workload uses NUMBER-typed n/p (NUMBER rejects string
// args in fluent.js); the reference engine's decimal-string math
// accepts both, so number-typed vars are the portable shape here.
const vars = { name: "Ronald", date: "Tuesday", n: 3, p: 2, letter: "A", caption: "Architecture overview" };

const now = () => Number(process.hrtime.bigint()) / 1000; // µs
const results = [];
let errors = [];

const mkFluent = () => {
  const b = new FluentBundle("en-US", { useIsolating: true });
  const res = new FluentResource(catalog);
  const errs = b.addResource(res);
  if (errs.length) errors.push(...errs.map((e) => String(e)));
  return b;
};
const fmtFluent = (b, id, vars) => {
  const msg = b.getMessage(id);
  if (!msg?.value) return null;
  const args = {};
  for (const [k, v] of Object.entries(vars)) args[k] = v;
  const errs = [];
  const out = b.formatPattern(msg.value, args, errs);
  if (errs.length) errors.push(...errs.map(String));
  return out;
};

// The cross-engine truth check: ONE full pass's byte total, compared
// against the ruby leg (bench/run_builtins.rb) and, as rhoella#21
// lands, every fleet engine.
const probe = mkFluent();
const sink = ids.reduce(
  (acc, id) => acc + (fmtFluent(probe, id, vars) ?? "").length,
  0,
);
if (errors.length) throw new Error(`builtins workload errors: ${errors[0]}`);

// warm + best of 3
{
  const b = mkFluent();
  for (let r = 0; r < 200; r++)
    for (const id of ids) fmtFluent(b, id, vars);
}
let best = Infinity;
for (let round = 0; round < 3; round++) {
  const b = mkFluent();
  const t0 = now();
  for (let r = 0; r < 400; r++)
    for (const id of ids) fmtFluent(b, id, vars);
  best = Math.min(best, (now() - t0) / (400 * ids.length));
}
results.push({ engine: "fluent.js", format_us_per_op: +best.toFixed(3), builtins: true, isolation: true });

// rhoella-ts leg: feature-detected on the function registry (rhoella#21).
const rhoellaSrc = process.argv[2];
if (rhoellaSrc) {
  const entry = path.resolve(rhoellaSrc, "dist", "index.js");
  if (!fs.existsSync(entry)) {
    throw new Error(`no built ESM entry at ${entry} — run \`npm run build\` in the rhoella-ts repo first`);
  }
  const { Bundle } = await import(`file://${entry}`);
  const { useNodeCldrData } = await import(`file://${path.resolve(rhoellaSrc, "dist", "node.js")}`);
  // The plural arm reads the sealed package: the repo's fixture copy
  // (the same dev bytes the conformance runners attach).
  useNodeCldrData(path.resolve(rhoellaSrc, "fixtures", "cldr"));
  const probe = new Bundle({ useIsolating: true });
  if (typeof probe.register === "function") {
    const mk = () => {
      const b = new Bundle({ useIsolating: true });
      b.addResource(catalog);
      return b;
    };
    const fb = mk();
    const tsSink = ids.reduce((acc, id) => acc + (fb.format(id, vars) ?? "").length, 0);
    if (tsSink !== sink)
      throw new Error(`rhoella-ts builtins sink ${tsSink} != reference ${sink}`);
    let fbest = Infinity;
    for (let round = 0; round < 3; round++) {
      const b = mk();
      const t0 = now();
      for (let r = 0; r < 400; r++)
        for (const id of ids) b.format(id, vars);
      fbest = Math.min(fbest, (now() - t0) / (400 * ids.length));
    }
    results.push({ engine: "rhoella-ts", format_us_per_op: +fbest.toFixed(3), builtins: true, isolation: true });
  } else {
    results.push({ engine: "rhoella-ts", skipped: "no function registry (rhoella#21 open)" });
  }
}

console.log(JSON.stringify({ sink, errors: errors.slice(0, 3), results }, null, 2));
