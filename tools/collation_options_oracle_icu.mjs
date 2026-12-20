// The runtime-options collation oracle (rhoella/rhoella#270): ICU's
// own collator (Node's Intl.Collator) over the option sets —
// sensitivity / numeric / ignorePunctuation / caseFirst. Reads
// { cases: [{ locale, options, pairs: [[a, b], ...] }] } on stdin and
// prints one flat sign string per case ("-" / "0" / "+").
import { readFileSync } from "node:fs";

const input = JSON.parse(readFileSync(0, "utf8"));
const out = [];
for (const c of input.cases) {
  const collator = new Intl.Collator(c.locale, c.options);
  const signs = [];
  for (const [a, b] of c.pairs) {
    const r = collator.compare(a, b);
    signs.push(r < 0 ? "-" : r > 0 ? "+" : "0");
  }
  out.push(signs.join(""));
}
process.stdout.write(JSON.stringify(out));
