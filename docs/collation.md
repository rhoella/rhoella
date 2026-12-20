# Unicode Collation Algorithm (UCA 16) and Per-Locale Tailorings

`rhoella#27` (UCA 16 root collation), `rhoella#38` (per-locale CLDR tailorings).
This document specifies the collation data model, artifact schemas, UTS#10
collation element pipeline, UTS#10 Table 16 implicit weights, contraction and
prefix matching, the two normative sort-key wire encodings (legacy root and
fixed-width tailored), the loader and fallback contracts, and the oracle gates
across all four legs.

The Ruby implementation (`reference/ruby/rhoella/collation.rb`) is the normative
reference arbiter. The production comparator lives in `rhoella-rs`
(`src/collation.rs`) and reproduces these sort keys and comparisons
byte-identically across Ruby (magnus), TypeScript (napi), and Python (PyO3).

## Boundary and invariants

- **Code-only engine; sealed tables.** The engine embeds neither DUCET nor
  tailoring data. Every table resolves from `rhoella-cldr` (`data/collation/`),
  checksum-verified against `manifest.json`.
- **Root-table immutability.** Root sort keys use the legacy variable-length
  encoding and 4-field DUCET elements. Introducing tailorings (`rhoella#38`)
  must NEVER alter a single byte of any root sort key (`locale: nil`).
- **Tailoring fallback is root, never an error.** A locale whose subtag ladder
  matches no baked tailoring file sorts under the UCA 16 root table. Only a
  missing root table or a corrupted/unmanifested tailoring artifact raises
  `Rhoella::Collation::Error` (or `FluentError::Cldr` in Rust).
- **Total deterministic ordering.** `Comparator#sort(strings)` breaks ties by
  code-point order (`[sort_key(s), s]`) so sorting is total and stable across
  runtimes.

## Artifact schemas (`data/collation/`)

At CLDR 49.0.0 / UCA 16.0.0, `data/collation/` holds **66 files (8,299,382
bytes)**:

- `collation/root.json` (2,331,620 bytes) — the UCA 16.0.0 DUCET root table
  baked from `allkeys.txt` and `UnicodeData.txt` (CLDR 49's root tailoring is
  empty per UTS#35).
- 64 diverging per-locale tailoring files (`collation/<locale>.json`, e.g.
  `sv.json`, `fr-CA.json`, `ja.json`, `es.json`, `cs.json`, `ar.json`). Locales
  whose CLDR default tailoring produces zero divergence from root ship no file.
- 1 named variant (`collation/de-u-co-phonebk.json`, German DIN 5007-2
  phonebook: `ä = ae`, `ö = oe`, `ü = ue`), baked via `EXTRA_VARIANTS` in
  `tools/bake_collation.rb`.
- `collation/manifest.json` (family index; root `manifest.json` seals every
  JSON artifact).

### Root table schema (`collation/root.json`)

```json
{
  "uca_version": "16.0.0",
  "cldr_release": "49.0.0",
  "weights": {
    "0":      [{"p": 0, "s": 0, "t": 0, "v": 0}],
    "61":     [{"p": 9088, "s": 32, "t": 2, "v": 0}],
    "6c b7":  [{"p": 9404, "s": 32, "t": 2, "v": 0}, {"p": 0, "s": 286, "t": 2, "v": 0}]
  },
  "combining_classes": {
    "300": 230,
    "301": 230,
    "308": 230,
    "327": 202
  },
  "assigned_ranges": [
    [0, 0],
    [1, 1],
    [2, 2]
  ]
}
```

Field definitions:

| Field | Type | Semantics |
|---|---|---|
| `uca_version` | `string` | UCA release (`"16.0.0"`) from which `allkeys.txt` was parsed. |
| `cldr_release` | `string` | Pinned CLDR release (`"49.0.0"`). |
| `weights` | `map<HexSeq, Element4[]>` | Keys are lowercase hexadecimal code points with leading zeros stripped (`cp.to_s(16)`), space-separated for multi-codepoint contractions (e.g. `"61 308"`). Each `Element4` has integer weights `p` (primary), `s` (secondary), `t` (tertiary), and `v` (`1` if marked variable `*` in `allkeys.txt`, else `0`). |
| `combining_classes` | `map<Hex, u8>` | Non-zero Unicode Canonical Combining Classes (`ccc`) from `UnicodeData.txt`. Absent keys have `ccc = 0` (starters). |
| `assigned_ranges` | `[u32, u32][]` | Inclusive assigned code-point intervals from `UnicodeData.txt`. |

### Tailoring schema (`collation/<locale>.json`)

Compiled offline by `tools/ldml_collation_compiler.rb` from CLDR 49's
`cldr-common` XML collation rules:

```json
{
  "locale": "ja",
  "type": "standard",
  "reorder": ["Latn", "Kana"],
  "reorder_map": [
    [10013, 18403, 537],
    [18404, 18741, -8391]
  ],
  "weights": {
    "337e": [[8518, 1, 32, 0, 2, 0, 0]],
    "337d": [[8518, 2, 32, 0, 2, 0, 0]]
  },
  "prefixes": {
    "30fc": {
      "3041":      [[18404, 0, 32, 0, 12, 32769, 0]],
      "304b 3099": [[18404, 0, 32, 0, 12, 32769, 0]]
    }
  }
}
```

The remaining tailoring fields appear only where a tradition prescribes the
mechanism; the real carriers at CLDR 49 are:

| Field | Type | Semantics | Real carriers |
|---|---|---|---|
| `weights` | `map<HexSeq, Element7[]>` | Overrides and additions over the promoted root table. Each `Element7` is a 7-integer tuple `[p, ps, s, ss, t, ts, v]` where `p/s/t` are base weights and `ps/ss/ts` are fractional sub-weights assigned by the LDML compiler between adjacent root weights. | all tailorings |
| `prefixes` | `map<HexSeq, map<HexSeq, Element7[]>>` | Contextual prefix rules `prefix|target`. Outer key is `target`; inner key is `prefix` (already-emitted decomposed codepoints immediately preceding `target`). | `ja` only |
| `reorder_map` | `[u32, u32, i32][]` | Compiled `[reorder ...]` ranges `[lo, hi, delta]`. A primary `p` with `lo <= p <= hi` shifts to `p + delta` (constant per block, preserving intra-script order). | `hy`, `zh`, `sr`, `mk`, `mr`, `bn`, `ja`, … |
| `backwards_secondary` | `bool` | LDML `[backwards 2]`: reverses the secondary pair stream. | `fr-CA` |
| `case_first` | `"upper"` | LDML `[caseFirst upper]`: re-ranks tertiaries by DUCET case band. | `da`, `mt` |
| `alternate` | `"shifted"` | LDML `[alternate shifted]`: variable elements (`v == 1`) are ignorable on primary and secondary levels. | `th` |
| `suppress_contractions` | `Hex[]` | Any contraction whose key contains a listed codepoint is excluded from the contraction index. | `sr`, `sr-Cyrl-ME`, `mk` |

## Data resolution and sealing

Collation resolves data in the same 3-tier order as `Rhoella::Cldr`:

1. Explicit path: `Rhoella::Collation.data_path = path` (resets caches and
   propagates to `Native.set_data_dir(path)` when the magnus extension is
   available).
2. Installed `rhoella-cldr` companion package:
   `File.join(Rhoella::Cldr.gem_data_path, "collation", "root.json")`.
3. Environment variable: `ENV["RHOELLA_COLLATION_DATA"]`.

Each candidate is tested by `check_root_candidate(candidate)`:
- If `candidate` is an existing regular file, it is treated as a **bare
  `root.json`** — root collation works, `package_dir` is `nil`, and no
  tailorings can load.
- If `candidate` is a directory containing `collation/root.json`, that file is
  selected and `sealed_package_dir` checks for `manifest.json` in the package
  root.
- If no candidate resolves, `root_path` raises `Rhoella::Collation::Error`:
  ```
  no collation data found — install the rhoella-cldr gem (or set RHOELLA_COLLATION_DATA, or pass Rhoella::Collation.data_path = ...)
  ```

### Tailoring resolution and seal check

Given a non-nil `locale`:

1. If `package_dir` is `nil` (bare root file), return `nil` (root comparator).
2. Resolve `locale` through the subtag ladder (`tr("_", "-").split("-")`,
   stripping from the right) against all `collation/<key>.json` keys in
   `manifest.json` excluding `"root"`.
   - `"de-u-co-phonebk"` → exact match `"de-u-co-phonebk"`.
   - `"fr-CA"` → exact match `"fr-CA"`.
   - `"fr-FR"` → `"fr-FR"` miss → `"fr"` miss → `nil` (root).
   - `"sv-SE"` → `"sv-SE"` miss → `"sv"` hit.
3. Verify `"collation/#{key}.json"` exists in `manifest["artifacts"]`; read raw
   bytes (`File.binread`), compute `Digest::SHA256.hexdigest(raw)`, and require
   exact equality with `entry["sha256"]`. Any mismatch raises
   `Rhoella::Collation::Error`:
   ```
   checksum mismatch for "collation/<key>.json": expected <sha>, got <actual> — the sealed package was modified; re-run tools/bake_collation.rb
   ```

## Table initialization and indexing

When constructing `Comparator.new(root_json, tailoring: nil)`:

- **Root mode (`tailoring == nil`, `@seven = false`)**:
  `@table` points directly at `root_json["weights"]` (4-field hashes).
- **Tailored mode (`tailoring != nil`, `@seven = true`)**:
  Every root entry `{p, s, t, v}` is promoted to 7-field form
  `[p, 0, s, 0, t, 0, v]`, then `tailoring["weights"]` overwrites or inserts
  keys into `@table`.
- **Contraction index (`@sequences`)**:
  Select every key in `@table` containing `" "` (multi-codepoint sequence) that
  is NOT suppressed by `@suppress` (any codepoint in the key present in
  `suppress_contractions`). Group by the FIRST codepoint (integer), and sort
  each bucket descending by codepoint count (`-k.count(" ")`) so greedy matching
  always attempts the longest contraction first.
- **Prefix target index (`@prefix_targets`)**:
  Group `@prefixes.keys` by the target sequence's first codepoint.

## UTS#10 Table 16 implicit weights

Any code point `cp` not present as a single-codepoint key in `@table` receives
two collation elements derived deterministically from UTS#10 Table 16:

- Root mode: `[{"p"=>AAAA, "s"=>0x0020, "t"=>0x0002, "v"=>0}, {"p"=>BBBB, "s"=>0, "t"=>0, "v"=>0}]`
- Tailored mode: `[[AAAA, 0, 0x0020, 0, 0x0002, 0, 0], [BBBB, 0, 0, 0, 0, 0, 0]]`

Exact range dispatch (`implicit_primaries(cp)`):

| Script / Class | Code Point Range(s) (inclusive hex) | `AAAA` | `BBBB` |
|---|---|---|---|
| Tangut + Supplement | `17000..187FF`, `18D00..18D0F` | `0xFB00` | `(cp - 0x17000) \| 0x8000` |
| Tangut Components | `18800..18AFF` | `0xFB01` | `(cp - 0x18800) \| 0x8000` |
| Nushu | `1B170..1B2FF` | `0xFB02` | `(cp - 0x1B170) \| 0x8000` |
| Khitan Small Script | `18B00..18CFF` | `0xFB03` | `(cp - 0x18B00) \| 0x8000` |
| Jurchen | `18E00..18F8F` | `0xFB04` | `(cp - 0x18E00) \| 0x8000` |
| Core Han | `4E00..9FFF`, `F900..FAFF` | `0xFB40 + (cp >> 15)` | `(cp & 0x7FFF) \| 0x8000` |
| Other Han (Ext-A..I) | `3400..4DBF`, `20000..2FA1F`, `30000..3134F`, `31350..323AF` | `0xFB80 + (cp >> 15)` | `(cp & 0x7FFF) \| 0x8000` |
| All other / Unassigned | all remaining `cp` | `0xFBC0 + (cp >> 15)` | `(cp & 0x7FFF) \| 0x8000` |

**Normative constraint (Core Han vs Ext-A):** CJK Extension A (`3400..4DBF`)
MUST map to **Other Han** (`0xFB80`), NOT Core Han (`0xFB40`). Core Han covers
only `4E00..9FFF` and CJK Compatibility Ideographs `F900..FAFF`; the UCA
`CollationTest` ordering of `U+FA29 < U+3400` depends directly on this split.

## Collation element stream pipeline (`elements_cps`)

Given an input sequence of Unicode scalar values (or arbitrary `u32` code points
in the `CollationTest` harness, which includes lone surrogates):

### Stage 1: Per-codepoint canonical decomposition

```ruby
cps = cps.flat_map { |cp| decompose(cp) }
```

Each code point is expanded via NFD (`[cp].pack("U*").unicode_normalize(:nfd)`),
memoized per code point. Invalid UTF-8 scalar values (surrogates `D800..DFFF`)
are passed through unchanged as `[cp]` with `ccc = 0`. Note that full-string
canonical reordering is deferred to Stage 2 so each combining cluster is bounded
and reordered cleanly.

### Stage 2: Combining cluster boundary and canonical ordering

Starting at cursor `i`:

1. Find `j`: advance `j = i + 1` while `j < cps.length && ccc(cps[j]) != 0`.
2. Let `head_is_mark = (ccc(cps[i]) != 0)` and `lo = head_is_mark ? i : i + 1`.
3. If `j > lo`, apply a **stable sort** to `cps[lo...j]` ordered ascending by
   `ccc(cp)` (UTS#15 Canonical Ordering Algorithm). Equal-`ccc` marks preserve
   their relative input order. Canonical equivalence requires permuted combining
   clusters to produce identical element streams.

### Stage 3: Prefix contextual rule matching (`X|Y`)

If `@prefix_targets` is non-empty and `!head_is_mark`:

For each `target_key` in `prefix_rules_for(cps[i])`:
1. Parse `seq = target_key.split(" ").map { |h| h.to_i(16) }`.
2. Require `cps[i, seq.length] == seq`.
3. For each `(prefix_key, els)` in `@prefixes[target_key]`:
   Parse `prefix` codepoints. If `i >= prefix.length` and
   `cps[i - prefix.length, prefix.length] == prefix`, emit `els`, advance
   `i += seq.length`, and continue to the next cluster. The prefix codepoints
   were already emitted by prior iterations; only the target consumes input.

Example (`ja.json`): `U+30FC` (katakana prolonged sound mark `ー`) after
`U+304B U+3099` (`が` decomposed) matches prefix `"304b 3099"` and emits the
voiced-vowel prolongation weight rather than root's generic `U+30FC` weight.

### Stage 4: Longest-first contraction matching (UTS#10 S2.1.2 / D33 / D34)

If no prefix rule matched, scan `sequences_for(cps[i])` (pre-sorted longest
first):

```ruby
def match_contraction(key, cps, i, bound)
  seq = key.split(" ").map(&:hex)
  pos = i + 1
  skipped = []
  seq[1..].each do |expected|
    seek_ccc = ccc(expected)
    seek = (seek_ccc != 0)
    found = false
    while pos < bound
      c = cps[pos]
      if c == expected
        found = true
        pos += 1
        break
      elsif seek && (ccc2 = ccc(c)) != 0 && ccc2 != seek_ccc
        skipped << c
        pos += 1
      else
        break
      end
    end
    return nil unless found
  end
  { key: key, pos: pos, skipped: skipped }
end
```

Discontiguous seeking invariants (UTS#10 D33/D34):
- The starter `seq[0]` matches `cps[i]` contiguously.
- A tail codepoint `expected` with `ccc == 0` MUST match contiguously (`seek ==
  false`) — no skipping over marks or starters.
- A tail codepoint `expected` with `ccc != 0` may skip intervening codepoints
  `c` **if and only if** `ccc(c) != 0` AND `ccc(c) != ccc(expected)` (a starter
  `ccc == 0` or a same-class mark **blocks** the contraction).
- On match, emit `@table[key]` FIRST, followed immediately by `emit_own(c)` for
  each `c` in `skipped` in original order, then advance `i = consumed[:pos]`.

### Stage 5: Unmatched head and mark-run re-walk

If neither prefix nor head contraction matched:
1. If `!head_is_mark`, emit `emit_own(els, cps[i])`.
2. Re-walk the mark run `m = lo ... j`: at each mark `cps[m]`, attempt
   contractions from `sequences_for(cps[m])` over `cps[m...cps.length]`.
   - If a contraction matches, emit its elements + skipped marks, extend
     `rewalk_end = max(rewalk_end, consumed[:pos])`, and jump `m = consumed[:pos]`.
   - Otherwise emit `emit_own(els, cps[m])` and increment `m += 1`.
3. Set `i = rewalk_end`.

## Sort-key wire encodings and comparison

Two strictly separated modes guarantee root byte-compatibility while supporting
arbitrary fractional tailoring sub-weights.

### Mode A: Root legacy encoding (`locale: nil`, `@seven == false`)

For each level `L` in `[p, s, t]`:
- For each element `el` in `elements_cps(cps)`:
  - Let `w = el[L]`. Skip if `w == 0` (ignorable at level `L`).
  - Encode `w`:
    - `0x0001..0x00FF`: 2 bytes `[0x01, w]`
    - `0x0100..0xFFFF`: 2 bytes `[(w >> 8) + 1, w & 0xFF]`
    - `> 0xFFFF`: 6 bytes `[lead_hi, lead_lo, 0x00, 0xFF, tail_hi, tail_lo]`
      where `lead = 0xE000 + ((w - 0x10000) >> 8)` and `tail = (w & 0xFF) + 1`
      (big-endian 16-bit packs).
- Emit 1-byte level separator `0x01`.
- After L3 separator, append 1-byte variable-element tiebreak
  `[els.sum { |el| el["v"] } & 0xFF]`.

**Important:** Because `(w >> 8) + 1` wraps at `w >= 0xFF00`, `compare(a, b)` in
root mode compares the **integer element streams directly** level-by-level
(filtering zeros per level, then variable sum) rather than comparing raw byte
keys. `sort_key` preserves exact legacy byte output for consumers caching keys.

### Mode B: Tailored fixed-width encoding (`tailoring != nil`, `@seven == true`)

For each level index `level` in `[0, 2, 4]` (corresponding to `(p, ps)`,
`(s, ss)`, `(t, ts)`):

1. Build `pair_stream(els, level)`:
   - For each element `el = [p, ps, s, ss, t, ts, v]`:
     - `base = el[level]`, `sub = el[level + 1]`.
     - Skip if `base == 0 && sub == 0`.
     - If `level < 4 && @alternate_shifted && el[6] == 1`: skip (shifted
       variable elements are ignorable on primary and secondary levels).
     - If `level == 0 && !@reorder_map.empty?`:
       `base = reorder_primary(base)` (add `delta` for the first `[lo, hi, delta]`
       interval containing `base`).
     - Else if `level == 4 && @case_first == "upper"`:
       `base = (case_rank(base) << 16) | base` where `case_rank(t)` maps DUCET
       case bands:
       - `8..13` (uppercase) → `0`
       - `2..7` or `25` (lowercase + final sigma) → `2`
       - all other (caseless / neutral) → `1`
       Titlecase digraphs emit an upper-band element followed by a lower-band
       element, naturally sorting between uppercase and lowercase as in ICU.
     - Emit `[base, sub]`.
   - If `level == 2 && @backwards_secondary`: reverse `pairs` in place.
2. Encode each `(base, sub)` as 8 bytes: big-endian `u32` `base` followed by
   big-endian `u32` `sub` (`pack("NN")`).
3. Emit 4-byte level separator `0x00 0x00 0x00 0x00` (unambiguous because every
   emitted element has `base != 0` or `sub != 0` and level separators sort
   strictly before any non-zero pair).
4. After L3 separator, append 1-byte variable tiebreak `[els.sum { |el| el[6] }]`.

Tailored `compare(a, b)` compares `pair_stream(ea, level) <=> pair_stream(eb,
level)` for `level` in `[0, 2, 4]`, then `sum(v)` — guaranteed 100% order-
isomorphic with lexicographic byte comparison of `sort_key_tailored`.

### Worked trace (`de-u-co-phonebk` vs root)

Input: `"ä"` (`U+00E4`) vs `"ad"` (`U+0061 U+0064`) vs `"ae"` (`U+0061 U+0065`).

1. NFD decomposition of `"ä"` produces `[0x0061, 0x0308]` (key `"61 308"`).
2. Under **root** (`locale: nil`): `"61 308"` is not a contraction; `0x0061`
   emits `[9088, 32, 2]` and `0x0308` emits secondary diacritic `[0, 43, 2]`.
   Primary streams: `"ä"` = `[9088]`, `"ad"` = `[9088, 9162]`, `"ae"` =
   `[9088, 9191]`. Order: `"ä" < "ad" < "ae"`.
3. Under **`de-u-co-phonebk`**: `"61 308"` IS a contraction mapping to
   `[[9088, 0, 32, 0, 8, 0, 0], [9191, 0, 32, 1, 2, 0, 0]]` — primary stream
   `[(9088,0), (9191,0)]`, matching `"ae"` on primary and sorting immediately
   after `"ae"` on secondary sub-weight `(32,1) > (32,0)`.
   Order: `"ad" < "ae" < "ä"`.

## Cross-leg API surface

| Operation | Ruby (`rhoella`) | Rust (`rhoella` / `cldr_data`) | TypeScript (`rhoella`) | Python (`rhoella`) |
|---|---|---|---|---|
| Sort key | `Rhoella::Collation.sort_key(str, locale: nil)` → `String` (BINARY) | `cldr_data::collation_sort_key(s, Option<&str>)` → `Result<Vec<u8>, FluentError>` | `collationSortKey(str, locale?)` → `Buffer` | `collation_sort_key(s, locale=None)` → `bytes` |
| Compare | `Rhoella::Collation.compare(a, b, locale: nil)` → `-1 \| 0 \| 1` | `cldr_data::collation_compare(a, b, Option<&str>)` → `Result<Ordering, FluentError>` | `collationCompare(a, b, locale?)` → `-1 \| 0 \| 1` | `collation_compare(a, b, locale=None)` → `-1 \| 0 \| 1` |
| Codepoint slice (harness) | `Comparator#sort_key_cps(cps)` / `#compare(a, b)` | `collation_sort_key_cps(cps: &[u32], locale)` / `collation_compare_cps` | — | — |
| Configure data | `Rhoella::Collation.data_path = dir` | `load_cldr_data(path)` / `set_data_dir` | `setCldrDataDir(dir)` / `useNodeCldrData(dir)` | `load_cldr_data(path)` |

## Verification and oracle gates

1. **UCA 16.0.0 root `CollationTest` gate** (`rhoella-rs/tests/collation.rs`):
   runs all **206,311 adjacent pairs** from Unicode's official
   `CollationTest_NON_IGNORABLE_SHORT.txt` against `collation/root.json`. Zero
   inversions permitted.
2. **Per-locale ICU oracle gate** (`rhoella/tools/collation_gate_tailored.rb`):
   drives Node's `Intl.Collator` (ICU) across the 65 baked tailorings to verify
   pairwise ordering fidelity against CLDR 49.
3. **Cross-leg tailored key parity** (`rhoella-rs/tests/collation_tailored.rs`):
   asserts byte-for-byte identical sort keys between Rust and Ruby reference
   goldens (`tests/collation/goldens.json`, generated by
   `tools/collation_goldens.rb`) across **every sealed collation table — root
   plus all 65 tailorings**, probed with each locale's own tailored weight keys,
   a shared cross-script corpus, and stress words covering every tailoring
   mechanism (`weights`, `prefixes`, `reorder_map`, `backwards_secondary`,
   `case_first`, `alternate`, `suppress_contractions`).
4. **Seal integrity**: tampering any byte in `collation/sv.json` raises
   `Rhoella::Collation::Error` naming the expected and actual SHA-256 digests.

## Runtime options and string search (rhoella/rhoella#270)

The boundary was reopened at rhoella/rhoella#270: runtime collation
options and collation-based string search ship over the same precompiled
tailorings (no runtime LDML rule compilation).

### Options — `sort_key(..., **options)`, `compare(..., **options)`

| option | values | contract |
|---|---|---|
| `strength` | `:primary` `:secondary` `:tertiary` (default) `:quaternary` `:identical` | truncates the level sequence: primary, secondary, [case level], tertiary, variable (the v sum), [code points for `:identical`]. The variable level is the tiebreak the default tertiary already carries, so `:quaternary == :tertiary` in this engine. |
| `case_level` | boolean | the case bit (upper = 2, else 1; combining marks carry none) is compared after the strength levels when strength is `:primary` or `:secondary` (ICU's `caseLevel`; ignored at tertiary). |
| `case_first` | `"upper"` / `"lower"` | runtime override of the tailoring's `caseFirst` (upper sorts the DUCET upper case band first at the tertiary level and flips the case-level bits). |
| `numeric` | boolean | a run of ASCII digits becomes one numeric token in the primary stream — [digit-0 primary, count weight, significant digit primaries] — and contributes nothing to the other levels (`"2" == "02"`, `"2" < "10"`). |
| `ignore_punctuation` | boolean | the variable (v = 1) elements are dropped from every level. |

Levels compared in order: primary, secondary, [case level], tertiary,
variable tiebreak, [code points]. With no options the comparator and
sort key are the pre-options ones (byte-identical keys). With options
the sort key is the fixed-width v2 encoding: 8-byte tokens (base u32
BE, sub u32 BE), each level terminated by a zero token — the optioned
key's order equals the optioned comparison's. An unknown option name
or value raises `Rhoella::Collation::Error`.

### Search — `Rhoella::Collation.search(haystack, needle, locale: nil, **options)`

Collation-based substring search: the first match of `needle` in
`haystack` under the same optioned level streams — `[start, end]` as
code-point offsets into `haystack` (end exclusive), or nil. An empty
needle has no match. The match is the earliest start with a
collation-equal prefix, taking the shortest such prefix.

### Oracle

`tools/collation_options_oracle.rb` generates
`testsuite/fuzz/collation-options-oracle.json` (12 option sets x 1,540
pairs + 16 search vectors) and gates it against ICU (`Intl.Collator`
sensitivity / numeric / ignorePunctuation / caseFirst via
`tools/collation_options_oracle_icu.mjs`): zero strict disagreements and
zero lost distinctions (the `case-secondary` combo — secondary + case
level, which `Intl.Collator` cannot express — reports 14 finer
distinctions, allowed by the gate's rule).

## Not in scope

- Custom LDML rule compilation at runtime: tailorings remain precompiled
  offline into sealed JSON.
- Normalization-free fast paths that violate canonical equivalence.
