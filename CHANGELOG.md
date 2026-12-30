# Changelog

Every notable change is documented here, newest first. The GitHub
Release objects are the canonical record — this file mirrors them
(rhoella/rhoella).

## [v0.3.102](https://github.com/rhoella/rhoella/releases/tag/v0.3.102) — 2026-12-30

The sealed fixture moves to rhoella-cldr 0.2.49 — baked JSON trees (rhoella/rhoella#440, the second slice of the zero-copy binary artifacts wave): `units/<locale>.bin`, `display-names/<locale>.bin`, `currencies/<locale>.bin`, `time-zones/<locale>.bin`, `calendars/<locale>.bin`, `rbnf/<locale>.bin` (96, 96, 96, 96, 96, 90) and `subdivision-names.bin` — 571 `json-tree-v1` binaries sealed beside the JSON sources in the family manifests' and the package manifest's `baked` map; the JSON artifacts stay the source and the fallback. The native core lock moves from rhoella 0.3.74 to 0.3.75 (rhoella/rhoella-rs#130): the native engine maps the tree binaries by reference through an mmap and reads each accessor's subtree by key path — `unit_name`/`unit_pattern`/`unit_compound_pattern`, `currency_name`/`currency_symbol`/`currency_pattern`, `display_name`, `calendar_symbols*`, `time_zone_*`/`metazone_name`, `subdivision_name`/`subdivision_names` — materializing only the requested record, and `verify()` dispatches the `json-tree-v1` baked format (the JSON parse of every baked artifact's source is skipped on little-endian hosts); big-endian hosts, WebAssembly and a package without the binaries serve the sealed JSON, and the Ruby reference engine reads the JSON artifacts only. `CLDR_PACKAGE_REF` v0.2.49.

## [v0.3.101](https://github.com/rhoella/rhoella/releases/tag/v0.3.101) — 2026-12-30

Behavior-suite skips closed (rhoella/rhoella#444, rhoella-testsuite v0.1.19). Message references isolate per the canonical upstream expectation: `bar = { foo } Bar` with `use_isolating: true` renders `\u2068Foo\u2069 Bar` (nested references compose), matching fluent.js; bare term references and string literals stay unisolated (the upstream Rust suites). `tools/run_behavior.rb` overrides the three upstream `skip: true` flags the engine now meets (`isolating.yaml`'s message-reference, date-typed variable and complex interpolation cases) and the two suite-level cyclic-selector flags, and gates the counts against the pin (175 pass, 4 skipped — a new skip fails the run); `RUNTIME-CONTRACT.md` gains the "Behavior-suite skips" section; `testsuite/upstream/behavior/manifest.json` records the fluent-rs pin (`0f87afbbc3fe7d20c61a3fc75cb5d0e123aefdda`, still upstream HEAD), the fixture hashes, the counts, the overrides and the rulings. The native core lock moves from rhoella 0.3.73 to 0.3.74 (the same isolation change in the core, and the MF2 number range bound fixing a fuzz-found formatter hang on huge exponents). Found by the `mf2` fuzz target in the same CI run: a number literal with a huge exponent (`22200846463E11031248`) expanded into an 11-million-digit plain decimal and hung the formatter (libFuzzer timeout). The number functions now bound the plain expansion — at most 1,000 integer digits and a scale of 1,000 — and report out-of-range operands as a bad operand (the literal-source fallback), in the reference and every port; three oracle cases and `tests/mf2.rs::huge_number_literals_are_bad_operands_not_hangs` pin it.

## [v0.3.100](https://github.com/rhoella/rhoella/releases/tag/v0.3.100) — 2026-12-30

The sealed fixture moves to rhoella-cldr 0.2.48 — baked annotation maps (rhoella/rhoella#440, the first slice of the zero-copy binary artifacts wave): `annotations/<locale>.bin` and `annotations-derived/<locale>.bin` (155 binaries: 78 + 77 locales) are sealed in the manifests' `baked` map beside the JSON sources, which stay the source of truth and the fallback. The native core lock moves from rhoella 0.3.72 to 0.3.73 (rhoella/rhoella-rs#128): the native engine reads the annotation maps by reference through an mmap (binary-search lookup, no JSON parse; `verify()` dispatches the `uca-root-v1` / `annotation-map-v1` baked formats and skips the JSON parse of a baked artifact's source); big-endian hosts, WebAssembly and a package without the binaries serve the sealed JSON, and the Ruby reference engine reads the JSON artifacts only. `CLDR_PACKAGE_REF` v0.2.48.

## [v0.3.99](https://github.com/rhoella/rhoella/releases/tag/v0.3.99) — 2026-12-30

CLDR 49.1.0 and three new CLDR surfaces (rhoella/rhoella-cldr#167, rhoella/rhoella#435, #436, #437). The sealed fixture moves to rhoella-cldr 0.2.47 (CLDR 49.1.0; four `date-formats` skeleton weekday patterns fixed in de, de-AT, de-CH, pt; `CLDR_PACKAGE_REF` v0.2.47). `subdivision_names(locale)` / `subdivision_name(code, locale)` (rhoella#435): the CLDR cldr-subdivisions-full display names through the subtag ladder — the record carries `names` (code → display name: `ad02` → "Canillo", `gbeng` → "England"; the full 5,425-name table on `en`, the localized entries the other locales define, 3 in most), `locale` and `inherited_from`; `nil` for a locale the package carries no names for (bo, eo, nb, xh) or an unknown code. `number_patterns(locale)` (rhoella#436): the remaining number config beside `number_symbols` — `scientific_pattern` (`#E0`, `[#E0]`, `#`), the rational patterns (`rational_pattern` `{0}⁄{1}`, `rational_integer_pattern`, `rational_integer_pattern_alt`, `rational_usage`) and `misc_patterns` (`approximately`, `atLeast`, `atMost`, `range`). `locale_display_pattern(locale)` (rhoella#437): `locale_pattern` ("{0} ({1})"), `locale_separator` ("{0}, {1}") and `locale_key_type_pattern` ("{0}: {1}") from the display-names artifact. The native core lock moves from rhoella 0.3.70 to 0.3.72 (the same surfaces in Rust, and the baked UCA root falls back to the sealed JSON source on big-endian hosts); the native parity spec and the Ractor probes cover the four new surfaces. Oracles: `tools/subdivision_names_oracle.rb` (122 cases), `tools/number_patterns_oracle.rb` (107), `tools/locale_display_pattern_oracle.rb` (106); the sweep covers 34 surfaces × 96 locales.

## [v0.3.98](https://github.com/rhoella/rhoella/releases/tag/v0.3.98) — 2026-12-29

magnus moves to **0.9.5** (crates.io), the release that carries the Ruby 4.1 Windows fix (rhoella/rhoella#379, #388): Ruby 4.1 moved the index/length APIs (`rb_str_*`, `rb_ary_*`, the debug inspector, …) to `rb_len_t`, which is `int64_t` on 64-bit Windows where `c_long` is `int32`, so magnus 0.9.4's `as c_long` argument casts failed the mingw-ucrt cross builds and the gem carried a vendored 0.9.4 copy (`ext/rhoella_native/vendor/magnus`, a `[patch.crates-io]` entry). magnus 0.9.5 types those arguments as `rb_len_t` upstream (`rb_sys::rb_len_t` on Ruby ≥ 4.1, `c_long` before); the `[patch.crates-io]` entry is gone, and `Rhoella::Native.build_info` reports `magnus "0.9.5"` with `magnus_vendored: false`. The native core lock moves from rhoella 0.3.69 to 0.3.70 — the catalog listing API (rhoella/rhoella-rs#117: `Bundle::message_ids` / `Bundle::message_attributes`). No Ruby API change.

## [v0.3.97](https://github.com/rhoella/rhoella/releases/tag/v0.3.97) — 2026-12-29

Moves the native core lock from rhoella 0.3.68 to 0.3.69 — the SOTA round (rhoella/rhoella-rs#111, #112, #113, #114): tailored collation comparators keep only their weight deltas and share the root comparator's mmap (the tailored `ja` first call +25 → +4 MB RSS), `verify()` parses-and-drops (never fills the parsed cache — 966 → 86 MB), the parser allocation diet (the 8-message bundle 31 → 22 allocations; `tests/alloc_profile.rs`), and `tools/bench_refresh.rb` for the site's head-to-head numbers. No Ruby change.

## [v0.3.96](https://github.com/rhoella/rhoella/releases/tag/v0.3.96) — 2026-12-29

The source-gem build on Ruby 4.1 **mswin** is fixed (rhoella/rhoella#428): the Windows MSVC Ruby (`x64-mswin64_140`, ruby-lang binaries) has no platform gem, so `gem install rhoella` builds the Rust extension from source — where rb-sys's bindgen parse of the installed Ruby headers failed on clang 20+'s intrinsics headers (`invalid conversion between vector type '__m512i' … and integer type 'int'` in `avx512fintrin.h`, pulled in through `<intrin.h>`), and the link failed because rustc 1.101 hands the linker raw MSVC `link.exe` flags that the mswin Ruby's `clang-cl` CC rejects. `ext/rhoella_native/extconf.rb` now: shadows `<intrin.h>` with an empty parse-only shim (`ext/rhoella_native/bindgen_shims/`, passed via bindgen's `BINDGEN_EXTRA_CLANG_ARGS`) so the parse never enters the intrinsics headers; and steers an mswin `clang-cl` CC onto rb-sys's `cl` route (rustc's own MSVC linker + the `-l` libruby flags). A new `windows mswin smoke` workflow (windows-latest, `ruby/setup-ruby@v1` `mswin-4.1`) builds the source gem, installs it, and runs the platform smoke and the late-load probe on every PR. No Ruby API change.

## [v0.3.95](https://github.com/rhoella/rhoella/releases/tag/v0.3.95) — 2026-12-28

The native core moves from rhoella 0.3.67 to 0.3.68 (rhoella/rhoella#398): the collation comparator reads the package's baked UCA root (`collation/root.bin`) by reference through an mmap — the JSON stays the fallback for packages without the baked entry — and the dev fixture (`vendor/cldr`) and `CLDR_PACKAGE_REF` move to rhoella-cldr v0.2.46 (the baked root sealed beside `root.json`). No Ruby change.

## [v0.3.94](https://github.com/rhoella/rhoella/releases/tag/v0.3.94) — 2026-12-28

The native core moves from rhoella 0.3.66 to 0.3.67 (rhoella-rs#103, rhoella-ts#97): the cold path — `Bundle::format_with_args` / `format_into_with_args` (a borrowed `(name, value)` slice beside the map entry points), the first format on an unindexed bundle scanning the spans without building the id index and materializing only the reference closure it touches, `has_message` reading spans directly, no 64-slot message preallocation — and the NFD tables replacing the `unicode-normalization` dependency (the core's own `src/nfd.rs` over the Ruby reference's baked `Collation::NFD_DECOMPOSITIONS` / `CANONICAL_COMBINING_CLASSES`; the gem's lock drops `unicode-normalization` and `tinyvec`). No Ruby change.

## [v0.3.93](https://github.com/rhoella/rhoella/releases/tag/v0.3.93) — 2026-12-28

The official Unicode MessageFormat 2 conformance suite is vendored (rhoella/rhoella#411): `testsuite/mf2/` carries the 16 `unicode-org/message-format-wg` `test/tests/*.json` files at `f7de92a0593b` (462 cases) byte for byte with a commit + sha256 manifest — the rhoella-testsuite snapshot v0.1.18 carries the same copy and the three runtime legs now run it themselves (rhoella-rs 0.3.66, rhoella-ts 0.3.65, rhoella-py 0.3.63: 462/462 each). `tools/mf2_conformance.rb` reads the vendored copy and seal-verifies every file (462/462, the report regenerated), `tools/vendor_mf2_suite.rb` re-vendors at `SUITE_COMMIT` (`--check` verifies the copy), and `tools/mf2_upstream_watch.rb` (the `upstream watch` workflow, weekly + dispatch) reports drift against `message-format-wg` main and the next `cldr-json` release without gating (rhoella/rhoella#416). The native core lock moves to rhoella 0.3.65 (the compiled CLDR plural rules — the lock PR merged after the 0.3.92 tag). No library change.

## [v0.3.92](https://github.com/rhoella/rhoella/releases/tag/v0.3.92) — 2026-12-27

The x64-mingw-ucrt platform gem is built with Rust 1.100.1 again — the last toolchain without native windows-gnu TLS — fixing the load-order abort of rhoella/rhoella#410 (metanorma/metanorma-pdfa#199): a DLL built with `has_thread_local` (Rust 1.101.0) has no TLS block on threads that existed before it was loaded, and the first std `thread_local!` access from such a thread aborts the host (AccessError in `LocalKey::with`). The cross image now installs 1.100.1 and forces `RUSTUP_TOOLCHAIN="1.100.1"` in `/etc/rubybashrc` (overriding `rust-toolchain.toml`); the fleet pin stays 1.101.0 with this one explicit exception, which the release-invariant step asserts. A new late-load platform smoke — a thread spawns, the gem is required, the engine runs from that thread — gates the artifact on every platform (ci.yml and release.yml). No library change: the native core is still rhoella 0.3.64.

## [v0.3.91](https://github.com/rhoella/rhoella/releases/tag/v0.3.91) — 2026-12-27

MessageFormat 2 is now the full Unicode MessageFormat 2 specification (rhoella/rhoella#269, #405): **the official `unicode-org/message-format-wg` conformance suite passes 462 of 462 cases** (`tools/mf2_conformance.rb`, suite commit `f7de92a0593b`: 259 string assertions, 20 parts assertions, 462 error assertions — the emitted errors in order, and none when the suite expects none). The v1 core subset (0.3.61) is replaced by the specification's grammar and semantics: unquoted literals and the full Unicode name classes (`{world}`, `{+}`, `{🥔}`, `{0e1}`); `.match` pattern selection with exact numeric keys, CLDR plural and ordinal keywords, `select` (`plural`/`ordinal`/`exact`, literal only), catch-all precedence and NFC key comparison; markup (`{#tag}`, `{#tag/}`, `{/tag}`, options) and attributes; the default function registry — `:string`, `:number` (intl-NumberFormat options: `signDisplay`, `useGrouping`, `minimumIntegerDigits`, `minimum/maximumFractionDigits`, `minimum/maximumSignificantDigits`, `trailingZeroDisplay`, `roundingPriority`, `roundingIncrement`, `roundingMode`), `:integer` (its resolved value is the rounded integer), `:percent`, `:offset`, `:currency` (locale currency pattern, display symbol/narrowSymbol/code/name/never, `currencySign`, `fractionDigits` from the currency's CLDR digits), `:date`/`:time`/`:datetime` (ISO literals, `fields`/`length`/`precision`, the locale's CLDR date skeletons and calendar symbols), plus rhoella's RBNF `:spellout`/`:ordinal`; the data-model validation (`Rhoella::MF2::DataModelError` with the specification's `type`: `duplicate-declaration`, `duplicate-option-name`, `duplicate-variant`, `missing-fallback-variant`, `missing-selector-annotation`, `variant-key-mismatch`); the specification's fallback shapes (`{|literal|}`, `$var`, `:fn`) and the recoverable error list (`errors:` — `Rhoella::MF2::Issue`: `unresolved-variable`, `unknown-function`, `bad-operand`, `bad-option`, `bad-selector`, `bad-variant-key`); `u:dir`/`u:id`; the Default Bidi Strategy (`bidi_isolation: :default` — now the default for a string result — wraps placeholder values in LRI/RLI/FSI … PDI per the message direction from the locale's CLDR layout data, `:none` disables it); and the parts result (`Rhoella.mf2_format_parts`: `text`, `markup`, `bidiIsolation`, `string`/`number`/`datetime`/`fallback`). A `functions:` registry now extends the default registry (host callables as before; a handler object with `resolve(operand, options, ctx)` returning a `Rhoella::MF2::Value` for selection/direction). `tools/mf2_oracle.rb` regenerates `testsuite/fuzz/mf2-oracle.json` as `version: 2` (182 cases: `want`, `errors`, `parts`, data-model and syntax errors, `bidi_isolation`) replayed by `spec/mf2_spec.rb` and the sibling legs. Canonical name/key comparison is Ractor-safe: the main Ractor uses `String#unicode_normalize`, a worker Ractor composes NFD from the baked tables plus a new `Rhoella::Collation::CANONICAL_COMBINING_CLASSES` table (the combining classes `unicode_normalize` cannot read from a worker). `docs/messageformat2.md` is the full contract; `docs/messageformat2-conformance.md` is regenerated (462/462, no failures).

## [v0.3.90](https://github.com/rhoella/rhoella/releases/tag/v0.3.90) — 2026-12-27

The Windows x64-mingw-ucrt crash (rhoella/rhoella#390) is fixed at the root. The 0.3.88–0.3.89 releases pinned Rust to 1.100.1 — the release before Rust 1.101.0 enabled native TLS on `*-windows-gnu` (rust-lang/rust#159021) — because the official rake-compiler-dock 1.13.0 x64-mingw-ucrt image's xpack mingw-w64-gcc 12.4.0 ships binutils 2.42, which cannot produce working section-relative relocations for the Windows TLS model (the first native `thread_local` access in the loaded DLL segfaulted). The image now replaces `/xpack-mingw` with xpack mingw-w64-gcc 15.2.0-2 (sha256-pinned; binutils 2.45, POSIX thread model) and asserts the ld version at image build; the fleet Rust pin returns to 1.101.0 (`rust-toolchain.toml`, every cross Dockerfile, the native CI job). The 1.101.0-built x64-mingw-ucrt gem passes the Windows platform smoke — the CI and release gate from rhoella/rhoella#394 — proving the toolchain fix, not the pin, is what holds. No Ruby code change.

## [v0.3.89](https://github.com/rhoella/rhoella/releases/tag/v0.3.89) — 2026-12-27

Release confidence after the 0.3.87 Windows crash (rhoella/rhoella#390). `Rhoella::Native.build_info` (rhoella/rhoella#395) reports the provenance of the loaded extension — `rustc`, `rustc_commit`, `rustc_date`, `target`, `profile`, the locked `rhoella` core version, `magnus` and `magnus_vendored` — as a frozen `Rhoella::Record`, nil on the reference engine; `rhoella doctor` prints it. The Rust toolchain is pinned to 1.100.1 in the three places the release-invariant step keeps equal: `rust-toolchain.toml` (local and CI builds), every cross image's `RUSTUP_DEFAULT_TOOLCHAIN` (floating `stable` on nine images), and the native CI job — the release before Rust 1.101.0 enabled native TLS on `*-windows-gnu`, which the x64-mingw-ucrt image's binutils cannot link yet. Every cross-built platform gem is now installed and exercised on a runner that executes it (rhoella/rhoella#394): `platform-smoke` on `ubuntu-latest`, `ubuntu-24.04-arm`, `macos-15`, `macos-15-intel`, `windows-latest` (Ruby 4.0 and 3.4) and `windows-11-arm`, and `container-smoke` for the armv7 and musl gems inside `ruby:3.4` / `ruby:3.4-alpine` under QEMU — each runs `.github/scripts/platform_smoke.rb` (`require "rhoella"` through the load-time publish and a CLDR-backed surface on the Rust engine) in `ci.yml` whenever the cross-image matrix runs, and in `release.yml` gating `native-publish`. The official Unicode MessageFormat 2 conformance suite is now run and scored (rhoella/rhoella#397): `tools/mf2_conformance.rb` fetches the unicode-org/message-format-wg suite at a pinned commit, classifies every case by the v1 subset's scope, runs it through `Rhoella.mf2_format` and writes `docs/messageformat2-conformance.md` — 54 of 84 in-scope cases pass (64.3%), 153 of 174 error-behaviour cases pass, and the 378 cases using features outside the subset (bidi isolation, unquoted literals, the unmapped functions, `.match`, attributes, markup, u-options) pass 159 anyway. No engine behaviour change.

## [v0.3.88](https://github.com/rhoella/rhoella/releases/tag/v0.3.88) — 2026-12-26

The x64-mingw-ucrt gem crashed on Windows at `require "rhoella"` (rhoella/rhoella#390). Rust 1.101.0 (released 2026-12-24) enabled native TLS on `*-windows-gnu` (rust-lang/rust#159021), which requires binutils ≥ 2.44; the rake-compiler-dock 1.13.0 x64-mingw-ucrt image's xpack mingw-w64-gcc 12.4.0 ships older binutils, so the first native `thread_local` access in the loaded DLL faults — the std `HashMap` `RandomState` keys inside `RhoellaNative::Cldr.set_data_dir`, which the load-time `publish_ractor_state!` calls (every Ruby 3.2–4.0 on Windows hit it; the 0.3.85 gem, built with Rust 1.100.1, did not). The image pins the Rust toolchain to 1.100.1 (`docker/Dockerfile.x64-mingw-ucrt`); the aarch64-mingw-ucrt gnullvm target (llvm-mingw lld) already used native TLS and is unaffected. A `windows-smoke` job now loads the cross-built x64-mingw-ucrt gem on a `windows-latest` runner (Ruby 4.0 and 3.4): it runs in the `cross-image` CI and gates `native-publish` in the release workflow before any platform gem is pushed. No Ruby code change.

## [v0.3.87](https://github.com/rhoella/rhoella/releases/tag/v0.3.87) — 2026-12-26

The Ruby 4.1 platform gems are cross-built against the released Ruby 4.1.0 headers (rhoella/rhoella#379). rake-compiler-dock 1.13.0 carries Ruby 4.1.0 final (rake-compiler-dock#222, PR #226), but rb-sys has not rebuilt its `rbsys/*` images for it — oxidize-rb/rb-sys#816 is open, and they still bake the 1.13.0 rc1 image with 4.1.0-preview1 — and the official image carries no Rust toolchain. `docker/` vendors the rb-sys layer (rustup and the target, libclang, cmake, the per-target CC/AR/linker environment, `rb-sys-dock`; MIT, `docker/LICENSE-rb-sys-MIT`) on top of the official `ghcr.io/rake-compiler/rake-compiler-dock-image:1.13.0-mri-<platform>` images, one Dockerfile per platform. The release run builds the image for its platform (local load only), asserts its cross-ruby tree is the released `ruby-4.1.0` with no prerelease, and hands it to rb-sys-dock through `RCD_IMAGE` (`RUBY_CC_VERSION=4.1.0:4.0.7:3.4.11:3.3.12:3.2.11`; no `tag:` — the image is ours). The glibc base images are the `-linux-gnu` ones and `RUBY_TARGET` names the published platform, so the gem tags stay `-linux-gnu` / `-linux-musl` (rake-compiler-dock#117). The `cross-image` CI job builds the image for every platform in the release matrix and runs one whole cross-gem build through each on PRs that touch `docker/`; the release-invariant step asserts every `Dockerfile.*` is based on the official 1.13.0 image and that the rc image pin is gone (the fleet release audit's `rhoella 4.1 dock` row now passes). The 1.13.0 base image is Ubuntu 22.04, whose default clang is llvm-14: the six platform Dockerfiles vendored with rb-sys's `llvm-10` `LIBCLANG_PATH` (arm-linux-gnu, arm-linux-musl, arm64-darwin, x86_64-darwin, x64-mingw-ucrt, aarch64-mingw-ucrt) failed `rubybashrc.sh`'s check at image build in the 0.3.86 tag run (nothing was published under 0.3.86 — the run stopped at the platform builds, before any publish); they now point at `/usr/lib/llvm-14/lib`. The two mingw-ucrt images take their sysroots from the 1.13.0 image: x64 `/xpack-mingw/x86_64-w64-mingw32` (xpack — no clang of its own, so bindgen gets `--target=`, `--sysroot=` and the sysroot and libclang resource includes explicitly) and aarch64 `/llvm-mingw/aarch64-w64-mingw32` (llvm-mingw — rb-sys's recipe, `--target=` + `--sysroot=` only; bindgen's include detection runs the llvm-mingw clang on `PATH`, and an explicit libclang resource-dir `-I` beside it collides on the `__CLANG_STDINT_H` guard of the two `stdint.h` wrappers, leaving the fixed-width typedefs undefined). Ruby 4.1 moved the index/length APIs (rb_str_*, rb_ary_*, the debug inspector, …) to `rb_len_t`, which is `int64_t` on 64-bit Windows where `c_long` is `int32`: magnus 0.9.4's `as c_long` casts fail the mingw-ucrt builds (E0308; the latest magnus is 0.9.4). A vendored magnus 0.9.4 (`ext/rhoella_native/vendor/magnus`, `[patch.crates-io]` in the workspace `Cargo.toml`) infers the cast target from the binding signature (`as _`) instead — the correct type on every Ruby and platform; the patch ships in the gem (the source gem compiles the extension on install) and is dropped when a magnus release carries the fix. No Ruby code change.

## [v0.3.85](https://github.com/rhoella/rhoella/releases/tag/v0.3.85) — 2026-12-26

Ruby 4.1.0 final is a supported Ruby: the whole platform set is rebuilt for this release, and the 4.1 binaries — `lib/rhoella/4.1/rhoella_native.*` in every platform gem — run the Rust engine on the released 4.1.0 (`Rhoella::Native.engine` is `"rust"`; CRuby compiles the extension ABI-version check only into prerelease builds, so the binary built by the dock image's 4.1.0-preview1 loads on the final, rhoella/rhoella#379). Verified on 4.1.0 final on both engines (442/442, the Ractor/Context lanes, byte-identical vectors, the upstream fixtures, the CLI, the compile-on-install path). CI's `ruby-version: "4.1"` lanes run the released 4.1.0 through `ruby/setup-ruby@v1` (rhoella/rhoella#382, #383 — the earlier hard pin still resolved `4.1` to 4.1.0-preview2). The library is warning-clean under `ruby -w` on 4.1.0: the eager-load binds the constants it materializes instead of referencing them in void context, and the generated NFD decomposition table's closing `module` lines carry their indentation. The 4.1 binary's rebuild against the 4.1.0 final cross-build headers follows rake-compiler-dock's stable release with 4.1.0 (rake-compiler-dock#222); the fleet release audit's `rhoella 4.1 dock` row is the trigger.

## [v0.3.84](https://github.com/rhoella/rhoella/releases/tag/v0.3.84) — 2026-12-25

Ruby 4.1.0 final support statement (rhoella/rhoella#379) — a documentation release; no engine, data or API change. Ruby 4.1.0 was released on 2026-12-25. The platform gems' 4.1 binary — built by the cross-gem dock image's Ruby 4.1.0-preview1 — loads on the released 4.1.0: CRuby compiles the extension ABI-version check only into prerelease builds (`configure.ac` defines `RUBY_ABI_VERSION` only when `RUBY_PATCHLEVEL` is negative), so the `incompatible ABI version of binary` rejection seen on 4.1.0-preview2 (#331) never fires on a released Ruby, and `Rhoella::Native.engine` is `"rust"` on 4.1.0 final. Verified on 4.1.0 final: 442/442 on both engines, the Ractor/Context lanes, byte-identical vectors, the upstream fixtures (39 conformance, 172 behavior asserts), the CLI, and the compile-on-install path (`rake compile` through the stable-API compiled fallback). The 4.1 binary is still compiled against preview1 headers; the rebuild against the 4.1.0 final headers waits for a cross-build image that carries 4.1.0 (rhoella/rhoella#379). README, docs/native-engine.md and the release workflow's dock comment state the 4.1.0-final behaviour.

## [v0.3.83](https://github.com/rhoella/rhoella/releases/tag/v0.3.83) — 2026-12-25

The native core moves from rhoella 0.3.59 to **0.3.63** (`ext/rhoella_native/Cargo.toml` + the workspace `Cargo.lock`): 0.3.60 adds the in-memory CLDR data source for hosts without a filesystem, 0.3.61–0.3.62 move the wasm crate to rhoella-ts and carry the crates.io metadata, and 0.3.63 is the Context architecture — Data (the source location, the sealed manifest and the parsed artifacts) and Context (the compiled RBNF rule groups and collation comparators) as explicit layers behind the one lock, cleared together on a source change. The fleet release audit (rhoella-testsuite `tools/release_audit.rb`) tolerates at most two patch releases of core-lock lag; the lock had been four behind. The full parity suite (442 examples, native and reference engines), the 133-probe Ractor sweep, the upstream fixtures, the fuzz corpus and the native differential pass unchanged on the new core; no Ruby API changes.

## [v0.3.82](https://github.com/rhoella/rhoella/releases/tag/v0.3.82) — 2026-12-24

The Ractor audit (rhoella/rhoella#371, #372, #373). A fresh-process sweep — `require "rhoella"` + `data_path=` in the main Ractor, then the full 133-probe public-surface sweep in a worker — failed on Ruby 3.1–3.3 (121/133 errors) and passed on 3.4+: Ruby < 3.4 forbids an autoload (`Ractor::UnsafeError`) and any `require` (`Ractor::IsolationError` on RubyGems' activation monitor) from a non-main Ractor, and the worker hit the first constant the main Ractor had not loaded — the `Rbnf` / `PluralRules` / `MF2` / `CST` autoloads, the nested `Collation::NFD_DECOMPOSITIONS`, and `Digest::SHA256` (the digest gem requires `digest/sha2` lazily on first reference). `Rhoella.publish_ractor_state!` (the load-time autopublish) now runs `Rhoella.eager_load_for_ractors!`, materializing every lazily loaded public-API constant in the main Ractor before any worker runs (the CLI autoload stays lazy); the same fresh sweep is 133/133 on 3.1, 3.2, 3.3, 3.4, 4.0 and 4.1. Worker Ractors need Ruby ≥ 3.1 (3.0 forbids class/module ivar and `ENV` access from non-main Ractors). Host configuration is main-Ractor state: `Rhoella::Cldr.data_path=`, `Rhoella::Collation.data_path=`, `Rhoella::Punctuation.data_path=` and `Rhoella::Native.set_data_dir` raise `Ractor::IsolationError` from a worker Ractor — a worker's `data_path=` used to re-point the process-global native core while the shared data layer ignored it, breaking the main Ractor's next call. The Ractor conformance spec now runs the full 133-probe sweep (`spec/support/ractor_probes.rb`) inside a worker of a fresh process whose main Ractor never called a surface (equal to a main-Ractor run), pins the eager loading and the configuration guard, and the CI Ractor lane covers Ruby 3.1–4.1 (was 4.0/4.1).

## [v0.3.81](https://github.com/rhoella/rhoella/releases/tag/v0.3.81) — 2026-12-24

The Linux glibc platform gems now publish as `-linux-gnu` (`x86_64-linux-gnu`, `aarch64-linux-gnu`, `arm-linux-gnu`) instead of the generic `-linux` tag, so the platform set is `-linux-gnu` + `-linux-musl` and never the `-linux` + `-linux-musl` pair rake-compiler-dock#117 warns against: the generic `-linux` tag also matches musl hosts, and some bundler/rubygems versions then install the glibc build on a musl system (the tagging nokogiri, sqlite3 and grpc ship). The release workflow maps the cross-gem matrix's generic Linux platform names to the gnu names; rb-sys publishes no `arm-linux-gnu` image alias, so that build pins `RCD_IMAGE` to the `rbsys/arm-linux` image (the same container, `RUBY_TARGET` stays `arm-linux-gnu`); the source-publish platform wait expects the gnu names, and the CI release-invariant step asserts the mapping. Musl users need bundler ≥ 2.5.6 (rubygems#7432).

## [v0.3.80](https://github.com/rhoella/rhoella/releases/tag/v0.3.80) — 2026-12-23

The Context architecture conformance completes (rhoella/rhoella#362): the public API runs inside `Ractor.new` with no setup or publish step — the library resolves and publishes the sealed package directories into `Rhoella::Data` as it loads in the main Ractor and after every `data_path=` (`RHOELLA_NO_AUTOPUBLISH=1` opts out; `Rhoella.publish_ractor_state!` remains), and the explicit-path configuration lives in the shared data layer (`Rhoella::Data.explicit_path` / `set_explicit_path`) rather than a module ivar. Every public operation accepts an explicit `context:` — the module functions through the RecordReturns wrapper, `Collation.for_locale` / `compare` / `sort_key` / `search` and `Punctuation.locales` / `variants` / `resolve` / `metadata` / `profile` — running that call under the given `Rhoella::Context` (`Rhoella::Context.with(ctx)`) without disturbing `Context.current`. `spec/ractor_conformance_spec.rb` is the conformance spec: the public API inside `Ractor.new` in a fresh process with no setup or publish call, main-Ractor context state not leaking into workers, the explicit-context seam on every surface family, and `Context.with` restore semantics; CI runs it on Ruby 4.0 and 4.1 in the pure-reference lane.

## [v0.3.79](https://github.com/rhoella/rhoella/releases/tag/v0.3.79) — 2026-12-23

The Context architecture completes on the Ruby side: the last module ivar — `Rhoella::Native`'s tracked core data directory — moves into the shared data layer as `Rhoella::Data.dir(:core)` (`Native.set_data_dir` re-points it with overwrite semantics, `Data.set_dir`; nil detaches), so the native core's data location is global read-only configuration like the package directories it is derived from, and no module in the reference keeps state of its own outside `Rhoella::Data` (read-only, shared by identity) and `Rhoella::Context` (per-thread compiled state). The same two-layer split lands in the other legs in this wave (rhoella-rs 0.3.63, rhoella-ts 0.3.61, rhoella-py 0.3.59).

## [v0.3.78](https://github.com/rhoella/rhoella/releases/tag/v0.3.78) — 2026-12-23

The Context architecture (owner ruling 2026-12-23): global read-only content is SHARED across Ractors — `Rhoella::Data` is the read-only data layer, holding the resolved package directories and every loaded artifact (manifest, baked JSON, punctuation profiles, derived indexes) as one deep-frozen, shareable object per artifact that every Ractor reads by identity; context information is NOT shared — `Rhoella::Context.current` is the per-thread context owning the compiled state (RBNF rule groups, collation comparators) and a worker's own shareable copies of data the main Ractor has not loaded (a worker never writes the shared store). The three surfaces rewired onto it (`Rhoella::Cldr`, `Punctuation`, `Collation`): the duplicated dir-resolution + memo-store machinery (module ivar on the main Ractor, Thread-local slot in workers) is gone, `reset!`/`data_path=` drop the shared entries and the context state together, and the collation tailoring/root-table reads are cached as shared data instead of re-parsed per call. `Rhoella.publish_ractor_state!` and the per-module entry points keep their contract (resolve + seed before spawning workers). `spec/context_architecture_spec.rb` pins the properties: identity sharing of a loaded artifact with workers, worker-only loads staying out of the shared store, per-Ractor contexts, and the two-layer reset. Also in this release: `vendor/cldr` + `CLDR_PACKAGE_REF` at rhoella-cldr v0.2.44, and the concurrent-Ractor spec's workers return a SHA-256 of their own result computed inside the Ractor so a flake names its layer — a matching digest with a differing or nil transferred Hash is a CRuby return-value transfer defect, not an engine race (rhoella/rhoella#336).

## [v0.3.77](https://github.com/rhoella/rhoella/releases/tag/v0.3.77) — 2026-12-23

Diagnostics and CI hardening (rhoella/rhoella#338–#349): `Rhoella::Native.load_error` records the first failed extension load (e.g. an ABI-rejected bundle on a Ruby the binary was not built for), and `rhoella doctor` prints the engine, extension state and load error, the CLDR package directory and the seal check. The reference suite runs on a Ruby 3.0–4.1 CI matrix — `tools/run_behavior.rb` now requires `date` (not autoloaded on 3.0/3.1) and the vector/oracle JSON goes through `StableJson.pretty` so the byte-identical regeneration holds across json gem versions (empty objects and arrays inline). Release builds assert each cross-built platform gem carries the native library for every `RUBY_CC_VERSION` minor and that the 4.1 binary defines the compiled stable-API symbols (`assert_platform_gem.rb`), the release-invariants CI check asserts the cross-gem 4.1 contract, workflow concurrency groups were added (ci/fuzz; release serialized), the native CI job builds through extconf (`rake compile`), the dead `stable-ruby-versions` blocks were dropped, the vendor fixture moved to rhoella-cldr v0.2.43, `docs/native-engine.md` and `docs/cli.md` ship in the gem, `.rspec` runs in random order, and the two `send` call sites in the reference are gone. The platform-gem assertion requires 3.2/3.3 everywhere except aarch64-mingw-ucrt (Windows ARM64 has no such Ruby builds).

## [v0.3.75](https://github.com/rhoella/rhoella/releases/tag/v0.3.75) — 2026-12-23

The Darwin Ruby 4.1 platform gems work (rhoella/rhoella#333): the 0.3.74 `arm64-darwin` and `x86_64-darwin` 4.1 bundles were missing rb-sys's compiled stable-API symbols (`impl_rarray_len` / `impl_rstring_len` / `impl_rstring_ptr` undefined → `dyld: missing symbol called` on the first native call). In the rb-sys darwin dock images the osxcross tool wrappers (`CC_aarch64_apple_darwin=aarch64-apple-darwin-cc` etc.) are shebang-less scripts that rb-sys-build's tool probe cannot spawn, so it fell back to the host `cc` and the cross link silently dropped the foreign-arch archive; `extconf.rb` now routes the `*-apple-darwin` `CC`/`AR` wrappers through `sh` (path-resolved). Linux and mingw 4.1 bundles were already fine.

## [v0.3.74](https://github.com/rhoella/rhoella/releases/tag/v0.3.74) — 2026-12-22

Ruby 4.1 platform gems (rhoella/rhoella#319): the release cross-gem build now includes Ruby 4.1 alongside 3.2–4.0 — `RUBY_CC_VERSION: "4.1.0:4.0.7:3.4.11:3.3.12:3.2.11"` with the rc2 dock image tag (`docker-rake-compiler-dock-1.13` in the rbsys/* repositories; rb_sys 0.9.130 pins rake-compiler-dock 1.12.0, whose cross-rubies map and image have no Ruby 4.1; rb-sys-dock reads RUBY_CC_VERSION directly when `--ruby-versions` is omitted, and the `tag` selects the rc2 dock image). The extension's stable-API compiled fallback is set in `extconf.rb` (`use_stable_api_compiled_fallback = true`, the rb_sys/mkmf seam) instead of the rb-sys Cargo feature; `extconf.rb` also exports `RB_SYS_STABLE_API_COMPILED_FALLBACK=1` into the build env (Cargo withholds the `--cfg` rustflag from build scripts in a `--target` cross build, so the docker cross-gem path needs the env var), and the direct cargo builds in CI and fuzz carry the same variable. Drop both when a stable rb_sys ships a 4.1-capable dock.

## [v0.3.72](https://github.com/rhoella/rhoella/releases/tag/v0.3.72) — 2026-12-22

The 0.3.70 shareable-Method builtins load on Ruby < 4.0 again: `Ractor.make_shareable(Method)` works on Ruby 4.0+ but raises `Ractor::Error` on Ruby 3.4 and earlier (breaking `require "rhoella"` there since 0.3.70); `Rhoella.shareable_callable` keeps the shareable Method on 4.0+ (the parallel-Ractor abort workaround, rhoella/rhoella#306) and falls back to a shareable lambda on older Rubies.

## [v0.3.71](https://github.com/rhoella/rhoella/releases/tag/v0.3.71) — 2026-12-22

The Ractor spec un-gated (rhoella/rhoella#306): with the 0.3.70 shareable-Method workaround, `spec/ractor_spec.rb` now runs the concurrent-workers example (four parallel worker Ractors, all equal to main) on every supported Ruby — the Ruby 4.1+ skip is gone (verified 6/6 runs on 4.0.7). `tools/ractor_stress.rb` is the regression stress for the workaround (clean on 4.0.x since 0.3.70; before it aborted), and its header says so. Spec/docs only — no library change.

## [v0.3.70](https://github.com/rhoella/rhoella/releases/tag/v0.3.70) — 2026-12-22

Parallel Ractor workers work on Ruby 4.0 (rhoella/rhoella#306): the abort came from calling the shareable builtin lambdas — a shareable Proc called concurrently from several Ractors hits a CRuby 4.0 memory-corruption defect (`Ractor.make_shareable(lambda { |s| s.sub(/0+\z/, "") })` from 4 Ractors aborts; the same call via a module method or a shareable `Method` does not). `Rhoella::Functions::NUMBER` / `SPELLOUT` / `ORDINAL` / `LIST` and MF2's `"string"` function are now module methods wrapped as shareable `Method` objects (`Ractor.make_shareable(method(:number))`) — same `.call(value, **opts)` interface, shareable table. After the change the 4-worker stress that aborted ~60% of runs is 6/6 clean on 4.0.7 and the gsub-only probe set 4/4 (was 4/4 aborts); Ruby 4.1 (per-Ractor GC) needs no workaround. The workaround is tracked for reversion in rhoella/rhoella#315 once Ruby ships the fix.

## [v0.3.69](https://github.com/rhoella/rhoella/releases/tag/v0.3.69) — 2026-12-22

Ractor parallelism works on Ruby 4.1 (rhoella/rhoella#306): the CRuby 4.0 heap corruption under parallel Ractors is fixed by Ruby 4.1's per-Ractor GC — verified on 4.1.0-preview1 with the same 4-worker stress that aborts Ruby 4.0.7 / 4.0.10 in a majority of runs (24/24 clean on 4.1 vs ~60% aborts on 4.0; the abort reproduces with the native extension unloaded, so it is the runtime, not the engine). `spec/ractor_spec.rb` gains a concurrent-workers example (four parallel workers, all equal to main) that runs on Ruby 4.1+ and skips with the reason on 4.0; the README Ractors section notes the 4.1 fix.

## [v0.3.68](https://github.com/rhoella/rhoella/releases/tag/v0.3.68) — 2026-12-22

The Ractor surface sweep covers the whole public surface: `RactorSurfaceProbes.run` in `spec/ractor_spec.rb` grows from 106 to 133 worker-vs-main parity probes — the remaining CLDR methods (`character_fallback`, `character_label` / `character_label_pattern`, `code_pattern`, `context_transform`, `coordinate_unit_name` / `coordinate_unit_pattern`, `date_interval_pattern`, `day_period`, `interval_format_fallback`, `subdivision_alias` / `subdivision_contains` / `subdivision_container` / `subdivision_containment`, `territory_containment` / `territory_contains` / `territory_containers`, `typographic_name`, `unit_compound_pattern`, `unit_preference`, `unit_sequence`), `Rhoella.punctuation` variants and `Rhoella::Punctuation.resolve`, `Rhoella::CST::Stream` (feed/finish), `Rhoella::Bundle#register`, and the `Rhoella.format` / `NUMBER` option forms. Spec-only change (no library code changed).

## [v0.3.67](https://github.com/rhoella/rhoella/releases/tag/v0.3.67) — 2026-12-22

The reference (pure-Ruby) collation comparator works in non-main Ractors (rhoella/rhoella#301): its per-codepoint canonical decomposition no longer calls `String#unicode_normalize` — whose Ruby implementation keeps a mutable global cache a non-main Ractor cannot read — a baked shareable table `Rhoella::Collation::NFD_DECOMPOSITIONS` (2,081 canonical decompositions) plus the UAX #15 Hangul algorithm reproduce `unicode_normalize(:nfd)` for every code point (verified across the whole 0x110000 range), so `Rhoella::Collation.compare` / `sort_key` / `search` run in workers under `RHOELLA_ENGINE=ruby` too (the 0.3.66 named-error guard is replaced by the working engine). `spec/ractor_spec.rb` is a full Ractor suite: a 106-probe worker-vs-main parity sweep (Fluent formatting and the function registry, ~70 CLDR locale surfaces, punctuation, collation, MessageFormat 2, CST), the reference comparator in a worker, the decomposition-table parity, and repeated sequential workers (parallel worker Ractors are left out: CRuby 4.0 has an open heap-corruption bug under parallel Ractors, ruby/ruby Bug #22075).

## [v0.3.66](https://github.com/rhoella/rhoella/releases/tag/v0.3.66) — 2026-12-22

Ractor follow-ups (rhoella/rhoella#300, rhoella/rhoella#301, rhoella/rhoella#302): `Rhoella.mf2_format` works in non-main Ractors — `Rhoella::MF2::DEFAULT_FUNCTIONS`'s `"string"` lambda is shareable, so the table is a shareable constant and the worker no longer hits `Ractor::IsolationError` on the constant read (`spec/ractor_spec.rb` now probes MF2); the reference (pure-Ruby) collation comparator raises a named `Rhoella::Collation::Error` in a worker Ractor naming the native comparator as the worker-safe engine — its `String#unicode_normalize` call keeps a mutable global cache a non-main Ractor cannot read (previously a bare `Ractor::IsolationError` from inside the normalizer) — with a reference-only worker spec; the README gains a Ractors section (`Rhoella.publish_ractor_state!` and the worker contract).

## [v0.3.65](https://github.com/rhoella/rhoella/releases/tag/v0.3.65) — 2026-12-22

The engine is usable from non-main Ractors (rhoella/rhoella#298; part of the Metanorma fractor/Ractor work): the native extension declares itself Ractor-safe (`rb_ext_ractor_safe(true)` in the Magnus init — the core's data dir is seeded once in the main Ractor and only read afterwards); `Rhoella::Functions::NUMBER` / `SPELLOUT` / `ORDINAL` / `LIST` are shareable lambdas, so Fluent formatting runs in workers; the `Rhoella::Record` wrappers are string-compiled (`module_eval`) instead of `define_method` with unshareable Procs; `Rhoella::Cldr`, `Rhoella::Punctuation` and `Rhoella::Collation` keep their memo stores per Ractor (a module hash on the main Ractor, a Thread-local slot in a worker) and publish the resolved package directories as frozen strings for workers; `Rhoella.publish_ractor_state!` (main Ractor) resolves the directories and seeds the native core before workers are spawned (also per module: `Cldr` / `Punctuation` / `Collation` / `Native` `.publish_ractor_state!`). A worker that formats without a prior publish raises the loud missing-package error. The native comparator is the worker-safe collation engine; the reference collation's pure-Ruby normalizer caches stay main-only. `spec/ractor_spec.rb` exercises the surfaces from worker Ractors.

## [v0.3.64](https://github.com/rhoella/rhoella/releases/tag/v0.3.64) — 2026-12-20

The Ruby API returns structured objects instead of hash key access (rhoella/rhoella#293): every locale-data surface returns `Rhoella::Record` — a `Hash` subclass readable as attributes (`Rhoella.week_data("en").first_day`, `Rhoella.number_format("hi").symbols.decimal`, nested records and arrays of records too) — with `[]`, `dig`, `keys`, `to_h` and `to_json` kept working and a sealed record still frozen; `Rhoella::CST.parse` returns a `Document` of `Entry` structs (`entry.kind`, `entry.span`, `entry.id`, `entry.attributes` of `Attribute` structs) and `Rhoella::CST.diagnostics` returns `Diagnostic` structs; `testsuite/fuzz/cst-oracle.json` is unchanged; `docs/fluent-engine.md` and the README document the objects.

## [v0.3.63](https://github.com/rhoella/rhoella/releases/tag/v0.3.63) — 2026-12-20

The concrete syntax tree and the incremental parser (rhoella/rhoella#271) — the fluent-engine boundary overturn: `Rhoella::CST.parse(source)` is a lossless, span-carrying CST beside the parser (contiguous entries: `comment` / `blank` trivia, `message` nodes with `id`, `id_span`, `attributes: [{name, name_span, span}]`, `junk`; code-point spans and 1-based line/column; `CST.print` round-trips — parse -> print -> parse identical on the 39 upstream fixtures); `Rhoella::CST::Stream` (feed/finish) is the incremental parser — chunk boundaries never split a node, junk recovery crosses chunks, the emitted entries equal `CST.parse` of the whole input; `Rhoella::CST.diagnostics(source)` is the first span consumer — the parser's error records with line/column/span. `tools/cst_oracle.rb` generates `testsuite/fuzz/cst-oracle.json` (39 fixtures + 11 chunked stream runs + 4 diagnostics), replayed by `spec/cst_spec.rb` and the ports; `docs/fluent-engine.md` overturns the boundary.

## [v0.3.62](https://github.com/rhoella/rhoella/releases/tag/v0.3.62) — 2026-12-20

Runtime collation options and collation-based string search (rhoella/rhoella#270): `Rhoella::Collation.sort_key` / `compare` accept the runtime options — `strength:` (primary .. identical), `case_level:`, `case_first:` ("upper"/"lower" override), `numeric:` digit ordering, `ignore_punctuation:` — over the precompiled tailorings (the optioned sort key is the fixed-width v2 encoding; the default key is byte-identical to before); `Rhoella::Collation.search(haystack, needle, locale: nil, **options)` is the collation-based substring search ([start, end] code-point offsets or nil). The native binding carries the same options (`Native.collation_sort_key/compare` gain `options:`, plus `Native.collation_search`; the ext pins rhoella 0.3.59). `tools/collation_options_oracle.rb` generates the ICU-gated fixture `testsuite/fuzz/collation-options-oracle.json` (12 option sets x 1,540 pairs + 16 search vectors), replayed by `spec/collation_options_spec.rb` and the ports; `docs/collation.md` overturns the boundary.

## [v0.3.61](https://github.com/rhoella/rhoella/releases/tag/v0.3.61) — 2026-12-19

MessageFormat 2 — the v1 core subset (rhoella/rhoella#269): `Rhoella.mf2_format(source, params = {}, locale: "en-US", functions: nil)` and `Rhoella::MF2` sit BESIDE the Fluent engine (separate entry points, the Fluent path untouched): simple patterns with the four escapes (`\\ \{ \| \}`) and placeholders; expressions (`{ $var }`, `{ |quoted literal| }`, `{ 42 }`, `{ $var :function opt=value }`, `ns:name`); `.input {$var}` / `.local $x = {expr}` declarations and the `{{ pattern }}` body; the function registry mapped to the engine's functions (`:number` -> NUMBER locale-aware, `:string`, `:spellout` -> SPELLOUT, `:ordinal` -> ORDINAL; a host registry may be passed); the fallbacks (an unresolved variable renders `{$name}`, an unknown function or function argument error renders the placeholder source); named `Rhoella::MF2::SyntaxError`. `docs/messageformat2.md` is the scope decision (out of scope in v1: `.match`, the ICU functions, bidi isolation). `tools/mf2_oracle.rb` generates `testsuite/fuzz/mf2-oracle.json` (67 cases) replayed by `spec/mf2_spec.rb` and the three ports.

## [v0.3.60](https://github.com/rhoella/rhoella/releases/tag/v0.3.60) — 2026-12-19

Differential fuzzing (rhoella/rhoella#264): `tools/fuzz_parity.rb` — a seed-driven FTL generator (SplitMix64, deterministic: messages, terms, attributes, multiline patterns, placeables, select expressions, references and cycles, isolation characters, unicode/surrogate escapes, junk lines and malformed tails) recording the Ruby reference's construction-error records, has_message answers and format results as the corpus fixture `testsuite/fuzz/corpus.json` (seed 20261219) that the Rust, TypeScript and Python legs replay; `--seed` replay, `--emit`/`--replay`, the native raw-pattern differential (RHOELLA_ENGINE=rust against the reference; mismatches delta-shrunk, printing seed, outcomes and minimal input). CI runs the small seed budget per PR and `.github/workflows/fuzz.yml` the wide range weekly. `tools/cldr_sweep_oracle.rb` emits the all-locales sweep (`testsuite/fuzz/sweep.json`: 31 locale surfaces × the 96 baked locales), replayed by every leg and by `spec/cldr_sweep_spec.rb` against the native binding; `spec/fuzz_corpus_spec.rb` replays the corpus. Fix found by the fuzzer: `merge_adjacent_text` crashed (TypeError) on a zero-length string literal beside text (`m = a { "" }`) — a zero-length element now contributes no span.

## [v0.3.59](https://github.com/rhoella/rhoella/releases/tag/v0.3.59) — 2026-12-19

The rhoella CLI (rhoella/rhoella#267): the gem ships the `rhoella` executable — `rhoella lint FILE...` parses FTL resources and reports the parser's error records (exit 1 on errors); `rhoella validate FILE... [--locale LOCALE] [--cldr PATH]` cross-checks undefined message / term / attribute references, duplicate ids and the `NUMBER(...)` select keys against the sealed CLDR plural categories; `rhoella cldr verify` verifies the sealed data package and `rhoella cldr locales` lists it; `rhoella version`. Lint and validate never render (the engine boundary; a formatter is a CST concern). Tests: `spec/cli_spec.rb`; CI runs the CLI smoke.

## [v0.3.58](https://github.com/rhoella/rhoella/releases/tag/v0.3.58) — 2026-12-19

Docs only (rhoella/rhoella#263): `docs/locale-data-package.md` documents the one-command re-bake (`tools/bake_all.rb` — bake_cldr first, every family bake, `bake_delta.rb` twice, the crate payload, `verify_cldr.rb`; the clean-diff reproducibility gate; the bake-repro CI workflow) and the CLDR 50 migration checklist. No code or data change.

## [v0.3.57](https://github.com/rhoella/rhoella/releases/tag/v0.3.57) — 2026-12-19

The rgScope supplemental (rhoella/rhoella#261): `Rhoella.rg_scope` returns the 16 ordered rgPath XPath declarations from the CLDR repository's `common/supplemental/rgScope.xml` — an XML-only supplemental, not projected into cldr-json — the region-grouped value arrays (`currencyData/fractions`, `calendarPreferenceData`, `weekData`, `timeData`, `measurementData`, `unitPreferenceData`). The vendor fixture moves to rhoella-cldr **v0.2.41**; the magnus bridge dispatches through the Rust core 0.3.54; the rg-scope oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,316 artifacts).

## [v0.3.56](https://github.com/rhoella/rhoella/releases/tag/v0.3.56) — 2026-12-19

The numbers.json families (rhoella/rhoella#254, #260, #262): `Rhoella.compact_decimal_formats(locale)` returns the short/long compact decimal magnitude maps; `Rhoella.compact_decimal_pattern(locale, magnitude, count: "other", style: "short")` one pattern (the count falls back to `other`; `en` 1000 short → "0K", `fr` 1000 long count "1" → "mille"; nil for an unknown style, magnitude or locale); `Rhoella.currency_spacing(locale)` the before_currency / after_currency rules; `Rhoella.number_symbols_for(locale, numbering_system = "latn")` the per-numbering-system symbol record (`ar`/`arab`, `hi`/`deva`, `zh`/`hanidec`, …). The vendor fixture moves to rhoella-cldr **v0.2.40**; the magnus bridge dispatches through the Rust core 0.3.53; the 738-case numbers-families oracle pins the four legs; `docs/locale-data-package.md` documents the families and the widened inventory (1,315 artifacts).

## [v0.3.55](https://github.com/rhoella/rhoella/releases/tag/v0.3.55) — 2026-12-19

The cldr-misc families (rhoella/rhoella#255-#259): `Rhoella.locale_layout(locale)` returns the locale's text-direction facts (`character_order` left-to-right / right-to-left, `line_order` top-to-bottom) through the subtag ladder; `Rhoella.context_transforms(locale)` / `Rhoella.context_transform(locale, usage, context)` the usage → context → transform maps (`fr` languages/ui_list_or_menu → "titlecase-firstword"; the data-less locales take `{}`); `Rhoella.character_labels(locale)` / `Rhoella.character_label(locale, key)` / `Rhoella.character_label_pattern(locale, key)` the character-label maps (`digits` → "digit", `strokes_count_one` → "{0} stroke"); `Rhoella.typographic_names(locale)` / `Rhoella.typographic_name(locale, code)` the axis/style/feature names (`ital` → italic, `ital-subtype-1` → cursive, `de` → "Kursivstellung"); `Rhoella.exemplar_characters(locale)` the characters record. The vendor fixture moves to rhoella-cldr **v0.2.39**; the magnus bridge dispatches through the Rust core 0.3.52; the 3,681-case cldr-misc oracle pins the four legs; `docs/locale-data-package.md` documents the families and the widened inventory (1,312 artifacts).

## [v0.3.54](https://github.com/rhoella/rhoella/releases/tag/v0.3.54) — 2026-12-18

The last extension surfaces (rhoella/rhoella#248-#251): `Rhoella.locale_keywords(locale)` parses the BCP 47 `-u-` extension of a locale id — `de-u-co-phonebk` → `{"co" => "phonebk"}`, `en-US-u-ca-gregory-nu-latn` → `{"ca" => "gregory", "nu" => "latn"}`, a valueless key → `true`, multi-subtag values joined with `-`, `nil` when no `-u-` extension (or when the first singleton is not `u`); `Rhoella.segmentations(locale)` returns the segmentation metadata record (SentenceBreak / LineBreak / WordBreak / GraphemeClusterBreak with `standard` suppression lists, `variables`, `segment_rules`) and `Rhoella.sentence_suppressions(locale)` the SentenceBreak suppression list (`en` 151, `de` 241, `es` 164, `fr` 82, `it` 45, `pt`, `ru`) through the subtag ladder. `Rhoella.unit_gender(unit, locale, form:)` returns the unit's grammatical gender (`length-kilometer`/`de` → masculine; `duration-hour`/`de` → feminine; `nil` where none) and `Rhoella.unit_grammatical_pattern(unit, count:, locale:, form:, grammatical_case:)` the case-qualified pattern (`length-kilometer`/`de` dative/other → `{0} Kilometern`, genitive/one → `{0} Kilometers`; `nil` for an uncarried case). `Rhoella.emoji_derived_annotation(emoji, locale)` and `Rhoella.emoji_derived_annotations(locale)` cover the derived-annotation maps (the skin-tone and gender sequences — 77 locales, 167,512 entries; per-key ladder fallback). The vendor fixture moves to rhoella-cldr **v0.2.38**; the magnus bridge dispatches through the Rust core 0.3.51; the 123-case extensions oracle pins the four legs; `docs/locale-data-package.md` documents the families and the widened inventory (1,307 artifacts).

## [v0.3.53](https://github.com/rhoella/rhoella/releases/tag/v0.3.53) — 2026-12-18

The person names (rhoella/rhoella#245): `Rhoella.person_names(locale)` returns the locale's personNames record through the subtag ladder — the `givenFirst` / `surnameFirst` lists, the default `formality` and `length`, the space replacements, the `initial` / `initialSequence` patterns, the `personName` pattern graph and `sampleName`; `Rhoella.person_name_order(locale)` the locale's default name order (`givenFirst` or `surnameFirst`); `Rhoella.person_name_pattern(locale, order:, length:, usage:, formality:)` one pattern from the graph (defaults: the locale's order / length / formality, the `referring` usage; `en` default → `{given-informal} {surname}`). The vendor fixture moves to rhoella-cldr **v0.2.37**; the magnus bridge dispatches through the Rust core 0.3.50; the 287-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,228 artifacts).

## [v0.3.52](https://github.com/rhoella/rhoella/releases/tag/v0.3.52) — 2026-12-18

The BCP 47 keyword registry and the subdivision/zone aliases (rhoella/rhoella#242): `Rhoella.bcp47_keyword(key)` returns one extension keyword record — description, optional alias/value_type, and the value table (`ca` → calendar: `buddhist` "Thai Buddhist calendar", `gregory` with `alias: gregorian`, `islamicc` deprecated with `preferred: islamic-civil`; `m0` → the transform mechanism) across the `u` and `t` tables; `Rhoella.bcp47_keywords` the whole baked registry (29 `u` keys, 8 `t` keys, 1,080 values). `Rhoella.subdivision_alias(code)` returns the subdivision alias record (`cn11` → `cnbj`, `lud` → `lucl ludi lurd luvd luwi`; `replacement` / `reason`) and `Rhoella.zone_alias(zone_id)` the time zone alias record (`Africa/Timbuktu` → `Africa/Bamako`, `CST6CDT` → `America/Chicago`, `SystemV/PST8` → …); nil for unknown codes. The vendor fixture moves to rhoella-cldr **v0.2.36**; the magnus bridge dispatches through the Rust core 0.3.49; the 232-case oracle pins the four legs; `docs/locale-data-package.md` documents the families and the widened inventory (1,132 artifacts).

## [v0.3.51](https://github.com/rhoella/rhoella/releases/tag/v0.3.51) — 2026-12-18

The emoji annotations (rhoella/rhoella#239): `Rhoella.emoji_annotations(locale)` returns the locale's annotation map through the subtag ladder — the 78 baked CLDR annotation locales (65 complete 1,975-entry maps and 13 partial override maps — `en-AU` 310, `en-001` 492, `de-CH` 188, `es-419` 1,405; `en-US` → `en`, `de-AT` → `de`; `nil` for `bo`, `eo`, `nb-NO`, `xx`). `Rhoella.emoji_annotation(emoji, locale)` returns one emoji's `{"default" => [keywords…], "tts" => [name]}` record with per-key ladder fallback (`😀` in `en-AU` → `en`; `😃` → the `en-AU` override) and `nil` for an unknown emoji. The vendor fixture moves to rhoella-cldr **v0.2.35**; the magnus bridge dispatches through the Rust core 0.3.48; the 385-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,130 artifacts).

## [v0.3.50](https://github.com/rhoella/rhoella/releases/tag/v0.3.50) — 2026-12-18

The grammatical features (rhoella/rhoella#236): `Rhoella.grammatical_features(locale)` returns the nominal grammatical-feature record for a locale — the `grammatical_case` / `grammatical_gender` / `grammatical_definiteness` value lists and the `units` scope restricted lists (`de` → nominative genitive dative accusative + masculine feminine neuter; `ru` → 8 cases + the units six; `he` → definite indefinite construct) — through the locale ladder (`nil` unknown, `{}` the twelve featureless locales). `Rhoella.grammatical_derivations(locale)` returns the `derive_compound` / `derive_component` rules (the `de`/`fr` own records, else the root `und` record); `Rhoella.person_list_gender(locale)` the gender-list policy (`neutral` / `mixedNeutral` / `maleTaints`); `Rhoella.grammatical_data` the whole baked record (61 locales, 3 derivations, 55 policies). The vendor fixture moves to rhoella-cldr **v0.2.34**; the magnus bridge dispatches through the Rust core 0.3.47; the 154-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,051 artifacts).

## [v0.3.49](https://github.com/rhoella/rhoella/releases/tag/v0.3.49) — 2026-12-18

The language matching (rhoella/rhoella#233): `Rhoella.language_match_distance(desired, supported)` returns TR35's matching distance (MD) over the written language-matching table — the maximized locales compared per subtag (language, script, region): the cluster rules (`en-AU` → `en-GB` 3; `en-US` → `en-GB` 5), the script and language distances (`zh-Hant` vs `zh-Hans` 54; `nb` → `no` 1), the oneway direction (`ja-Hrkt` → `ja-Jpan` 5, the reverse 50), the `*` wildcard defaults (80/50/4), `und` unmaximized (134), and the $variables over their expanded region sets. `Rhoella.language_matching` returns the whole baked record (381 rules, 6 paradigm locales, 4 match variables). The vendor fixture moves to rhoella-cldr **v0.2.33**; the magnus bridge dispatches through the Rust core 0.3.46; the 2,601-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,050 artifacts).

## [v0.3.48](https://github.com/rhoella/rhoella/releases/tag/v0.3.48) — 2026-12-18

The character fallbacks (rhoella/rhoella#230): `Rhoella.character_fallback(code)` returns the ordered substitute strings for a `U+XXXX` code point — `U+00AD` → `-`, `U+2015` → `—` then `-`, `U+00A9` → `(C)`, `U+058F` → `AMD`, `U+FF9E` → `゛`, `U+3000` → two spaces, `U+20B5` → `¢`, `Ȼ`, `GHS`; `nil` for an unknown code point. `Rhoella.character_fallbacks` returns the whole 169-entry map (179 substitute strings). The vendor fixture moves to rhoella-cldr **v0.2.32**; the magnus bridge dispatches through the Rust core 0.3.45; the 173-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,049 artifacts).

## [v0.3.47](https://github.com/rhoella/rhoella/releases/tag/v0.3.47) — 2026-12-18

The subdivision containment (rhoella/rhoella#227): `Rhoella.subdivision_contains(code)` returns a container's contained subdivision codes — `GB` → `gbeng gbnir gbsct gbwls`; `US` → 57 subdivisions; the nested `aznx` → `azbab azcul azkan aznv azord azsad azsah azsar`; `nil` for an unknown code. `Rhoella.subdivision_container(code)` returns the unique container of a subdivision (`usak` → `US`; `azbab` → `aznx`; `aznx` → `AZ`; `nil` for a code no container carries) and `Rhoella.subdivision_containment` the whole 413-container map (5,046 subdivisions). The vendor fixture moves to rhoella-cldr **v0.2.31**; the magnus bridge dispatches through the Rust core 0.3.44; the 5,464-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,048 artifacts).

## [v0.3.46](https://github.com/rhoella/rhoella/releases/tag/v0.3.46) — 2026-12-18

The Windows time zone mapping (rhoella/rhoella#224): `Rhoella.windows_zone(windows_id, territory = "001")` returns the IANA time zone ids for the territory — the zone's territory entry when present (`Eastern Standard Time` / `CA` → `America/Toronto`, `America/Iqaluit`; `US` → `America/New_York`, `America/Detroit`, …), else the `001` default (`Eastern Standard Time` → `America/New_York`); `nil` for an unknown Windows zone name. `Rhoella.windows_zones` returns the whole 142-zone registry (505 territory entries), and `Rhoella.windows_zone_name(iana_id)` the reverse — the Windows zone name for an IANA id (`America/New_York` → `Eastern Standard Time`; `nil` unknown). The vendor fixture moves to rhoella-cldr **v0.2.30**; the magnus bridge dispatches through the Rust core 0.3.43; the 1,102-case oracle pins the four legs; `docs/dates.md` Part IX documents the family and `docs/locale-data-package.md` the widened inventory (1,047 artifacts).

## [v0.3.45](https://github.com/rhoella/rhoella/releases/tag/v0.3.45) — 2026-12-18

The territory containment (rhoella/rhoella#221): `Rhoella.territory_containment(code)` returns the container record — `contains`, the `grouping` / `deprecated` status child lists and `is_grouping` on the six grouping containers (`003`, `202`, `419`, `EU`, `EZ`, `UN`) — from the 35-container hierarchy (`001` World → `019 002 150 142 009`; `021` Northern America → `BM CA GL PM US`); `Rhoella.territory_contains(code)` returns its `contains` list; `Rhoella.territory_containers(code)` the inverse — the containers whose `contains` lists include the code, sorted (`US` → `021`, `UN`; `005` → `019`, `419`). The vendor fixture moves to rhoella-cldr **v0.2.29**; the magnus bridge dispatches through the Rust core 0.3.42; the 371-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,046 artifacts).

## [v0.3.44](https://github.com/rhoella/rhoella/releases/tag/v0.3.44) — 2026-12-17

The numbering systems (rhoella/rhoella#218): `Rhoella.numbering_system(code)` returns the registry record — `{"type" => "numeric", "digits" => "0123456789"}` (`latn`, `arab` → `٠١٢٣٤٥٦٧٨٩`, the astral-plane systems `adlm`/`ahom`/…) or `{"type" => "algorithmic", "rules" => "roman-upper"}` (`roman`, `hans` → `zh/SpelloutRules/spellout-cardinal`, …) — from the 97-system registry (`Rhoella.numbering_systems`: 78 numeric, 19 algorithmic); `Rhoella.default_numbering_system(locale)` returns the locale's default numbering-system id (`bn` → `beng`, `fa` → `arabext`, `mr` → `deva`, `my` → `mymr`; others `latn`) and `Rhoella.other_numbering_systems(locale)` the `native`/`traditional`/`finance` map (`zh` → native `hanidec`, traditional `hans`, finance `hansfin`) — through the subtag ladder, `nil` for unknown. The vendor fixture moves to rhoella-cldr **v0.2.28**; the magnus bridge dispatches through the Rust core 0.3.41; the 312-case oracle pins the four legs; `docs/number-format.md` documents the family and `docs/locale-data-package.md` the widened inventory (1,045 artifacts).

## [v0.3.43](https://github.com/rhoella/rhoella/releases/tag/v0.3.43) — 2026-12-17

The locale aliases (rhoella/rhoella#215): `Rhoella.canonical_locale(locale = "en-US")` returns the canonicalized locale id per TR35 Annex C — the canonical syntax (case, variant order, the initial script subtag), the BCP47 legacy-rule replacement (`i-mingo` → `see-x-i-mingo`, `zh-cmn-Hans` → `zh-Hans`, `no-bok` → `nb`), the ordered Alias Rules loop (`iw` → `he`, `sh` → `sr-Latn`, `en-UK` → `en-GB`, `zh-guoyu` → `zh`, `heploc` → `alalc97`) and the Territory Exception (a multi-replacement territory resolves via the language's likely territory — `ru-SU` → `ru-RU`, `en-SU` → `en-RU`). The vendor fixture moves to rhoella-cldr **v0.2.27**; the magnus bridge dispatches through the Rust core 0.3.40; the 891-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,044 artifacts).

## [v0.3.42](https://github.com/rhoella/rhoella/releases/tag/v0.3.42) — 2026-12-17

The measurement vocabulary (rhoella/rhoella#212): `Rhoella.measurement_data(locale = "en-US")` reads the territory's resolved measurementData record — `region`, `measurement_system` (`metric`/`US`/`UK`), `temperature_system` (the temperature-category override where CLDR gives one — `my` is `UK` overall, `metric` for temperature) and `paper_size` (`A4`/`US-Letter`) — through the locale ladder; `nil` for a locale the package lacks. The vendor fixture moves to rhoella-cldr **v0.2.26**; the magnus bridge dispatches through the Rust core 0.3.39; the 105-case oracle pins the four legs; `docs/units-and-currencies.md` adds Part V and `docs/locale-data-package.md` the widened inventory (1,043 artifacts).

## [v0.3.41](https://github.com/rhoella/rhoella/releases/tag/v0.3.41) — 2026-12-17

The likely subtags (rhoella/rhoella#209): `Rhoella.maximize_locale(locale = "en-US")` returns TR35's Add Likely Subtags — the most likely full lang-Script-Region form (`zh-TW` → `zh-Hant-TW`, `und-Arab-AF` → `fa-Arab-AF`, `en-ZZ` → `en-Latn-US`; `nil` when no lookup entry matches) — and `Rhoella.minimize_locale(locale = "en-US", favor: "region")` the reverse (Remove Likely Subtags), with `favor: "script"` flipping the trial order; an unknown favor is loud. The vendor fixture moves to rhoella-cldr **v0.2.25**; the magnus bridge dispatches through the Rust core 0.3.38; the 1,156-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,042 artifacts).

## [v0.3.40](https://github.com/rhoella/rhoella/releases/tag/v0.3.40) — 2026-12-17

The parent locales (rhoella/rhoella#206): `Rhoella.parent_locale(locale = "en-US")` returns the CLDR parent of a locale per the TR35 inheritance — the explicit parentLocale override when one is registered (`en-AU` → `en-001`, `zh-Hant-MO` → `zh-Hant-HK`, `hi-Latn` → `en-IN`), else the nonlikelyScript rule (`ru-Latn` → `und`), else the default truncation (`en-Latn-US` → `en-Latn`, `en` → `und`); always a string. `Rhoella.collation_parent(locale)` reads the collation-component overrides (`yue` → `zh-Hant`) or `nil`. The vendor fixture moves to rhoella-cldr **v0.2.24**; the magnus bridge dispatches through the Rust core 0.3.37; the 359-case oracle pins the four legs; `docs/locale-data-package.md` documents the family and the widened inventory (1,041 artifacts).

## [v0.3.39](https://github.com/rhoella/rhoella/releases/tag/v0.3.39) — 2026-12-17

The unit preferences (rhoella/rhoella#202): `Rhoella.unit_preferences(locale = "en-US")` reads the territory-resolved record — category → usage → ranked unit list (`{"unit" => ..., "geq" => ...}`) — for 15 categories and 41 category-usage pairs, and `Rhoella.unit_preference(category, locale = "en-US", usage: "default")` returns one ranked list. A usage name the record lacks truncates at the last dash toward `default` (TR35: `land-agriculture-grain` → `land`); an unknown category is loud; an unknown locale is `nil`. The vendor fixture moves to rhoella-cldr **v0.2.23**; the magnus bridge dispatches through the Rust core 0.3.36; the 3,972-case oracle pins the four legs; `docs/units-and-currencies.md` adds Part IV and `docs/locale-data-package.md` the widened inventory (1,040 artifacts).

## [v0.3.38](https://github.com/rhoella/rhoella/releases/tag/v0.3.38) — 2026-12-17

The day-period rules (rhoella/rhoella#199): `Rhoella.day_period_rules(locale = "en-US")` reads the `{format, selection}` rule table record, and `Rhoella.day_period(time, locale = "en-US", type: :format)` maps a `"HH:MM"` 24-hour time to its day period — the fixed `at` points first (noon, midnight), then the covering `from`/`before` interval (midnight-spanning allowed); a locale without a rule table (or an unknown locale) takes the TR35 fallback: `am` before 12:00, `pm` from 12:00. `type` selects the format (default) or selection table; an unknown type or a malformed time is loud. The vendor fixture moves to rhoella-cldr **v0.2.22**; the magnus bridge dispatches through the Rust core 0.3.35; the 1,523-case oracle pins the four legs; `docs/dates.md` adds Part VIII and `docs/locale-data-package.md` the widened inventory (1,039 artifacts).

## [v0.3.37](https://github.com/rhoella/rhoella/releases/tag/v0.3.37) — 2026-12-17

The supplemental calendar vocabulary (rhoella/rhoella#196): `Rhoella.calendar_preference(locale = "en-US")` reads the territory's ordered list of commonly used CLDR calendars, and `Rhoella.time_data(locale = "en-US")` reads the hour-cycle preference record — `preferred` (the `j` symbol's hour cycle) and `allowed` (the tokens in preference order). `nil` for a locale the package lacks. The vendor fixture moves to rhoella-cldr **v0.2.21**; the magnus bridge dispatches through the Rust core 0.3.34; the 210-case oracle pins the four legs; `docs/dates.md` adds Part VII and `docs/locale-data-package.md` the widened inventory (1,038 artifacts).

## [v0.3.36](https://github.com/rhoella/rhoella/releases/tag/v0.3.36) — 2026-12-16

The currency fraction metadata (rhoella/rhoella#193): `Rhoella.currency_fraction(code)` reads the resolved fraction record for a currency — `digits`, `rounding`, `cash_digits`, `cash_rounding` (TR35's defaults applied: the cash fields fall to the regular values). A code the table does not list falls to the default record (digits 2, rounding 0); never `nil`. The vendor fixture moves to rhoella-cldr **v0.2.20**; the magnus bridge dispatches through the Rust core 0.3.33; the 82-case oracle pins the four legs; `docs/units-and-currencies.md` adds Part III and `docs/locale-data-package.md` the widened inventory (1,036 artifacts).

## [v0.3.35](https://github.com/rhoella/rhoella/releases/tag/v0.3.35) — 2026-12-16

The week data vocabulary (rhoella/rhoella#190): `Rhoella.week_data(locale = "en-US")` reads the resolved weekData record for a locale — `region` (the explicit region subtag, else the likelySubtags region, else `001`), `first_day`, `min_days`, `weekend_start`, `weekend_end` (the territory tables over the `001` defaults) and `week_of_preference` (the language-keyed designation order). `nil` for a locale the package lacks. The vendor fixture moves to rhoella-cldr **v0.2.19**; the magnus bridge dispatches through the Rust core 0.3.32; the 105-case oracle pins the four legs; `docs/dates.md` adds Part VI and `docs/locale-data-package.md` the widened inventory (1,035 artifacts).

## [v0.3.34](https://github.com/rhoella/rhoella/releases/tag/v0.3.34) — 2026-12-16

The plural ranges vocabulary (rhoella/rhoella#187): `Rhoella.plural_range(start, stop, locale = "en-US")` reads the TR35 plural-ranges table — a `<start, end>` plural-category pair maps to the category of the range (`1–2 days`: one+other → other in en; ru one+few → few; ar zero+one → zero). Each of start/stop is a number (the category derives through the plural rules) or a category name; a pair the table omits — or a locale the table lacks — falls to the TR35 default: the end category. Never `nil`; an unknown category name is loud (`unknown plural category "bogus"`). The vendor fixture moves to rhoella-cldr **v0.2.18**; the magnus bridge dispatches through the Rust core 0.3.31; the 4,932-case oracle pins the four legs; `docs/number-format.md` documents the family and `docs/locale-data-package.md` the widened inventory (1,034 artifacts).

## [v0.3.33](https://github.com/rhoella/rhoella/releases/tag/v0.3.33) — 2026-12-16

The time zone names vocabulary (rhoella/rhoella#184): `Rhoella.time_zone_name(zone, locale = "en-US", width: "long", kind: "generic")` — the zone's own table name when the locale carries one (CLDR 49: Etc/UTC), else the name of the zone's current metazone; `time_zone_exemplar_city(zone, locale)`, `metazone_name(metazone, locale, width:, kind:)`, `time_zone_formats(locale)`, and `time_zone_metazone(zone)` (the derived current zone → metazone map, 415 zones). Widths long/short, kinds generic/standard/daylight; an unknown width or kind is loud (`unknown time zone width "wide" (long, short)`), an unknown zone/locale/metazone is `nil`. The vendor fixture moves to rhoella-cldr **v0.2.17**; the magnus bridge dispatches through the Rust core 0.3.30; the 8,197-case oracle pins the four legs; `docs/dates.md` adds Part V.

## [v0.3.32](https://github.com/rhoella/rhoella/releases/tag/v0.3.32) — 2026-12-16

The non-gregorian calendars (rhoella/rhoella#169): `Rhoella.calendar_symbols(locale, calendar: :gregorian)` reads the seventeen baked CLDR calendars — gregorian plus the sixteen non-gregorian calendars (`buddhist`, `chinese`, `coptic`, `dangi`, `ethiopic`, `ethiopic-amete-alem`, `hebrew`, `indian`, `islamic`, `islamic-civil`, `islamic-rgsa`, `islamic-tbla`, `islamic-umalqura`, `japanese`, `persian`, `roc`) — each a months/days/dayPeriods/quarters/eras table; the default keeps the legacy gregorian call byte-identical. An unknown calendar name is loud (`unknown calendar "mayan" (gregorian, …)`); a locale the package lacks stays `nil`. The vendor fixture moves to rhoella-cldr **v0.2.16**; the magnus bridge dispatches through the Rust core 0.3.29; the 1,836-case calendar oracle pins the four legs; `docs/dates.md` documents the family and `docs/locale-data-package.md` the widened inventory.

## [v0.3.31](https://github.com/rhoella/rhoella/releases/tag/v0.3.31) — 2026-12-15

The RBNF fraction subset (rhoella/rhoella#170): `Rhoella.spellout` / `Rhoella.ordinal` accept decimal numbers — canonical decimal text ("3.5") or a finite float — riding the `x.x` improper and `0.x` proper fraction rules (the integral part, the fraction digits, decimal patterns and referenced fraction rule sets render; a ruleset with no fraction rule is loud: `no fraction rule for … in … (x.x, 0.x or x.0)`). The magnus bridge dispatches through the Rust core 0.3.28; the 5,360-case rbnf-fractions oracle pins the four legs; `docs/number-format.md` documents the subset.

## [v0.3.30](https://github.com/rhoella/rhoella/releases/tag/v0.3.30) — 2026-12-15

The composed-unit vocabulary (rhoella/rhoella#168): `unit_sequence(items, locale:, form:)` composes already-localized unit quantities over the locale's unit listPattern at the width the form names (long → `unit`, short → `unit-short`, narrow → `unit-narrow`; the list law's `", "` join on a locale miss); `duration_pattern(type, locale)` reads the durationUnit patterns (hm/hms/ms → "h:mm"/"h:mm:ss"/"m:ss"); `coordinate_unit_name(locale, form:)` and `coordinate_unit_pattern(direction, locale, form:)` read the coordinateUnit display names and the east/north/south/west templates. Quiet nil lookups; loud for an unknown form, duration type, or direction. The vendor fixture moves to rhoella-cldr **v0.2.15**; the magnus bridge dispatches through the Rust core 0.3.27; the 882-case oracle pins the four legs; `docs/units-and-currencies.md` gains the vocabulary.

## [v0.3.25](https://github.com/rhoella/rhoella/releases/tag/v0.3.25) — 2026-12-14

Punctuation `resolve` / `metadata` (rhoella#162): silent-nil structural identity resolution (`Rhoella::Punctuation.resolve(locale, script:, region:)` — never raises or warns on a miss), the scriptful `structured_match` fix (a single country-agnostic candidate resolves whether or not a script or non-splitting region was stated — `en-Latn`, `en-Latn-US`, `ja-Jpan`, `ja-Jpan-JP`; ambiguous `zh-Hant`/`zh-Hant-MO`/`zho` and script-crossing `zh-Hant-CN` still refuse), and the `reading_comma` role across all 11 profiles. The rhoella-testsuite snapshot moves to v0.1.17; rhoella-rs 0.3.23, rhoella-ts 0.3.22 and rhoella-py 0.3.21 mirror the wave, and metanorma/metanorma#1712 lands against this release.

## [v0.3.29](https://github.com/rhoella/rhoella/releases/tag/v0.3.29) — 2026-12-15

The display-name setting vocabulary (rhoella/rhoella#171): `Rhoella.display_name` gains the `:key` and `:type` kinds — the BCP 47 extension-key names (“calendar” → “Calendar”) and the compound `key@value` setting values (“calendar@buddhist” → “Buddhist Calendar”) — and `Rhoella.code_pattern(kind, locale)` reads the locale’s “Language: {0}” / “Script: {0}” / “Region: {0}” templates (the `{0}` stays the host’s to fill). Quiet nil lookups for unknown codes and malformed compounds; loud for an unknown kind. The vendor fixture moves to rhoella-cldr **v0.2.14**; the magnus bridge dispatches through the Rust core 0.3.26; the 306-case oracle pins the four legs; `docs/locale-surfaces.md` documents the widened kinds.

## [v0.3.28](https://github.com/rhoella/rhoella/releases/tag/v0.3.28) — 2026-12-15

The list-pattern width variants (rhoella/rhoella#167): `Rhoella::Cldr.list(items, locale:, conj:, style:)` accepts `style: "short"` / `"narrow"` beside `"standard"` — CLDR's `standard-short` (`"A, B, & C"`), `or-narrow`, `unit-short` tables and friends, with a locale lacking the variant falling to the conjunction's base type, then to the bare `", "` join. The loud contract widens in place (`unknown list style "compact" (standard, short, narrow)`). The vendor fixture moves to rhoella-cldr **v0.2.13**; the magnus bridge dispatches through the Rust core 0.3.25; the 855-case oracle pins all four legs.

## [v0.3.27](https://github.com/rhoella/rhoella/releases/tag/v0.3.27) — 2026-12-15

The **date interval formats** (rhoella/rhoella#166): `Rhoella.date_interval_patterns(locale, skeleton)` (the skeleton greatest-difference map), `Rhoella.date_interval_pattern(locale, skeleton, greatest_difference)` (the composed pattern — a difference the skeleton lacks resolves to the locale's `intervalFormatFallback`, ICU's composition law), and `Rhoella.interval_format_fallback(locale)`. The `{0}`/`{1}` placeholders stay the host's to fill; quiet `nil` through the subtag ladder and for unknown skeletons. The vendor fixture moves to rhoella-cldr **v0.2.12** (935 artifacts, the new `date-intervals/` family), the magnus bridge dispatches through the Rust core 0.3.24, the 1,692-case oracle pins all four legs, and `docs/dates.md` carries the family's schema.

## [v0.3.26](https://github.com/rhoella/rhoella/releases/tag/v0.3.26) — 2026-12-14

The Ruby reference gains `Rhoella.delimiters(locale)` / `Rhoella::Cldr.delimiters(locale)` — the four CLDR quotation marks (`quotation_start`/`end`, `alternate_quotation_start`/`end`) the sibling legs have exposed since the rhoella-cldr 0.2.7 bake (rhoella#93). The arbiter now carries the surface its ports carry: `nil` through the subtag ladder for a locale the package lacks, deep-frozen record otherwise; the magnus binding dispatches through the Rust core (`rhoella::cldr_data::delimiters`) with the reference reader as the fallback lane. The docs' cross-leg table reflects the surface everywhere, and `docs/punctuation-profile.md` records the ports' `resolve`/`metadata` mirrors.

## [v0.3.24](https://github.com/rhoella/rhoella/releases/tag/v0.3.24) — 2026-12-14

- **Punctuation role vocabulary alignment (`rhoella#158`):** every profile's every variant (11 profiles, 13 variants) now binds the complete role vocabulary explicitly — `pause.roles` (core + optional set), `range.roles` (`numeric_range`, `related_item_span`, `compound_name`, `word_internal_join` — fixing the seven Latin/Arabic/Cyrillic profiles' dangling `en_dash_no_spaces`/`hyphen` targets to `one_char`/`short` with `no_spaces: true`, and adding `forms`/`roles` to `jpn-Jpan` and `zho-Hant-TW`), `dash.roles` (`flow_break`), `ellipsis.roles` (`omission`), and `boundary_spacing.roles` (`cjk_latin_separator`, with explicit `between: [cjk, latin]` rules — `gap: aki` in Japanese, `gap: none` in Chinese). Where a tradition genuinely lacks a construct (`jpn-Jpan/jis` dash, the optional pause roles, the CJK–Latin separator), the role binds explicitly to `null` rather than being omitted. `docs/punctuation-profile.md` carries the complete pack-delegation table for the `metanorma/metanorma#1704` second mapping slice.
- **Normative specification suite in `docs/`:** seven technical specifications (`fluent-engine.md`, `locale-data-package.md`, `number-format.md`, `collation.md`, `units-and-currencies.md`, `dates.md`, `locale-surfaces.md`) plus `docs/README.md`, packaged in the gem via `rhoella.gemspec` (`docs/**/*.md`).

## [v0.3.23](https://github.com/rhoella/rhoella/releases/tag/v0.3.23) — 2026-12-14

The gem ships `docs/punctuation-profile.md` — the pause role vocabulary's consumer contract (rhoella#134) now reaches the installed gem, not only the repository. The profiles themselves carried the completed roles from 0.3.21; a renderer binding its own keys onto roles can now read the definitions where it reads the profiles.

## [v0.3.22](https://github.com/rhoella/rhoella/releases/tag/v0.3.22) — 2026-12-13

The calendar and number families **complete** — the reference-side landing the 0.3.21 notes described prematurely (that release shipped the pause roles; this one ships the completion). The fixture pin advances to **rhoella-cldr v0.2.11** and the native core to **rhoella 0.3.21**: `calendar_symbols` gains **quarters** (format wide/abbreviated) and **eras** (wide/abbreviated/narrow) — the raw table, so the keys flow through unchanged; the derived `number_format` record gains **`patterns.percent`** and **`patterns.currency`** (the standard patterns; fr's narrow-space percent and suffix currency baked verbatim; the `¤` placeholder stays the host's to fill) — completing the plurimath migration's reader surface (rhoella-cldr#1). `tools/number_format_oracle.rb` generates the 25-record oracle the ports assert against; `tools/cldr_oracle_calendar_refresh.rb` regenerates the shared cldr-oracle's calendar section to the widened tables.

## [v0.3.21](https://github.com/rhoella/rhoella/releases/tag/v0.3.21) — 2026-12-13

**The pause role vocabulary completes (rhoella#134).** Every profile's every variant now binds the full core set — `clause_boundary`, `parallel_clauses`, `word_boundary`, `enumerated_items`, `itemized_items` — and the roles are documented as the consumer contract in `docs/punctuation-profile.md`: roles are what a renderer binds to, marks are language data, and the mark keys (`clause_separator` among them) are internal binding names, never a consumer surface. The vocabulary splits the enumeration roles the census conflated: **`enumerated_items`** is a *running* (inline, word-level) enumeration — the Chinese 顿号, the English comma, the Japanese 中点 — while **`itemized_items`** is an *itemized* (sub-divided) enumeration whose items may carry internal pauses — the Chinese 分号 (GB/T 15834 4.6.3.3 分项列举), the English semicolon, the Japanese reading comma (the tradition has no semicolon). Japanese gains both clause-level roles it lacked (both point at the reading comma; `；` is prohibited by JIS H.4.2.1), and the zh trio's `enumerated_items` moves from the 分号 to the 顿号 where the running enumeration actually lives. `ordinal_after`, `list_item_open` and `foreign_name_separator` are documented as the optional set — standard vocabulary a tradition may carry, never required. The census goes green: 13 variants, all core-complete.

The profiles re-seal and the canonical-JSON vectors move with them (rhoella-testsuite **v0.1.15**); the spec gains the census gate — every variant must carry the full core set — and the split's binding assertions.

## [v0.3.20](https://github.com/rhoella/rhoella/releases/tag/v0.3.20) — 2026-12-13

The relative-date vocabulary: `Rhoella.date_field_name`, `relative_date` and `relative_time_pattern` read the sealed package's new `date-fields/<locale>.json` family (the fixture pin advances to **rhoella-cldr v0.2.10**) — field display names ("day" / "jour"), the exact relatives ("today" / "yesterday" / "tomorrow"; fr reaches ±2 with "avant-hier" and "après-demain"), and the future/past relative-time patterns ("in {0} days" / "{0} days ago", per plural category). Rhoella owns the PATTERNS: a relative-time pattern's `{0}` stays the host's to fill (the number-boundary law's sibling, rhoella#36). A locale the package lacks is nil through the subtag ladder; an unknown field, category or direction is a loud CldrError; an offset the locale lacks an exact form for is a lookup miss; and a field that structurally carries no relative-time patterns (weekday is name-only in CLDR) is loud with one message, never silently empty.

The native core moves to **rhoella 0.3.19**, which carries the same surface; the magnus binding gains the three functions (the relative-date binding takes an i32 — the wrapper mirrors the reference's canonical-offset law so "01" and "abc" stay lookup misses) and the native parity spec compares the core against the reference engine across 9 locales × 5 fields × offsets × directions × counts. `tools/date_fields_oracle.rb` generates the 2,958-case oracle the ports assert against.

## [v0.3.19](https://github.com/rhoella/rhoella/releases/tag/v0.3.19) — 2026-12-13

The date/time format patterns: `Rhoella.date_pattern(locale, kind:, format:)` and `date_skeleton(locale, skeleton)` read the sealed package's new `date-formats/<locale>.json` family (the fixture pin advances to **rhoella-cldr v0.2.9**) — the twelve standard patterns (date / time / datetime × full / long / medium / short) and the `availableFormats` skeleton map ("yMd" → "M/d/y", ICU's skeleton API surface). Rhoella owns the PATTERNS: a datetime pattern composes date and time through `{1}`/`{0}`, which stay the host's to fill (the number-boundary law's sibling, rhoella#36). A locale the package lacks is nil through the subtag ladder; an unknown kind or width is a loud CldrError; a skeleton the locale lacks is a lookup miss, not an error.

The native core moves to **rhoella 0.3.18**, which carries the same surface; the magnus binding gains the two functions and the native parity spec compares the core against the reference engine across 9 locales × 12 patterns × 7 skeletons. `tools/date_formats_oracle.rb` generates the 625-case oracle the ports assert against.

## [v0.3.18](https://github.com/rhoella/rhoella/releases/tag/v0.3.18) — 2026-12-13

The currency vocabulary: `Rhoella.currency_name`, `currency_symbol` and `currency_pattern` read the sealed package's new `currencies/<locale>.json` family (the fixture pin advances to **rhoella-cldr v0.2.8** — 306 ISO-4217 codes per locale) — display names ("dollar des États-Unis"), the standard and narrow symbols ("$US" / "$"), and the per-plural-category amount patterns composed as `{0} <name>`. The units family's contract holds: the `{0}` stays the host's to fill (rhoella#36), a locale the package lacks is nil through the subtag ladder, and an unknown form or category and a currency the package does not carry are loud CldrErrors. CLDR's own symbol fallback laws apply: a missing narrow symbol takes the standard one, and a currency CLDR ships no symbol for (TRY and RUB lost theirs) resolves to its ISO-4217 code, as ICU does.

The native core moves to **rhoella 0.3.17**, which carries the same surface; the magnus binding gains the three functions and the native parity spec compares the core against the reference engine across 9 locales × 9 codes × names/symbols/patterns. `tools/currency_oracle.rb` generates the 3,900-case oracle the ports assert against.

## [v0.3.17](https://github.com/rhoella/rhoella/releases/tag/v0.3.17) — 2026-12-12

The RBNF ruleset surface: `Rhoella.rbnf_rulesets(locale)` discovers what a locale's baked rules carry — the public rulesets (the single-`%` entries of the baked groups with the prefix stripped, the names `spellout`/`ordinal` accept; de carries 50 across gender × case, ru ~80) and the roles map (the bake's citation cardinal/ordinal as bare names, nil where CLDR has none — 12 locales carry no spellout-ordinal). Private `%%` rulesets stay out of the table: mid-word glue that renders nonsense on direct entry (`spellout(42, ruleset: "and")` → `"' and forty-two"`), though the resolution still reaches them by bare name. A locale the package lacks raises the family's loud CldrError. The fractional-number message is now the same through the pure evaluator and the native pre-check (`not an integer: 1.5` — the pure evaluator said `1.5 is not an integer`, a within-gem engine drift no vector had pinned).

The native core moves to **rhoella 0.3.16**, which carries the same surface; the magnus binding gains `rbnf_rulesets` and the native parity spec compares the core against the reference engine on the discovery tables and renders of all 90 baked rbnf locales. The new oracle generator `tools/rbnf_oracle.rb` produces the 14,920-case oracle the ports assert against — discovery rows and a render per public ruleset × integer sample; it records **no unsupported row**: the evaluator's documented subset covers every public ruleset the package carries.

## [v0.3.16](https://github.com/rhoella/rhoella/releases/tag/v0.3.16) — 2026-12-12

The units domain lands. The sealed package has carried the CLDR units since v0.2.7; the engine fixture was pinned to 0.2.4 "until the units-domain model lands" — it advances to **v0.2.7** (`CLDR_PACKAGE_REF`), and the reference reads the vocabulary: `Rhoella.unit_name`, `Rhoella.unit_pattern` and `Rhoella.unit_compound_pattern` — display names, per-count patterns (the count derives the plural category through the package's rules) and the compound patterns (per/times/power2/power3, counted powers). The number itself renders in plurimath (rhoella#36): rhoella owns the vocabulary and substitutes nothing, a pattern's `{0}` is the host's to fill. The contract: nil through the subtag ladder for a locale the package lacks; loud CldrErrors for an unknown form/compound/category and a unit the package does not carry (no English fallback). The native lane carries it (the magnus extension binds the three surfaces; the parity spec compares the core against the reference engine across locales × forms × units × counts), and `tools/units_oracle.rb` generates the 7,882-case oracle the ports assert against.

## [v0.3.15](https://github.com/rhoella/rhoella/releases/tag/v0.3.15) — 2026-12-12

The native core moves to **rhoella 0.3.14**: a surrogate pair straddling adjacent placeables now pairs — `{"\uD83D"}{"\uDE02"}` renders the astral emoji where the core produced two U+FFFD characters (rhoella-rs#38). The `native_format_data?` guard that kept these patterns off the native path stays until the guard's `tracked on rhoella-rs` note is retired with the shipped core.

The message vectors grow the straddle cases (the emoji and flag pairs beside the lone-surrogate and text-between U+FFFD shapes) at the rhoella-testsuite **v0.1.13** snapshot — the native parity spec checks the core against the reference engine on all 48 of them.

## [v0.3.14](https://github.com/rhoella/rhoella/releases/tag/v0.3.14) — 2026-12-12

The native core moves from **rhoella 0.3.2 to 0.3.13**. The shipped extension had stayed locked at 0.3.2 while the reference advanced ten patch releases: on the default engine `Rhoella.format("{ NUMBER(IDENTITY(1)) }")` **raised ParseError** where the reference renders `NUMBER()` (the argument grammar landed in the core at 0.3.9), and every positional parse error read `near …` where the reference says `at …` (fixed in the core at 0.3.13).

The native parity spec now compares the core against the reference **engine** on every surface — its CLDR and collation examples had been calling reference entry points that route to the native core themselves under the rust engine, comparing the core with itself — and a new vector-driven example pins the parse-error messages: `parse-errors.json` (40 cases, the arbiter's exact text) joins the rhoella-testsuite snapshot at **v0.1.12**. The reference's collation seam (`Collation.data_path=`) is wired in the spec helper so the reference side has data.

## [v0.3.13](https://github.com/rhoella/rhoella/releases/tag/v0.3.13) — 2026-12-11

The punctuation family carries the four corrections the 2026-12-11 source audit forced. The deu-Latn separator authority no longer cites a fabricated DIN 5008 section number — the enumeration-comma rule stands verified without one. The deu-Latn number-grouping note records the retrieved DIN practice beside the CLDR point the renderer follows: quantities with decimals group with spaces (`24 298,412 56`), money amounts with the point (`51.397,30 €`). The est-Latn profile drops its false baseline — the engines carry NO Estonian i18n overlay, so the profile is prescribed from the ÕS/EKI authorities alone (`provenance: prescribed`). The rus-Cyrl quote note records the Rules § 193 nuance: ёлочки are the printed-text marks; лапки are, as a rule, the handwritten convention, serving the nested level in print. The three profile JSONs, the family manifest and the affected lookup digests regenerate; no API change. The evidence archive lives in the private `rhoella/punctuation-sources` repository, which now carries the retrieved sources with their sha256 seals and the rewritten census notes.

## [v0.3.12](https://github.com/rhoella/rhoella/releases/tag/v0.3.12) — 2026-12-11

The punctuation fleet grows to **eleven authored profiles**. The ITU official languages the metanorma-itu flavour localizes into join (Arabic, French, Russian, Spanish; English and Chinese were already covered), plus Estonian per EVS practice — `deu-Latn` at their side: the German profile from DIN 5008:2020 and the CLDR de delimiters. Every profile carries the full 20-construct inventory with per-construct authority annotations and the number-boundary ruling (the decimal sign stays document style). The seal covers eleven profiles; the lookup vectors run **47 lanes**, each language's exact/structured/region/underscore forms resolving to one digest. The family manifest's legacy projection is restored and guarded. The ports re-vendor and re-embed in the same wave: rhoella-rs 0.3.10, rhoella-ts 0.3.10, rhoella-py 0.3.9 at the rhoella-testsuite v0.1.10 snapshot.

## [v0.3.11](https://github.com/rhoella/rhoella/releases/tag/v0.3.11) — 2026-12-11

The `context` suite closes — the last bundle-API gap in the behavior conformance. `Bundle#has_message?` answers public-message presence (terms, junk and the degenerate no-value shapes never count; a message whose broken attribute was dropped still does). The Overriding ruling lands: a duplicate message id or function registration records an error and the FIRST definition wins (fluent-rs's allowOverrides=false default). Parser junk, broken values, broken attributes and the degenerate shapes record `Parser` errors on `Bundle#errors` — a broken attribute now drops just that attribute, the entry keeping its recoverable parts (upstream's partial-message handling).

The reference runner counts **172 asserts passing, 7 skipped** (the ruled `bomb` divergence plus the upstream fixture flags) — the roadmap's single-digit target, with the CI skip budget tightened from 30 to 7. The contract carries the new API rows at the rhoella-testsuite v0.1.9 snapshot; rhoella-rs 0.3.9, rhoella-ts 0.3.9 and rhoella-py 0.3.8 count the same in the same wave.

## [v0.3.10](https://github.com/rhoella/rhoella/releases/tag/v0.3.10) — 2026-12-10

The reference loader drops what never served resolution: the exact-tag `aliases` cache (defined twice, the second definition silently shadowing the first) had no callers — resolution goes through the seal's legacy map and the structured component match, whose language aliases are read off the verified profiles directly. The duplicated `miss` folds to a single definition. No behavior change; the vectors are untouched.

## [v0.3.9](https://github.com/rhoella/rhoella/releases/tag/v0.3.9) — 2026-12-09

The punctuation profiles re-key to **written-language codes** (ISO 24229): `jpn-Jpan`, `zho-Hans`, `zho-Hant-TW`, `zho-Hant-HK` (rhoella#102) and the new **`eng-Latn`** (#101) join the seal. The loader resolves by **components** — the language exactly or through a language-level alias, the script EXACTLY, the country refining first; a script-crossing request refuses by construction (`zh-Hant-*` can never receive the Simplified GB/T marks), and a bare language, a bare script, or an unresolvable region ambiguity is the named miss. The seal carries the legacy map (`ja`, `zh-CN`, `zh`, `zh-Hans*`, `zh-SG` convert whole, with a loud warning; retiring a row is a re-seal, never a code change).

- **The document override tier** (#103): `Rhoella.punctuation(code, variant:, overrides:)` — the FOURTH provenance tier. A String override names a whole form from the construct's own `forms:` map (the 甲式/乙式 example selects), a Hash deep-merges structurally, and anything else is the loud miss: the profile admits choices, it does not accept prose.
- **eng-Latn**: the census baseline is the engines' current English bytes (isodoc `i18n-en.yaml`) and the ISO House Style; the quotes' basis is the sealed package (rhoella-cldr ≥ 0.2.7 `data/delimiters/en.json` — CLDR 49). **No decimal-mark choice** — Directives Part 2:2021's decimal-comma rule is document style data.
- The sibling runtimes (rs 0.3.6, ts 0.3.5, py 0.3.4) bundle the renamed family and port the resolution and the override tier in the same wave, against rhoella-testsuite v0.1.8.

No runtime dependencies were added; the vectors regenerate byte-identically across the new identity.

## [v0.3.8](https://github.com/rhoella/rhoella/releases/tag/v0.3.8) — 2026-12-08

The last behavior-suite skip class closes (rhoella#93's conformance wave): the bundle-level **transform** option — fluent-rs's transform, implemented on the reference and every sibling runtime in the same wave.

- `Bundle.new(transform:)` — a callable applied to the pattern's TEXT elements at format time, **never** to string literals, number literals, variables, function results or variant keys. The adjacent-text merge records the run's string-literal segments as spans (unit space, mapped through the surrogate-pair decode into decoded-char space — a pair straddling a text↔literal boundary belongs to the span it starts in), so the straddle discipline is unchanged while the transform touches only the text spans. Default nil: no behavior change.
- The behavior suite's runner maps the upstream named probe ("example": a→A) and drops the case-transform skip: **154 pass / 25 skipped** (bomb, context and the upstream fixture flags remain, by contract). The sibling runtimes report their matching counts: rhoella-rs 0.3.5, rhoella-ts 0.3.4, rhoella-py 0.3.3 — all released in this wave against rhoella-testsuite v0.1.7.
- The `RUNTIME-CONTRACT` documents the option and the span-tagged AST runs.

No runtime dependencies were added; the resolution vectors regenerate byte-identically.

## [v0.3.7](https://github.com/rhoella/rhoella/releases/tag/v0.3.7) — 2026-12-08

The construct-typed punctuation profiles ship with the engine (rhoella#90/#91/#93): l10n **config** a renderer reads — marks, terminator placement by scope, nesting by content, boundary-class spacing — authored from JIS Z 8301:2019 (附属書 H), 公用文作成の考え方 (建議) and GB/T 15834—2011, never derived from glyph tables.

- `Rhoella.punctuation(locale, variant:)` (and `Rhoella::Punctuation.{locales, variants, profile, verify!}`) — lazy, checksum-verified against the profiles' own seal, deep-frozen, resolved through the alias ladder (`ja-JP`→`ja`, `zh`→`zh-CN`); a miss is the named error, never a silent fallback to another locale's punctuation. The ja profile carries both traditions as variants (`jis`, `koumbun`).
- **zho-Hant-TW and zho-Hant-HK** join (#94): the Traditional Chinese profiles alongside the GB/T simplified line.
- The `aki` ruling (#93 question 2): the numeral↔label gap in `図 2`/`箇条 9` stays `aki` — the JIS numbering clauses prescribe the form only, and the explicit space rules cover unit symbols alone (evidence recorded in the profile).
- The testsuite contract now enumerates the surface and carries the lookup vectors (rhoella-testsuite v0.1.5/v0.1.6): every (locale, variant) resolves to the canonical-JSON digest the sibling runtimes reproduce — rhoella-rs 0.3.4, rhoella-ts 0.3.3 and rhoella-py 0.3.2 bundle the family and release in the same wave.

No runtime dependencies were added. The profiles ship with the gem; the loader also resolves `RHOELLA_PUNCTUATION_DATA` and `Rhoella::Punctuation.data_path =`.

## [v0.3.6](https://github.com/rhoella/rhoella/releases/tag/v0.3.6) — 2026-12-07

Punctuation profiles as data: construct-typed grammar, and the ja and zh-CN profiles (#91, closes #90).

## What changed

- A new punctuation artifact family, separate from the CLDR package, which carries no delimiters or quotes: `profiles/punctuation/ja.yml` with the JIS and 公用文 traditions as selectable variants, and `profiles/punctuation/zh-CN.yml` from GB/T 15834—2011.
- `docs/punctuation-profile.md` specifies punctuation as grammar over constructs rather than glyph tables: quote kinds, terminator placement, nesting by content, boundary-class spacing, two-phase realization and provenance tiers.
- A sealed manifest (`profiles/punctuation/manifest.json`, `tools/seal_punctuation.rb`) and a loader surface (`Rhoella.punctuation`) with byte-exact specs against both censuses.

rhoella stays configuration only: renderers realize the text; no number or rendering algorithms live here.

Published: source gem and ten platform gems (aarch64-linux, aarch64-linux-musl, aarch64-mingw-ucrt, arm-linux, arm-linux-musl, arm64-darwin, x64-mingw-ucrt, x86_64-darwin, x86_64-linux, x86_64-linux-musl).

## [v0.3.5](https://github.com/rhoella/rhoella/releases/tag/v0.3.5) — 2026-12-07

Metadata only. The gemspec declares its source, changelog, documentation and bug-tracker URIs and sets `rubygems_mfa_required` — key-based pushes and yanks on rubygems.org now demand a one-time code, while the OIDC trusted-publishing releases (the only publish path this fleet uses) are unaffected.

No code change. This is also the first release published entirely through workflows whose actions are pinned to commit SHAs, with dependabot watching the workflow actions, the bundler deps and the extension's crates.

**Full Changelog**: https://github.com/rhoella/rhoella/compare/v0.3.4...v0.3.5

## [v0.3.4](https://github.com/rhoella/rhoella/releases/tag/v0.3.4) — 2026-12-07

### Changed

- **The windows host-copy fallback is removed** (rhoella#76). 0.3.3 added it for tebako payloads, whose windows runtime served the image's VFS to Ruby only (tamatebako/tebako#1192). The runtime now carries the native-data seam (tebako v2.8.91/v2.8.92, ruby runtime 0.17.19): a payload that declares `materialize_dirs` has the declared subtree served to native reads through the OS drive mapping, so the Rust core reads the sealed `rhoella-cldr` package itself. The temporary seam `Rhoella::Native.materialize_package` goes with the code it served, and a windows payload whose runtime predates the seam now raises `CldrError` instead of copying the package to the host.

### Release process

- The platform gems publish before the source gem (rhoella#77): a version is never resolvable on rubygems.org before its precompiled builds exist, and a failed platform publish holds the source gem back.
- One dispatch runs a whole release — PR, merge, tag, platform gems, then the source gem; `next_version` takes `x.y.z`, `patch` or `skip`.
- Both release legs publish from a `skip` dispatch (rhoella#72).
- The repository carries no lockfile (rhoella#75); installs resolve live.

### Compatibility

No public API change beyond the removal of the temporary `materialize_package`. `Rhoella::Native.engine`, every bound method, the error mapping, `Rhoella::Cldr.data_path=`, `RHOELLA_CLDR_DATA` and `RHOELLA_COLLATION_DATA` behave as before.

**Full Changelog**: https://github.com/rhoella/rhoella/compare/v0.3.3...v0.3.4

## [v0.3.3](https://github.com/rhoella/rhoella/releases/tag/v0.3.3) — 2026-12-05

### Fixed (temporary workaround, rhoella#70)

- On windows payloads built with tebako, the runtime serves the image's VFS to Ruby only (tamatebako/tebako#1192): the Rust core opens files with OS APIs the runtime does not interpose, so it could not read a data package that lives inside the payload, while Ruby read the same files. The binding now copies the package the Ruby reference resolved into a host temp dir (Ruby IO serves the image's bytes, so the copy is the same sealed artifacts), points the core at the copy, and retries the call once. Gated to windows and to that exact shape — a genuinely missing or broken package still raises the ordinary named errors, and no other platform changes behaviour.

This workaround is **to be reverted** when the runtime interposes native file APIs over the payload mount.

### Compatibility

No API change; `Rhoella::Cldr.data_path=`, `RHOELLA_CLDR_DATA` and `RHOELLA_COLLATION_DATA` behave as before. Added a public `Rhoella::Native.materialize_package(source_dir)` (the workaround seam; it disappears with the revert).

**Full Changelog**: https://github.com/rhoella/rhoella/compare/v0.3.2...v0.3.3

## [v0.3.2](https://github.com/rhoella/rhoella/releases/tag/v0.3.2) — 2026-12-05

### Fixed

- **The Rust core now receives the CLDR data package the Ruby reference resolves** — explicit path, installed `rhoella-cldr` gem, or `RHOELLA_CLDR_DATA` — before any data-backed call. With 0.3.1, an environment that got its data the ordinary way (the data gem installed, nothing else) raised `Rhoella::CldrError` from every data-backed call: calendar symbols, list, number symbols and number format, display names, spellout, ordinals, collation, plural rules, RBNF, `Native.verify`, `Native.locales`. The Ruby reference engine (`RHOELLA_ENGINE=ruby`) was unaffected, as were bundles locked on 0.3.0.
- **The installed-gem arm has a test on both engines** — a fresh ruby over a GEM_HOME where `rhoella-cldr` is installed, no explicit path and no ENV — and the installed-gem smoke now runs the default shape beside the ENV shape, plus a collation check.

### Compatibility

`Rhoella::Cldr.data_path=`, `RHOELLA_CLDR_DATA` and `RHOELLA_COLLATION_DATA` behave exactly as before: the core is pointed at a resolved package and otherwise left to its own ENV arm. `Rhoella::Cldr` and `Rhoella::Collation` expose their resolution non-raisingly (`resolved_package_dir`); collation memoizes it per resolution, as Cldr already did.

**Full Changelog**: https://github.com/rhoella/rhoella/compare/v0.3.1...v0.3.2

## [v0.3.1](https://github.com/rhoella/rhoella/releases/tag/v0.3.1) — 2026-12-05

The Ruby gem is now a runtime over the Rust core: a Magnus extension binds
the CLDR, collation and raw Fluent surfaces, with the Ruby reference as the
fallback and the vector generator pinned to it. This patch ships the native
gem packaging — precompiled platform gems for Linux (glibc/musl,
x86_64/aarch64/arm), macOS (arm64/x86_64) and Windows (x64/arm64 UCRT) —
plus the source gem that compiles on install.

- Ruby runtime over `rhoella-rs` through Magnus (`Rhoella::Native`), full
  CLDR and collation surfaces, raw Fluent `format`.
- `RHOELLA_ENGINE=ruby` forces the reference; the public API and error
  contract are unchanged.
- Native gems built and install-smoke-tested on Linux, macOS and Windows;
  the source gem compiles on install.
- Remaining on #31: the rest of the Fluent surface and retiring the pure
  readers.

## [v0.3.0](https://github.com/rhoella/rhoella/releases/tag/v0.3.0) — 2026-12-04

### Removed (rhoella/rhoella#36)

- **The number-profile renderer.** `Rhoella.render_number`, `Rhoella::Profiles` (`resolve`, `data_path=`, `data_dir`), the `number_profile.rb` interpreter, `docs/number-profiles/SPEC.md`, `vendor/profiles/**`, and the profile tools are gone. Numbers render in [plurimath](https://rubygems.org/gems/plurimath) — the publication conventions (ISO 80000-1, ISO 2533, ITU, SI Brochure) live there. rhoella keeps the CLDR number config: `Rhoella.number_format(locale)` / `Rhoella.number_symbols(locale)`.
- **The `bigdecimal` runtime dependency** (profile-only) — the gem now has no runtime dependencies.

### Kept

- The Fluent engine, the function registry, the sealed `rhoella-cldr` surfaces (plural categories, spellout/ordinal, list, calendar symbols, number config, collation tailorings, display names).
- `rhoella-dictionaries` remains deprecated (0.1.1) — do not build on it.

Migration: replace `render_number(value, profile: ...)` calls with plurimath's number rendering (`authority:` / `format:`), passing `Rhoella.number_format(locale)` as the CLDR config.

## [v0.2.4](https://github.com/rhoella/rhoella/releases/tag/v0.2.4) — 2026-12-04

### Added

- **Collation with CLDR 49 tailorings** (rhoella/rhoella#38): `Rhoella::Collation.for_locale(locale)` / `sort_key` / `compare` apply the sealed per-locale tailorings from `rhoella-cldr` 0.2.3 — Swedish å/ä/ö after z, Spanish ñ, fr-CA backwards accents, Danish case-first, German phonebook (`de-u-co-phonebk`), Russian Cyrillic reorder, zh pinyin and zh-Hant stroke. Validated against ICU across 97 locales (2,554,495 pairs, 0 disagreements); root sort keys stay byte-identical (the UCA-16 gate remains green).
- **Display names** (rhoella/rhoella#39): `Rhoella.display_name(code, locale:, kind:)` serves localized language, script, and territory names from `rhoella-cldr` 0.2.4 — `display_name("de", locale: "fr")` → `"allemand"`. Unknown codes/locales return nil; an unknown kind raises `CldrError`.

Data package: [rhoella-cldr 0.2.4](https://github.com/rhoella/rhoella-cldr/releases/tag/v0.2.4).

## [v0.2.3](https://github.com/rhoella/rhoella/releases/tag/v0.2.3) — 2026-12-04

### Fixed

- **CLDR cold-start latency** (rhoella/rhoella#41): the first locale call in a fresh process (`Rhoella.number_symbols`, `number_format`, `calendar_symbols`, `list`, `plural_category`, `Collation`) took ~6 s on large RubyGems trees. `Rhoella::Cldr.data_dir` and `Rhoella::Collation.root_path` built their candidate list eagerly, so `gem_data_path` ran `require "rhoella/cldr/data"` — a full RubyGems stub scan — even when an explicit `data_path` was set; artifacts were also read twice (`Digest::SHA256.file` + `File.read`). Candidates now resolve lazily, the installed `rhoella-cldr` gem is located without a stub scan (`Gem.loaded_specs` → `$LOAD_PATH` → direct `Gem.path` lookup), and each artifact is read once. The seal is unchanged: every artifact is still SHA-256-verified against the package manifest on load.

  First `Rhoella.number_symbols("en")` in a cold process: **~1,100 ms → ~20–40 ms** (regression spec asserts `< 100 ms` from a subprocess).

- Added a seal-tamper spec (`checksum mismatch for "number-symbols.json"`).

### Verification

- RSpec: 86 examples, 0 failures.
- Upstream conformance: 39 fixtures match the manifest; behavior 149 pass / 30 skipped.
- Seal: every artifact verifies (CLDR 49.0.0); vectors regenerate byte-identical.

Data package: [rhoella-cldr 0.2.3](https://github.com/rhoella/rhoella-cldr/releases/tag/v0.2.3) (optional companion for the locale surfaces).

## [v0.2.2](https://github.com/rhoella/rhoella/releases/tag/v0.2.2) — 2026-12-03

Owner ruling (2026-12-03): number formatting is **plurimath's algorithm** — the STEM domain (radix conversion, hex capitalization, padding, digit budgets, notation coefficients) and the publication conventions (ISO 80000-1, ITU, SI Brochure) as plurimath data. rhoella owns the **l10n number config** and nothing else about numbers.

### Added

- `Rhoella.number_format(locale)` — the CLDR number config for a locale: the sealed symbol record with the decimal pattern under `patterns`, the **grouping sizes read off it** (`grouping.primary` / `grouping.secondary`: `hi` and `en-IN` carry the 3 / 2 Indian pattern `#,##,##0.###`; `secondary` is `null` everywhere else) and `minimum_grouping_digits` as an Integer (2 for `es`, `it`, `pl`, … — four-digit numbers stay ungrouped). `nil` for locales the package lacks, like every locale function. (#35)
- `Rhoella.number_symbols(locale)` is unchanged (same record, same string types).

### Deprecated

- The number-profile renderer: `Rhoella.render_number`, `Rhoella::Profiles.resolve` / `data_path=` / `render`. Every entry point warns; removal follows in a later release together with the `rhoella-dictionaries` dependency. (#36, closes #30)
- The README section and `docs/number-profiles/SPEC.md` carry the deprecation notice; the gem description describes the engine as it is now.

Equal JSON for `number_format` across the Ruby reference, the Rust core, the TypeScript and the Python legs.

## [v0.2.1](https://github.com/rhoella/rhoella/releases/tag/v0.2.1) — 2026-12-03

Patch release carrying the inline format delta seam (plurimath#652) — the runtime-caller surface that lets plurimath hand option hashes to the engine instead of writing temp profiles:

- `Rhoella.render_number(value, profile:, format:, lang:, delta: { ... })` — the delta merges LAST over the resolved chain under the same SPEC §2 algebra as every other operand (deep per-node; nil = present-but-null removal), so an inline delta can never do more than a named format could. A non-mapping delta raises `ProfileError`.
- The magnus seam routes delta renders through the Rust core's `render_number_delta` (rhoella-rs 0.2.1); the pure-Ruby reference byte-matches it.

Gate: the delta goldens render identically on every leg — grouping off `60007.12345 → 60007,12345`, decimal + threes → `60 007,12345`, fractional precision 2 → `9.81`, and the no-delta render unchanged. 76 examples green.

## [v0.2.0](https://github.com/rhoella/rhoella/releases/tag/v0.2.0) — 2026-12-02

The localization engine for normative publishing — this release joins the collation surface (rhoella#27):

- `Rhoella::Collation.compare` / `.sort_key`: the UTS#10 comparator over the sealed root table (rhoella-cldr 0.2.2+), gate-verified against the normative UCA-16 CollationTest — 206,311 pairs, all ordered.
- The reference comparator byte-matches the Rust core (`rhoella-rs` 0.2.0 on crates.io); the magnus binding (`RhoellaNative::Collation`) routes to it when built.
- Data resolution mirrors Rhoella::Cldr: the rhoella-cldr gem, an explicit path, or `RHOELLA_COLLATION_DATA`.

## [v0.1.2](https://github.com/rhoella/rhoella/releases/tag/v0.1.2) — 2026-11-29

* Static reference analysis for host-side strictness.

## [v0.1.1](https://github.com/rhoella/rhoella/releases/tag/v0.1.1) — 2026-11-29

* Parser v3: upstream-conformant placeables, attributes and cycle detection.
* Upstream resolution conformance: the fluent-rs behavior fixtures now run in-suite.

## [v0.1.0](https://github.com/rhoella/rhoella/releases/tag/v0.1.0) — 2026-11-29

Initial release of rhoella — the minimal Fluent (FTL) engine for Metanorma: Ruby reference implementation with Python, Rust and TypeScript (wasm-ready) ports sharing one conformance vectorsuite.

Consumed by ladl (metanorma/ladl) as the `rhoella ~> 0.1` dependency.

