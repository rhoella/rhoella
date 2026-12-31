# Security policy

This repository ships the `rhoella` Ruby gem — the Ruby reference of
rhoella (the arbiter that generates the conformance vectors) and the
optional native extension over the Rust core — together with the
conformance tools and the testsuite source under `testsuite/`.

## Supported versions

Security fixes are released as patch versions of the current release
line (currently `0.3.x`). Use the latest published version from
RubyGems (`gem install rhoella`).

| Version | Supported |
| ------- | --------- |
| latest `0.3.x` | yes |
| older releases | no — please upgrade |

## Reporting a vulnerability

Please report security issues **privately** through GitHub's private
vulnerability reporting:

<https://github.com/rhoella/rhoella/security/advisories/new>

Do not open a public issue, discussion or pull request for a suspected
vulnerability. Include what you can of:

- the affected package and version,
- a reproduction (input, script or test case),
- the impact you believe it has,
- any suggested fix.

We aim to acknowledge a report within a week, confirm the impact, and
coordinate disclosure and a patched release with you.

## Supply chain

- **Build provenance (SLSA)**: the gems published by
  `.github/workflows/release.yml` — the platform set (`pkg/*.gem`) and
  the source gem (`rhoella-<version>.gem`) — are attested with
  `actions/attest-build-provenance` in the same run that pushes them;
  verify a downloaded gem with
  `gh attestation verify rhoella-<version>.gem --repo rhoella/rhoella`.
- **No long-lived publish tokens**: RubyGems uploads use Trusted
  Publishing (OIDC) on both publish legs; the release branch and tag
  are written with the repository's automation identity (`rhoella-ci`).
- **OpenSSF Scorecard**: `.github/workflows/scorecard.yml` runs weekly
  and publishes the result to the Scorecard API (badge in the README).
- **Sealed locale data**: the optional CLDR data package
  (`rhoella-cldr`) verifies every artifact's SHA-256 against its sealed
  manifest before use; see the
  [rhoella-cldr repository](https://github.com/rhoella/rhoella-cldr).
- **No ICU dependency**: plural rules, RBNF, collation and the locale
  data come from the sealed package or the embedded core data, never
  from a system ICU.
