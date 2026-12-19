# 1.14.0 — Faster parsing and cheaper resource accounting

Status: release candidate on `release/1.x`. Base: tag `1.13.0` (commit
`7ee839c95df0f92c93d22e9e26e04f82fd29e83f`). The branch exists on the maintainer's
request (Swift-Liquid 4.0, WP8) as the roadmap's 1.x maintenance line.

## Contents

- Cherry-picks from `main`, unchanged: #150 (P1+P2, `e9ff927`), #154 (P3, `523e9f1`)
  and #155 (1.13.0 publication date, `33a5f1d`). They applied without conflicts.
- Backport of #212 (JSONSHA256 per-block charging and its strict-memory-safety markers)
  via #213: two cherry-picks, conflicts only in CHANGELOG and the generated CLI build
  identity; `TestDiscovery.json` JSONTests 232 -> 233 for the new SHA-256 test.
- Version identity: `CLIReleaseVersion` 1.14.0, its CLI test expectation and the
  regenerated CLI build identity; dated changelog heading; release notes; this record.
- Nothing from the 2.0 line (#166 onward) is included.

## Evidence

Required before the tag: green Linux CI and a dispatched full Native CI on the exact
candidate commit, as for every release (`RELEASING.md`).
