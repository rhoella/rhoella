# The cross-build images (rake-compiler-dock 1.13.0 + the rb-sys Rust layer)

The native platform gems are cross-built by `oxidize-rb/actions/cross-gem`
(`rb-sys-dock`) inside a rake-compiler-dock image. The official
rake-compiler-dock images carry the cross Rubies and C toolchains but no
Rust toolchain; `oxidize-rb/rb-sys` publishes its own `rbsys/*` images that
add that layer (rustup + the cross target, bindgen's libclang, cmake, the
per-target `CC`/`AR`/linker environment, `rb-sys-dock`).

`rbsys/*` still ships the rake-compiler-dock 1.13.0 **rc1** image (Ruby
4.1.0-preview1) — rb-sys has not bumped its pin to the 1.13.0 release
(oxidize-rb/rb-sys#816) — while rake-compiler-dock 1.13.0 carries Ruby
**4.1.0 final** (rake-compiler-dock#222, PR #226). So these Dockerfiles
rebase the rb-sys layer on the official `ghcr.io/rake-compiler/...:1.13.0`
images.

- `Dockerfile.<platform>` — one per platform in the release matrix,
  vendored from `oxidize-rb/rb-sys` `docker/Dockerfile.*` at commit
  `7c4fee8b7fc1a239aa4b0987a9ecde860975bd5f` with these edits: the `FROM`
  points at the official `1.13.0-mri-<platform>` image; `RUBY_TARGET`
  names the gem platform we publish (the glibc builds are `*-linux-gnu`,
  never bare `-linux` — rake-compiler-dock#117); the six Dockerfiles that
  carried rb-sys's `llvm-10`/`llvm-12` `LIBCLANG_PATH` use the 1.13.0
  image's own llvm (`/usr/lib/llvm-14/lib` — the base is Ubuntu 22.04,
  whose default clang is 14); and the two mingw-ucrt sysroots are the
  1.13.0 image's. The aarch64-mingw-ucrt image is rb-sys's recipe: bindgen
  gets `--target=aarch64-w64-mingw32 --sysroot=/llvm-mingw/aarch64-w64-mingw32`
  only, and its include detection runs the llvm-mingw `clang` on `PATH`,
  which contributes its resource dir and
  `/llvm-mingw/aarch64-w64-mingw32/include`. Do not add the libclang
  resource dir with `-I` there: both resource dirs ship a `stdint.h`
  wrapper under the same `__CLANG_STDINT_H` guard, so the second wrapper is
  skipped and no real `stdint.h` is ever parsed (`int64_t` et al. "unknown
  type name" in `ruby/internal/value.h`). The x64-mingw-ucrt image's xpack
  toolchain has no `clang` for bindgen's detection, so it names the sysroot
  include and the libclang resource include explicitly
  (`-I/xpack-mingw/x86_64-w64-mingw32/include`,
  `-I/usr/lib/llvm-14/lib/clang/14.0.0/include`) alongside `--target=` and
  `--sysroot=`. Every image pins `RUSTUP_DEFAULT_TOOLCHAIN` to **1.101.0**
  — the channel of `rust-toolchain.toml` and of the native CI job
  (rhoella/rhoella#395; the release-invariant step keeps the three equal;
  a floating `stable` rebuilt a platform binary on every image build).
  Rust 1.101.0 enabled native TLS on `*-windows-gnu`
  (rust-lang/rust#159021), which needs binutils ≥ 2.44 (section-relative
  relocations for the Windows TLS model); the official image's xpack
  mingw-w64-gcc 12.4.0 ships binutils 2.42, so the first native
  `thread_local` access in the loaded DLL segfaulted (std's `HashMap`
  `RandomState` keys, reached through the core's `set_data_dir` —
  rhoella/rhoella#390; 0.3.88 pinned Rust 1.100.1 as the stopgap). The
  x64-mingw-ucrt Dockerfile now replaces `/xpack-mingw` with xpack
  mingw-w64-gcc 15.2.0-2 (sha256-pinned; binutils 2.45, POSIX thread
  model) and asserts the ld version at image build — the root fix, so the
  pin could move back to the current stable. The aarch64-mingw-ucrt
  gnullvm target (llvm-mingw lld) already used native TLS and is
  unaffected. `ci.yml`'s `platform-smoke` and `container-smoke`
  jobs (and `release.yml`'s, gating `native-publish`) install every
  cross-built gem on a runner that executes it — a gem that segfaults on
  load is not a release (rhoella/rhoella#394).
- `setup/` — the rb-sys image setup scripts, verbatim from the same commit
  (MIT, see `LICENSE-rb-sys-MIT`).
- `release.yml`'s `native-build` job builds the image for its matrix
  platform (`docker/build-push-action`, local load only — nothing is
  pushed), asserts its cross-ruby install tree
  (`/usr/local/rake-compiler/ruby/*/ruby-4.1*`) is the released
  `ruby-4.1.0` with no prerelease, and
  points the cross-gem step at it via `RCD_IMAGE`. `ci.yml`'s
  release-invariant step asserts every `Dockerfile.*` is based on the
  official 1.13.0 image and that `release.yml` uses the locally built
  image.

If rb-sys later publishes `rbsys/*` images on rake-compiler-dock 1.13.0
(oxidize-rb/rb-sys#816), `release.yml` may point at them instead
(`RCD_IMAGE=rbsys/<platform>:docker-rake-compiler-dock-1.13`) once the
image is verified to carry the released `ruby-4.1.0` cross build; this directory stays the
recipe for the interim.
