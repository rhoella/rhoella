// The ICU-backed Node `Intl` oracle for the differential gate
// (rhoella/rhoella-rs#126): reads one JSON job on stdin and prints
// {"meta": {...}, "result": {...}} on stdout. The Ruby driver
// (tools/intl_differential_gate.rb) owns the corpora and the
// comparison; this script only asks Node's full-ICU `Intl` — the
// CLDR data as the reference library implements it — for its answers.
//
//   gate "plural":  { locales, numbers }
//     -> { locale: { cardinal: { categories, select }, ordinal: {...} } }
//   gate "number":  { locales, codes, fractionCodes, decimals, percents,
//                     currencies, minusValue, plusValue }
//     -> { locale: { numberingSystem, minFractionDigits, maxFractionDigits,
//                    useGrouping, decimal: {value: string},
//                    negative, positive, percent: {...},
//                    currency: {CODE: {minF, maxF, values: {value: string}}},
//                    currencySymbol: {CODE: value}, currencyNarrow: {CODE: value},
//                    currencyName: {CODE: value} } }
//   gate "date":    { locales, skeletons: {name: options}, times }
//     -> { locale: { date: {"1": {width: {str, parts}}, "2": {...}},
//                    time: {width: {str, parts}}, dateTime: {width: str},
//                    skeleton: {name: [{str, parts}, {str, parts}]},
//                    era: {long, short, narrow}, dayPeriod: {time: value},
//                    dateFields: {field: value} } }
//
// The two fixed instants are 2026-06-14T15:45:30Z (Sunday) and
// 2026-01-05T09:05:07Z (Monday), both rendered in UTC with the
// gregorian calendar (the calendar rhoella's date_pattern surface
// carries — a locale's default calendar may differ: fa is persian,
// th is buddhist).
import { readFileSync } from "node:fs";

const meta = {
  node: process.version,
  icu: process.versions.icu || null,
  cldr: process.versions.cldr || null,
  unicode: process.versions.unicode || null,
};

const I1 = Date.UTC(2026, 5, 14, 15, 45, 30);
const I2 = Date.UTC(2026, 0, 5, 9, 5, 7);

const partsOf = (formatter, date) =>
  formatter.formatToParts(date).map((p) => [p.type, p.value]);
const valueOf = (parts, type) => {
  const hit = parts.find(([t]) => t === type);
  return hit ? hit[1] : null;
};

function guard(fn) {
  try {
    return fn();
  } catch (e) {
    return { error: String(e && e.message ? e.message : e) };
  }
}

function plural(job) {
  const out = {};
  for (const locale of job.locales) {
    const per = {};
    for (const type of ["cardinal", "ordinal"]) {
      per[type] = guard(() => {
        const pr = new Intl.PluralRules(locale, { type, maximumFractionDigits: 20 });
        const select = {};
        for (const n of job.numbers) select[n] = pr.select(Number(n));
        return { categories: pr.resolvedOptions().pluralCategories.slice().sort(), select };
      });
    }
    out[locale] = per;
  }
  return out;
}

function number(job) {
  const out = {};
  for (const locale of job.locales) {
    out[locale] = guard(() => {
      const r = {};
      const nf = new Intl.NumberFormat(locale);
      const ro = nf.resolvedOptions();
      r.numberingSystem = ro.numberingSystem;
      r.minFractionDigits = ro.minimumFractionDigits;
      r.maxFractionDigits = ro.maximumFractionDigits;
      r.useGrouping = ro.useGrouping;
      r.decimal = {};
      for (const v of job.decimals) r.decimal[v] = nf.format(Number(v));
      r.negative = nf.format(-Number(job.minusValue));
      r.positive = new Intl.NumberFormat(locale, { signDisplay: "always" }).format(
        Number(job.plusValue),
      );
      const pf = new Intl.NumberFormat(locale, { style: "percent" });
      const pro = pf.resolvedOptions();
      r.percentMinFractionDigits = pro.minimumFractionDigits;
      r.percentMaxFractionDigits = pro.maximumFractionDigits;
      r.percent = {};
      for (const v of job.percents) r.percent[v] = pf.format(Number(v));
      r.currency = {};
      r.currencySymbol = {};
      r.currencyNarrow = {};
      r.currencyName = {};
      for (const code of job.codes) {
        const cf = new Intl.NumberFormat(locale, { style: "currency", currency: code });
        const cro = cf.resolvedOptions();
        const values = {};
        for (const v of job.currencies) {
          values[v] = cf.format(Number(v));
        }
        r.currency[code] = {
          minF: cro.minimumFractionDigits,
          maxF: cro.maximumFractionDigits,
          values,
        };
        const symParts = partsOf(cf, Number(job.currencies[0]));
        r.currencySymbol[code] = valueOf(symParts, "currency");
        const narrow = new Intl.NumberFormat(locale, {
          style: "currency",
          currency: code,
          currencyDisplay: "narrowSymbol",
        });
        r.currencyNarrow[code] = valueOf(partsOf(narrow, Number(job.currencies[0])), "currency");
        try {
          r.currencyName[code] = new Intl.DisplayNames(locale, {
            type: "currency",
            fallback: "none",
          }).of(code);
        } catch (e) {
          r.currencyName[code] = null;
        }
      }
      return r;
    });
    if (out[locale] && out[locale].error) continue;
    // fraction digits of currencies outside the formatting code set
    const fd = {};
    for (const code of job.fractionCodes || []) {
      try {
        const cro = new Intl.NumberFormat(locale, { style: "currency", currency: code })
          .resolvedOptions();
        fd[code] = [cro.minimumFractionDigits, cro.maximumFractionDigits];
      } catch (e) {
        fd[code] = null;
      }
    }
    out[locale].fractionDigits = fd;
  }
  return out;
}

function date(job) {
  const out = {};
  const opts = { calendar: "gregory", timeZone: "UTC" };
  for (const locale of job.locales) {
    out[locale] = guard(() => {
      const r = { date: { "1": {}, "2": {} }, time: {}, dateTime: {}, skeleton: {}, era: {}, dayPeriod: {}, dateFields: {} };
      for (const w of ["full", "long", "medium", "short"]) {
        for (const [key, inst] of [["1", I1], ["2", I2]]) {
          const f = new Intl.DateTimeFormat(locale, { dateStyle: w, ...opts });
          r.date[key][w] = { str: f.format(inst), parts: partsOf(f, inst) };
        }
        const tf = new Intl.DateTimeFormat(locale, { timeStyle: w, ...opts });
        r.time[w] = { str: tf.format(I1), parts: partsOf(tf, I1) };
        const dtf = new Intl.DateTimeFormat(locale, { dateStyle: w, timeStyle: w, ...opts });
        r.dateTime[w] = dtf.format(I1);
      }
      for (const [name, options] of Object.entries(job.skeletons)) {
        const f = new Intl.DateTimeFormat(locale, { ...opts, ...options });
        r.skeleton[name] = [
          { str: f.format(I1), parts: partsOf(f, I1) },
          { str: f.format(I2), parts: partsOf(f, I2) },
        ];
      }
      for (const ew of ["long", "short", "narrow"]) {
        const f = new Intl.DateTimeFormat(locale, { era: ew, year: "numeric", ...opts });
        r.era[ew] = valueOf(partsOf(f, I1), "era");
      }
      for (const t of job.times) {
        const [hh, mm] = t.split(":").map(Number);
        const f = new Intl.DateTimeFormat(locale, {
          hour: "numeric",
          minute: "numeric",
          hourCycle: "h12",
          dayPeriod: "long",
          ...opts,
        });
        r.dayPeriod[t] = valueOf(partsOf(f, Date.UTC(2026, 5, 14, hh, mm, 0)), "dayPeriod");
      }
      try {
        const dn = new Intl.DisplayNames(locale, { type: "dateTimeField" });
        for (const fld of job.dateFields || []) {
          try {
            r.dateFields[fld] = dn.of(fld);
          } catch (e) {
            r.dateFields[fld] = null;
          }
        }
      } catch (e) {
        r.dateFields = null;
      }
      return r;
    });
  }
  return out;
}

const job = JSON.parse(readFileSync(0, "utf8"));
const gates = { plural, number, date };
const fn = gates[job.gate];
let result;
if (!fn) {
  result = { error: `unknown gate ${JSON.stringify(job.gate)}` };
} else {
  result = fn(job);
}
process.stdout.write(JSON.stringify({ meta, result }));
