# Assurance — trust signals, supply chain and how to verify them

This page records the fleet's assurance posture (`rhoella/rhoella#466`): what
each repository in the fleet attests, which gates run in CI, where the
conformance evidence lives, and the exact commands that reproduce a
verification. Every claim below was verified against the repositories'
workflows and files at the time of writing; the section **Not in place**
lists honestly what is *not* claimed.

The fleet is six repositories: the five release repositories (`rhoella` —
the Ruby reference and gem, `rhoella-rs` — the Rust core, `rhoella-ts` — the
TypeScript leg and npm package, `rhoella-py` — the Python leg and PyPI
package, `rhoella-cldr` — the sealed CLDR data package) and the conformance
snapshot `rhoella-testsuite`.

## 1. SLSA build provenance

Every release artifact published from this fleet is built on GitHub-hosted
runners and attested in the same workflow run that publishes it, with
[`actions/attest-build-provenance`](https://github.com/actions/attest-build-provenance)
(v4.2.2, pinned by SHA). The attestation is a Sigstore-signed statement
bound to the repository, workflow, commit and the artifact's digest
(`id-token: write` + `attestations: write`); the attested file is the exact
file the registry receives.

| Repository | Workflow | Attested artifacts | Verify a downloaded file with |
|---|---|---|---|
| `rhoella` (gem) | `release.yml` — `native-publish` attests `pkg/*.gem`; `source-publish` builds the source gem, attests it, then pushes | the 10 platform `.gem` files and `rhoella-<version>.gem` | `gh attestation verify rhoella-<version>.gem --repo rhoella/rhoella` |
| `rhoella-rs` | `release.yml` — `cargo package --locked --no-verify`, publish (idempotent), then attest the `.crate` and the CycloneDX SBOM; `cli-binaries.yml` — the `checksums` job attests the release archives, `SHA256SUMS` and the VSIX files | `rhoella-<version>.crate`, `rhoella.cdx.json`, `rhoella-<version>-<target>.tar.gz`, `rhoella-lang-<version>.vsix` (universal + the six bundled variants), `SHA256SUMS` | `gh attestation verify rhoella-<version>.crate --repo rhoella/rhoella-rs`; `gh attestation verify rhoella-<version>-x86_64-unknown-linux-gnu.tar.gz --repo rhoella/rhoella-rs` |
| `rhoella-ts` | `release.yml` — `npm pack --ignore-scripts`, attest `rhoella-*.tgz`, then publish **the same tarball** with npm Trusted Publishing (OIDC) | `rhoella-<version>.tgz` | `gh attestation verify rhoella-<version>.tgz --repo rhoella/rhoella-ts` |
| `rhoella-py` | `release.yml` — the publish job attests `dist/*` (wheels + sdist) before `pypa/gh-action-pypi-publish` (Trusted Publishing) | every wheel and the sdist | `gh attestation verify rhoella-<version>-cp310-abi3-manylinux2014_x86_64.whl --repo rhoella/rhoella-py` |
| `rhoella-cldr` | `release-npm.yml` (pack → attest tarball → publish), `release-crates.yml` (`cargo package --locked` → attest `.crate` → publish), `release-pypi.yml` (attest `python/dist/*` → publish) | npm tarball, `.crate`, wheels + sdist | `gh attestation verify rhoella-cldr-<version>.crate --repo rhoella/rhoella-cldr` |
| `rhoella-testsuite` | — (the snapshot publishes no built artifacts) | — | — |

Notes:

- npm and PyPI use **Trusted Publishing** (OIDC): no long-lived publish
  tokens are stored in any repository. crates.io and RubyGems use their
  OIDC / trusted-publisher paths as configured in the release workflows.
- The `rhoella-cldr` **gem** leg uses the shared `metanorma/ci` reusable
  workflow, which does not carry an in-repo attestation step — only the
  npm, crates.io and PyPI legs of `rhoella-cldr` are attested (recorded,
  not hidden).
- `rhoella-rs` `release.yml` publish is idempotent: a re-run for an
  already-published version skips `cargo publish` and still attests and
  attaches the SBOM. `cargo publish` deletes `target/package/*.crate` after
  upload, so the attested crate is produced by `cargo package` first — the
  same bytes cargo uploads.
- What an attestation proves: the artifact's digest was produced by the
  named workflow run on the named commit — **provenance**. It is a
  different property from build reproducibility, which is measured
  separately in `rhoella-rs` (the `repro` gate and the deterministic
  release archives, section 3) with an explicit same-platform scope.

## 2. OpenSSF Scorecard and SECURITY.md

The five release repositories each carry the standard Scorecard workflow
(`.github/workflows/scorecard.yml`: `ossf/scorecard-action` v2.6.0 pinned
by SHA, `publish_results: true`, SARIF upload, weekly schedule plus
`workflow_dispatch` and `branch_protection_rule`/`push` triggers) and a
README badge; results are published to the OpenSSF Scorecard API.

Each carries a `SECURITY.md` directing vulnerability reports through
GitHub's **private vulnerability reporting** (the repository's Security
tab → *Report a vulnerability*; no e-mail address is published), naming
the supported versions (the current major line) and the supply-chain
properties listed here. `rhoella-testsuite` publishes no artifacts and has
no `SECURITY.md`.

## 3. CI assurance gates

### `rhoella-rs` (Rust core)

| Gate | What it runs |
|---|---|
| `test` | the full suite: library + integration tests, all family oracles, the MF2 official suite (462/462), behavior fixtures (175/4), the CLI / LSP / MCP smoke tests |
| `fuzz` | cargo-fuzz smoke over the five committed targets (`fluent_bundle`, `mf2`, `cst`, `collation`, `rbnf`), 30 s each over the committed seed corpora (`fuzz/corpus/<target>/`) |
| `miri` | Miri (nightly) over the pure core subset — the NFD tables and canonical ordering, the plural-rule decimal parse and the in-memory sealed-package seam (mmap readers are outside Miri) |
| `sanitizers` | ASan over the five fuzz targets (20 s each) and TSan over the threaded `fluent_bundle`/`mf2`/`cst` targets (15 s each, `--build-std`) |
| `mutants` | cargo-mutants over the pinned module set (`src/nfd.rs`; `.cargo/mutants.toml`) with `tools/mutation_gate.py` failing on any missed mutant or failed build (a timeout counts as caught) |
| `deny` | `cargo deny check` over `deny.toml`: advisories (with one recorded dev-only exception, `RUSTSEC-2024-0449` via the dev-dependency `serde_yaml`), the SPDX license allowlist (MIT / Apache-2.0 / BSD-2-Clause / Unicode-3.0 / Zlib), wildcard bans, registry/source policy |
| `editors` | tree-sitter grammars regenerate without drift, corpus tests, VSIX packaging |
| `bench` | criterion benches vs the main baseline, and the paired, interleaved cross-engine gate against fluent-rs (tie bands documented in `docs/benchmarks.md`) |
| `fourway` | the eight-engine board with the identical-output precheck and the `--check-primitives` bars |
| `icu4x` | the ICU4X differential harness (`--check`: zero undocumented differences) |
| `vet` | `cargo vet` (cargo-vet 0.10.5) against the committed `supply-chain/` store: `config.toml` carries a 98-exemption baseline for the locked dependency graph and `[policy.rhoella] audit-as-crates-io = false`; `audits.toml` holds audits. `Cargo.lock` is committed so the vet graph, the reproducible builds and the release archives see one dependency graph — a new or upgraded crate stays uncovered until `cargo vet regenerate exemptions` (or an audit) is committed |
| `repro` | `tools/repro_check.sh`: builds the `rhoella` release binary twice in clean target directories with `SOURCE_DATE_EPOCH` (the commit timestamp) and `RUSTFLAGS="--remap-path-prefix=<workspace>=/rhoella --remap-path-prefix=<cargo home>=/cargo"`, and fails unless the two binaries are byte-identical |
| `ClusterFuzzLite (code-change)` | `.github/workflows/clusterfuzzlite.yml` — ClusterFuzzLite `build_fuzzers` + `run_fuzzers` (google/clusterfuzzlite v1, pinned at `884713a6c30a92e5e8544c39945cd7cb630abcd1`), address sanitizer, 120 s, code-change mode, on PRs touching `src/`, `fuzz/`, `Cargo.toml`, `.clusterfuzzlite/`, `.dockerignore` or the workflow plus `workflow_dispatch`; the `.clusterfuzzlite/` rust integration (`project.yaml`, `Dockerfile`, `build.sh`) builds the five cargo-fuzz targets and zips the committed seed corpora; no secrets (the run's `GITHUB_TOKEN`) |

`release.yml` re-runs `cargo deny check` and generates the CycloneDX SBOM
(`cargo cyclonedx --format json`, `rhoella.cdx.json`), which is attached to
the GitHub Release.

`cli-binaries.yml` builds the release archives with the same reproducible
environment (`SOURCE_DATE_EPOCH` from the commit timestamp and the
`--remap-path-prefix` flags) and packages them deterministically — fixed
mtimes (1970-01-01 UTC), sorted member lists, uid/gid 0, `ustar` format
and `gzip -n` (GNU tar and bsdtar branches) — so the tarballs are
byte-identical across rebuilds of the same target.

### `rhoella` (Ruby reference and gem)

CI runs the Ruby 3.0–4.1 matrix, the native extension job, the mswin-4.1
source-build smoke, the cross-image docker builds (when `docker/` or the
workflows change), the platform/container smoke matrix, the source-gem
smoke, the vector-regeneration diff gate (`tools/gen_vectors.rb`), the
MF2 conformance `--check` against `docs/messageformat2-conformance.json`,
the behavior/conformance/oracle suites, and the fresh-process Ractor
conformance sweep. `fuzz.yml` runs the Ruby differential fuzzer
(`tools/fuzz_parity.rb`) over a wide seed range; `windows mswin smoke`
builds and smokes the source gem on mswin.

The reference's Unicode normalization (`NFC` / `NFD` / `NFKC` / `NFKD`)
evaluates the baked UCD 18.0.0 tables on every Ractor — the canonical
decomposition and combining-class tables
(`Rhoella::Collation::NFD_DECOMPOSITIONS` / `CANONICAL_COMBINING_CLASSES`,
regenerated from UCD 18.0.0 `UnicodeData.txt`) plus the sealed
`normalization.json` artifact's compatibility decompositions (3,901) and
`Full_Composition_Exclusion` set (1,120) (rhoella-cldr 0.2.57) — so the
result does not depend on the Ruby runtime's own Unicode version and a
worker Ractor matches the main Ractor. `tools/normalization_gate.rb` runs
the UCD 18.0.0 `NormalizationTest.txt` (sha256-pinned, Parts 0–5) through
the operations in the main and in a worker Ractor: **20,171/20,171 cases
pass, main == worker** (a local gate like the other UCD gates, not a CI
job).

### `rhoella-ts`

`test` (the full pure-TS suite, the MF2 official suite, the
`Intl.MessageFormat` adapter's 462/462, the 65,954 wasm-CLDR checks, the
surface parity matrix), `pack-smoke` (packed tarball, ESM + CJS),
`wasm` (the wasm-pack build and Node smoke), `wasi` (the
`wasm32-wasip3` component built and smoked under wasmtime — pinned,
sha256-checked), `napi-prebuilds` (per-runner builds + installed-tarball
smokes on six runners), `napi-cross` (zig musl cross builds + Alpine
smoke).

### `rhoella-py`

`test` on Python 3.10 and 3.12, the `free-threaded` job on 3.14t, and the
Wheels matrix (abi3, cp314t, abi3t wheels across the platform matrix with
the QEMU smoke). The release workflow attests `dist/*` before publish.

### `rhoella-cldr`

`verify` on Ruby 4.0/4.1: `tools/verify_cldr.rb` — SHA-256 seals for every
artifact in `manifest.json`, the JSON-Schema gate (`schemas/`, one schema
per family plus manifest/delta/family-manifest/collation-root/baked
entries), inventory, delta and crate-payload freshness
(`tools/payload_check.rb`), bake reproducibility (`bake-repro.yml`), the
wrapper seal tests (TS, Python, Rust), and the CLDR upstream watch
(`cldr-upstream-watch.yml`).

### `rhoella-testsuite`

The `release-audit` workflow (daily and on demand) runs
`tools/release_audit.rb` — registry truth as a gate:

- every leg's registry (RubyGems, npm, PyPI, crates.io) serves the version
  of the leg's latest GitHub Release;
- the `rhoella` gem's whole platform set is on RubyGems with every
  platform variant published **before** the `ruby` source gem (so a
  resolve can never land on a version without its precompiled builds);
- the three native legs' core locks (`rhoella/Cargo.lock`,
  `rhoella-ts/Cargo.lock`, `rhoella-py/rust/Cargo.lock`) match the latest
  `rhoella` crate release;
- the gem's cross-build image pin and the Rust toolchain pin stay fresh.

A non-zero exit on any drift fails the workflow. Locally:

    ruby tools/release_audit.rb

## 4. The sealed CLDR package

Locale data is the optional `rhoella-cldr` package: every artifact is
listed with a SHA-256 in `manifest.json` (the seal) and every read in every
leg is lazy and checksum-verified against it; a corrupted or tampered
artifact raises `Rhoella::CldrError` (the respective `CldrError` /
`CldrSealError` in the other legs) instead of serving wrong data. The
package ships `schemas/` and the verification tooling:

    ruby tools/verify_cldr.rb          # seals + schema gate + inventory (in rhoella-cldr)

Subset packages produced by `tools/subset_package.rb` copy the original
seals verbatim and are verified by the same tool; the verified on-demand
HTTP loaders (TypeScript `rhoella-cldr/fetch`, Python `RemotePackage`,
Ruby `Rhoella::Cldr::Loader`, the Rust manifest/verify helpers) check each
artifact's SHA-256 against the manifest before serving it. The engine
itself needs no ICU at runtime.

## 5. Conformance and differential evidence

The evidence behind the "one localization semantic" claim is reproducible
from the repository tools (`docs/comparison-board.md` is the live board):

- **MF2**: the official unicode-org/message-format-wg suite at commit
  `f7de92a0593b`, vendored at `testsuite/mf2/` — 462/462 in all four legs;
  the machine-readable report `docs/messageformat2-conformance.json`
  (`tools/mf2_conformance.rb --json`, CI-gated by `--check`).
- **Fluent**: the fluent-rs behavior fixtures (175 pass / 4 documented
  skips, gated by count) and the 39 upstream parser fixtures.
- **CLDR family oracles**: 40 families / 78,747 cases generated from the
  Ruby reference and replayed byte-identically by Rust, TypeScript and
  Python; the CLDR sweep (3,264 cases) and the 182-row cross-leg surface
  parity matrix (`testsuite/surfaces.json`).
- **ICU gates**: collation tailorings vs Node `Intl.Collator` (0 strict
  disagreements, 0 lost distinctions), collation options, `Intl.PluralRules`
  / `NumberFormat` / `DateTimeFormat` differential sweeps
  (`docs/intl-differential.md`), the `Intl.Segmenter` + UCD 18.0.0 break
  tests (all 22,655 pass, 0 ruled), the ICU `uconv` transliteration gate
  (`docs/transforms.md`).
- **ICU4X**: `benches/icu4x/` differential harness (`docs/icu4x-differential.md`)
  — 78,205 cases, 77,777 agree, 428 ruled across six documented causes,
  0 undocumented (`icu4x` CI job runs `--check`).
- **Unicode normalization**: UCD 18.0.0 `NormalizationTest.txt`
  (Parts 0–5, 20,171 cases) through `tools/normalization_gate.rb` in the
  main and in a worker Ractor — 20,171/20,171, main == worker, over the
  baked UCD 18.0.0 tables (rhoella-cldr 0.2.57 `normalization.json` + the
  regenerated NFD/combining-class tables).

## 6. Not in place (recorded honestly)

These items are deliberately **not** claimed; the owner decides whether and
when to add them (`rhoella/rhoella#466`, `#472`):

- **OSS-Fuzz proper**: the ClusterFuzzLite code-change integration runs in
  the repository's own CI (section 3); applying the project to OSS-Fuzz
  (long-running batch fuzzing on Google's infrastructure, and the
  ClusterFuzzLite storage repository for batch mode) is a maintainer step
  that has not been taken.
- **Reproducible builds beyond one platform and toolchain**: the `repro`
  gate establishes that two clean builds are byte-identical on the same
  platform and toolchain (ubuntu-latest in CI, macOS arm64 locally), and
  the release tarballs are deterministic (fixed mtimes, sorted members,
  uid/gid 0, `ustar`, `gzip -n`). Cross-platform bit equality of the
  binaries and bit-for-bit rebuilds of the `.gem` / wheel / `.crate`
  artifacts are not claimed; the SLSA attestations establish provenance
  and artifact integrity, not rebuild equality.
- **`rhoella-cldr` gem leg**: published through the shared `metanorma/ci`
  workflow without an in-repo attestation step.
- **npm platform packages and VS Code Marketplace publication** are
  owner-gated (trusted-publisher registration and marketplace tokens); the
  runbooks are in `rhoella-ts/docs/npm-platform-packages.md` and
  `rhoella-rs/docs/lsp.md`.
- OpenSSF Scorecard scores are published by the action itself; this
  document does not quote a score.
