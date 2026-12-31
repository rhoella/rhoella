// The segmentation differential oracle (rhoella/rhoella#442): ICU's
// own UAX #29 segmenters — Node's Intl.Segmenter for the grapheme,
// word and sentence granularities — over a corpus supplied on stdin as
// JSON { cases: [{ kind, locale, text }, ...] }. Prints JSON
// { cases: [{ want: [codePointOffset, ...] }, ...] } where want is the
// ICU boundary list converted to Unicode code point offsets (the
// reference's convention).
import { readFileSync } from "node:fs";

const input = JSON.parse(readFileSync(0, "utf8"));

function cpOffsets(text, indices) {
  // UTF-16 index => code point index
  const map = new Map();
  let cp = 0;
  let u = 0;
  map.set(0, 0);
  for (const ch of text) {
    u += ch.length;
    cp += 1;
    map.set(u, cp);
  }
  return indices.map((i) => map.get(i));
}

const out = [];
for (const c of input.cases) {
  if (!["grapheme", "word", "sentence"].includes(c.kind)) {
    out.push({ want: null });
    continue;
  }
  const locale = c.locale || "en";
  let segmenter;
  try {
    segmenter = new Intl.Segmenter(locale, { granularity: c.kind });
  } catch (e) {
    segmenter = new Intl.Segmenter("en", { granularity: c.kind });
  }
  const indices = [0];
  for (const seg of segmenter.segment(c.text)) {
    indices.push(seg.index);
  }
  const len = c.text.length;
  indices.push(len);
  const uniq = [...new Set(indices)].sort((a, b) => a - b);
  out.push({ want: cpOffsets(c.text, uniq) });
}
process.stdout.write(JSON.stringify({
  versions: {
    node: process.versions.node,
    icu: process.versions.icu,
    cldr: process.versions.cldr,
    unicode: process.versions.unicode,
  },
  cases: out,
}));
