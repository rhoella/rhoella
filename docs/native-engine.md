# The Native Engine: the magnus extension, the stable-API fallback, Ractors

The Rust core (`rhoella-rs`) is the engine; the Ruby gem is a runtime over it
through the magnus extension in `ext/rhoella_native` (the `rhoella` crate is
pinned in `ext/rhoella_native/Cargo.toml`). This document specifies the
binding's contract: how the extension is loaded and selected, the platform-gem
layout and ABI rules, the stable-API compiled fallback, the data-directory
seeding seam, and the Ractor surface. The extension is optional: when it is
absent the Ruby reference (`reference/ruby`) is the engine and the public API
is unchanged.

## Selection and fallback

- `Rhoella::Native.available?` — the extension loaded.
- `Rhoella::Native.active?` — available and not disabled; `Rhoella::Native.engine`
  returns `"rust"` or `"ruby"`. `RHOELLA_ENGINE=ruby` forces the reference (the
  conformance-vector generator does).
- Load order (`reference/ruby/rhoella/native.rb`): `rhoella/<major.minor>/rhoella_native`
  (the installed platform gem's versioned path) → `rhoella/rhoella_native`
  (source gem / dev build) → `../../../lib/rhoella_native/rhoella_native`
  (dev bundle) → `rhoella_native/rhoella_native`. The first that loads wins;
  with none installed the reference engine runs.
- Every dispatched surface calls the binding only when `Native.active?`; the
  JSON payloads are parsed and frozen (the `Rhoella::Record` wrappers), and
  the core's error kinds are re-raised as the public classes (`ParseError`,
  `ResolutionError`, `FunctionError`, `CldrError`, ...) with the reference's
  wording (`Native.translate` maps the core's data-source failures).

## The platform gems

- `release.yml` builds the ten platform gems with the oxidize-rb `cross-gem`
  action against the `rbsys/<platform>:docker-rake-compiler-dock-1.13` dock
  image. `RUBY_CC_VERSION` = `4.1.0:4.0.7:3.4.11:3.3.12:3.2.11` is passed in
  the environment: `rb-sys-dock` reads it directly when `--ruby-versions` is
  omitted (`rb_sys` 0.9.130 pins rake-compiler-dock 1.12.0, whose resolver
  rejects 4.1).
- The Linux native gems are tagged `-linux-gnu` (the glibc builds) and
  `-linux-musl` — never the generic `-linux` tag beside a `-linux-musl` one:
  the generic tag also matches musl hosts, and some bundler/rubygems versions
  then install the glibc build on a musl system (rake-compiler-dock#117).
  `release.yml` maps the cross-gem matrix's generic Linux platforms to their
  gnu names (`x86_64-linux-gnu`, `aarch64-linux-gnu`, `arm-linux-gnu`);
  rb-sys publishes no `arm-linux-gnu` image alias, so that build pins
  `RCD_IMAGE` to the `rbsys/arm-linux` image (the same container;
  `RUBY_TARGET` stays `arm-linux-gnu`, so the gem is named `-arm-linux-gnu`).
  Musl users need bundler ≥ 2.5.6 (rubygems#7432).
- Each platform gem carries one native library per Ruby minor:
  `lib/rhoella/<major.minor>/rhoella_native.so|bundle|dll` (3.2, 3.3, 3.4,
  4.0, 4.1). `native.rb` picks the one matching `RUBY_VERSION`.
- Ruby 4.1: the 4.1 binary is cross-built against the released Ruby 4.1.0
  headers. The platform gems are built through `docker/` — the official
  rake-compiler-dock 1.13.0 image
  (`ghcr.io/rake-compiler/rake-compiler-dock-image:1.13.0-mri-<platform>`,
  which carries `ruby-4.1.0.tar.gz`) plus the rb-sys Rust layer (rustup and
  the target, libclang, cmake, the per-target CC/AR/linker environment,
  `rb-sys-dock`) — built per platform in the release run and handed to
  rb-sys-dock through `RCD_IMAGE` (the `rbsys/*` images still bake the
  1.13.0 rc1 image, 4.1.0-preview1 — oxidize-rb/rb-sys#816;
  rhoella/rhoella#379). The release job asserts the image's cross-ruby
  tree is the released `ruby-4.1.0` and no prerelease, and the
  `cross-image` CI job runs one whole cross-gem build through the recipe
  on PRs that touch `docker/`.
  The extension ABI-version check exists only in prerelease Rubies
  (`configure.ac` defines `RUBY_ABI_VERSION` only when `RUBY_PATCHLEVEL` is
  negative), so a released Ruby never rejects a 4.1 binary; the
  `incompatible ABI version of binary` rejection seen on 4.1.0-preview2 was
  the prerelease check.
- The built gem is asserted before upload (`.github/scripts/assert_platform_gem.rb`):
  every `RUBY_CC_VERSION` minor has its native file, and `llvm-nm` confirms
  the 4.1 binary defines the compiled stable-API `impl_*` symbols instead of
  leaving them undefined (rhoella/rhoella#333).
- Every cross-built platform gem is then installed and exercised on a
  runner that executes it (rhoella/rhoella#394) — `platform-smoke`
  (`ubuntu-latest`, `ubuntu-24.04-arm`, `macos-15`, `macos-15-intel`,
  `windows-latest`, `windows-11-arm`) and `container-smoke` (the armv7
  and musl gems inside `ruby:3.4` / `ruby:3.4-alpine` under QEMU), running
  `.github/scripts/platform_smoke.rb`: `require "rhoella"` (the load-time
  `publish_ractor_state!` and its native `set_data_dir`) and a CLDR-backed
  surface on the Rust engine. `ci.yml` runs the smokes whenever the
  cross-image matrix runs; `release.yml` gates `native-publish` on them —
  a gem that builds but cannot be loaded on its own platform is not a
  release (the 0.3.87 x64-mingw-ucrt gem crashed every Windows Ruby,
  rhoella/rhoella#390).
- `Rhoella::Native.build_info` (rhoella/rhoella#395) is the provenance of
  the loaded extension — `rustc`, `rustc_commit`, `rustc_date`, `target`,
  `profile`, `core` (the locked `rhoella` crate), `magnus` and
  `magnus_vendored` (the vendored patch) — a frozen `Rhoella::Record`, nil
  on the reference engine; `rhoella doctor` prints it. The Rust toolchain
  is pinned in three places that the release-invariant step keeps equal:
  `rust-toolchain.toml` (local and CI builds), every cross image's
  `RUSTUP_DEFAULT_TOOLCHAIN`, and the native CI job's toolchain input —
  1.101.0 (rhoella/rhoella#390 is fixed at the root: the x64-mingw-ucrt
  image ships binutils 2.45 — xpack mingw-w64-gcc 15.2.0-2, ld version
  asserted at image build — where the official image's binutils 2.42
  could not link Rust's native Windows TLS; 0.3.88–0.3.89 pinned 1.100.1
  as the stopgap). One explicit exception: the x64-mingw-ucrt image stays
  on 1.100.1 (rhoella/rhoella#410) — native windows-gnu TLS is a
  load-order hazard (a DLL loaded after threads exist has no TLS block on
  them, and the first std `thread_local!` access aborts the host; this is
  the AccessError of metanorma/metanorma-pdfa#199). The image installs
  1.100.1 as its default and forces `RUSTUP_TOOLCHAIN="1.100.1"` in
  `/etc/rubybashrc` (overriding `rust-toolchain.toml`); the
  release-invariant step requires the two to agree and not to exceed the
  channel. The late-load platform smoke (`platform_smoke_late_load.rb`: a
  thread spawns, then loads the gem, then runs the engine from that
  thread) is the gate. Bump the exception only with a load-order-safe
  cdylib.
- The source gem compiles the extension on install (`ext/rhoella_native/extconf.rb`,
  mkmf + `rb_sys/mkmf`). Dev builds: `(cd ext/rhoella_native && cargo build --release)`
  or `rake compile`. `RHOELLA_PURE_RUBY=1` / `RHOELLA_NATIVE=0` or a non-CRuby
  engine emits a no-op Makefile.

## The stable-API compiled fallback

- magnus 0.9 enables rb-sys's `stable-api` feature. rb-sys 0.9.130 has Rust
  stable-API implementations for Ruby ≤ 4.0 and none for 4.1, so Ruby 4.1 uses
  the compiled C fallback (`rb-sys/src/stable_api/compiled.c`, the `impl_*`
  symbols).
- magnus 0.9.5 (crates.io) carries the Ruby 4.1 Windows fix: Ruby 4.1 moved
  the index/length APIs (`rb_str_*`, `rb_ary_*`, the debug inspector, …) to
  `rb_len_t`, which is `int64_t` on 64-bit Windows where `c_long` is `int32`,
  and magnus 0.9.4's `as c_long` argument casts failed the mingw-ucrt builds.
  0.9.5 types those arguments as `rb_len_t` (`rb_sys::rb_len_t` on Ruby ≥ 4.1,
  `c_long` before). The earlier vendored 0.9.4 copy
  (`ext/rhoella_native/vendor/magnus`) is no longer patched in — the
  `[patch.crates-io]` entry is gone and the build uses the crates.io 0.9.5.
- `extconf.rb` sets `rust.use_stable_api_compiled_fallback = true` (the
  rb_sys/mkmf seam) and exports `RB_SYS_STABLE_API_COMPILED_FALLBACK=1` into
  the build env: under an explicit cargo `--target` (cross builds) Cargo does
  not pass RUSTFLAGS `--cfg` to build scripts, and the env var is what the
  rb-sys build script reads.
- Darwin cross builds: the rb-sys darwin dock images' osxcross wrappers
  (`CC_aarch64_apple_darwin=aarch64-apple-darwin-cc` ...) are shebang-less
  scripts that rb-sys-build's tool probe cannot spawn — it falls back to the
  host `cc`, the archive is built for the wrong arch, and the Mach-O link with
  `-undefined dynamic_lookup` silently drops it (undefined `impl_rarray_len`
  etc. at runtime). `extconf.rb` routes the `*-apple-darwin` `CC`/`AR` wrappers
  through `sh` (path-resolved; rhoella/rhoella#334).
- The CI native job's direct `cargo build --release` carries the same
  `RB_SYS_STABLE_API_COMPILED_FALLBACK=1` environment.

## Data-directory seeding

- The core resolves one package directory: an explicit path or the
  `RHOELLA_CLDR_DATA` env var; it knows nothing of the installed gem.
- Ruby resolves explicit path → installed `rhoella-cldr` gem → ENV, and hands
  the core the directory before a bound call: `Rhoella::Cldr.data_path=` /
  `Rhoella::Collation.data_path=` call `Native.set_data_dir`; `Native.seed`
  runs before each bound call (`invoke`) and points the core at the module's
  resolved package directory when it moved (the core's `set_data_dir` drops
  its caches). An unresolved surface leaves the core to its own ENV arm (or
  error).
- `Rhoella.publish_ractor_state!` (main Ractor): resolves the Cldr / Punctuation /
  Collation package directories into the shared data layer (`Rhoella::Data`) and seeds
  the core (Cldr + Collation). The directory the core reads is itself global read-only
  configuration, tracked as `Rhoella::Data.dir(:core)` — `Native.set_data_dir` re-points
  it. It runs automatically as the library loads in the main Ractor and after every
  `data_path=` (each directory is resolved and published immediately), so a worker
  spawned later needs no setup or publish step; `RHOELLA_NO_AUTOPUBLISH=1` skips the
  load-time publish for a host that calls `publish_ractor_state!` itself. The publish
  also runs `Rhoella.eager_load_for_ractors!`: Ruby < 3.4 forbids an autoload and any
  `require` from a non-main Ractor (`Ractor::UnsafeError`, or `Ractor::IsolationError`
  on RubyGems' activation monitor), so every lazily loaded public-API constant — the
  RBNF / plural-rule / MF2 / CST / Record autoloads, the collation decomposition table,
  `Digest::SHA256` (the digest gem requires `digest/sha2` on first reference) — is
  materialized in the main Ractor before any worker runs (rhoella/rhoella#371). The
  CLI autoload stays lazy (optparse; the command line is a process-entry surface).
- Host configuration is main-Ractor state: `data_path=` on the three surfaces and
  `Native.set_data_dir` raise `Ractor::IsolationError` from a non-main Ractor
  (`Data.main_only!`) — a worker's `data_path=` used to re-point the process-global
  core while the shared layer ignored it, breaking the main Ractor's next call
  (rhoella/rhoella#372).
- Worker Ractors need Ruby ≥ 3.1: on 3.0 the VM forbids class/module instance variable
  and `ENV` access from a non-main Ractor, so the shared `Rhoella::Data` layer is
  unreadable there whatever the library does.

## Ractors

- The extension declares itself Ractor-safe (`rb_ext_ractor_safe(true)` in the
  magnus init).
- The function builtins (`Rhoella::Functions::NUMBER` / `SPELLOUT` / `ORDINAL`
  / `LIST`, the MF2 `"string"` function) are shareable callables: Ruby 4.0+
  uses `Ractor.make_shareable(method(:...))`; older Rubies reject shareable
  Method objects and get a shareable lambda fallback
  (`Rhoella.shareable_callable`). The Method form avoids a CRuby 4.0 defect:
  a shareable Proc called concurrently from several Ractors aborted the
  interpreter (the ruby/ruby #21200 class; rhoella/rhoella#306). The Method form is
  permanent — a revert has no benefit and would reintroduce the abort on the supported
  4.0.x Rubies (rhoella/rhoella#315). Ruby 4.1's per-Ractor GC fixes the underlying defect.
- The Context architecture (owner ruling 2026-12-23): global read-only content is
  SHARED — `Rhoella::Data` holds the resolved package directories and every loaded
  artifact (manifest, baked JSON, punctuation profiles, derived indexes) as one
  deep-frozen, shareable object per artifact; worker Ractors read those objects by
  identity, and a worker that misses (main never loaded it) parses its own shareable
  copy into its Context without writing the shared store. Context information is NOT
  shared: each thread of execution owns a `Rhoella::Context` holding the compiled
  state (RBNF rule groups, collation comparators) and its own copies. Every public
  operation accepts an explicit `context:` — the call runs under that Context
  (`Rhoella::Context.with(ctx) { ... }`) and `Context.current` is untouched; the
  default is the calling thread's own Context.
- The reference (pure-Ruby) collation comparator decomposes through the baked
  shareable `Rhoella::Collation::NFD_DECOMPOSITIONS` table plus the Hangul
  algorithm — not `String#unicode_normalize`, whose pure-Ruby cache a worker
  cannot read. The Transforms `NFC`/`NFD`/`NFKC`/`NFKD` operations use the
  same baked UCD 18.0.0 tables on every Ractor: the canonical decompositions
  and combining classes above plus the compatibility decompositions and
  composition exclusions of the sealed `normalization.json` artifact
  (rhoella-cldr 0.2.57, `Rhoella::Cldr.normalization`; rhoella/rhoella#470).
- A worker spawned after the host configured its paths needs no publish call; when
  no package resolves anywhere it raises the named missing-package `CldrError`.
  `spec/ractor_conformance_spec.rb` (rhoella/rhoella#362, #371, #372, #373): the full
  156-probe surface sweep (`spec/support/ractor_probes.rb`) inside `Ractor.new` of a
  FRESH process whose main Ractor never called a surface, equal to a main-Ractor run of
  the same sweep; the load-time eager loading (only the CLI autoload stays pending);
  the main-only configuration guard (a worker's `data_path=` raises and the main Ractor
  keeps working); main-Ractor context state not leaking into workers; the explicit
  `context:` seam on every surface. CI runs it on Ruby 3.1–4.1 in the pure-reference
  lane. `spec/ractor_spec.rb`: sequential workers and four concurrent workers compared
  against the main Ractor over the same sweep; `tools/ractor_stress.rb` is the
  four-worker stress.

## Verification

- `bundle exec rspec` (reference: set `RHOELLA_ENGINE=ruby`; native: the
  extension built), `RHOELLA_ENGINE=rust` in CI's native job,
  `spec/ractor_spec.rb` for the worker surface.
- Release builds: `release.yml` (cross-gem → assert_platform_gem → publish
  platforms first, source gem last).
